import Foundation
import Hummingbird
import Shared
import Testing

@testable import MacAPI

@Test func webAppAssetTypes() throws {
    let manifest = "/assets/manifest.webmanifest"
    let icon = "/assets/app-icon-192.png"
    let assets = Assets(web: [manifest: Data(), icon: Data()], dylib: Data(), loader: "")
    #expect(try assets.serve(manifest).headers[.contentType] == "application/manifest+json")
    #expect(try assets.serve(icon).headers[.contentType] == "image/png")
}

private func fixture(_ test: (URL) throws -> Void) throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try test(root)
}

private func executable(_ file: URL) throws {
    // An inert placeholder. Tests never spawn a process.
    try Data().write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
}

@Test func onDemandLookup() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/c/notify")
        let url = root.appendingPathComponent("test.sh")
        let config = root.appendingPathComponent("test.json")
        let path = "/c/notify/test"
        #expect(throws: (any Error).self) { try mount.lookup(path) }
        try executable(url)
        #expect(try mount.lookup(path).options.timeout == nil)
        try Data(#"{"timeout":120,"parameters":["name"]}"#.utf8).write(to: config)
        let script = try mount.lookup(path)
        #expect(script.options.timeout == 120)
        #expect(try mount.list().first?.timeout == 120)
        #expect(try script.environment("name=hello%20world")["name"] == "hello world")
        #expect(throws: (any Error).self) { try script.environment("PATH=abc") }
        try Data(#"{"enabled":false}"#.utf8).write(to: config)
        #expect(throws: (any Error).self) { try mount.lookup(path) }
        try Data("{".utf8).write(to: config)
        #expect(throws: (any Error).self) { try mount.lookup(path) }
        try FileManager.default.removeItem(at: config)
        try FileManager.default.removeItem(at: url)
        #expect(throws: (any Error).self) { try mount.lookup(path) }
    }
}

@Test func invalidPathsAndAmbiguity() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/c")
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("task"), withIntermediateDirectories: true)
        try executable(root.appendingPathComponent("task/foo.sh"))
        try fm.createSymbolicLink(
            at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("task"))
        _ = try mount.lookup("/c/task/foo")
        for path in [
            "/c", "/cc/task/foo", "/c/../foo", "/c/link/foo", "/c/%2e%2e/foo", "/c/task//foo",
            "/c/task/foo.sh", "/c/_task/foo",
        ] {
            #expect(throws: (any Error).self) { try mount.lookup(path) }
        }
        try executable(root.appendingPathComponent("task/foo.py"))
        #expect(throws: (any Error).self) { try mount.lookup("/c/task/foo") }
        #expect(throws: (any Error).self) { try ScriptMount(directory: root, prefix: "/api/music") }
    }
}

@Test func rootMountKeepsNativeRoutes() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/")
        for name in ["jobs", "api-tools", "api", "assets", "events", "health"] {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try executable(folder.appendingPathComponent("run.sh"))
        }
        try Data(#"{"parameters":[],"form":{"title":"Run"}}"#.utf8)
            .write(to: root.appendingPathComponent("jobs/run.json"))
        let entries = try mount.list()
        #expect(entries.map(\.path) == ["/api-tools/run", "/jobs/run"])
        #expect(entries.map(\.directory) == ["api-tools", "jobs"])
        #expect(entries.last?.parameters == [])
        let script = try mount.lookup("/jobs/run")
        #expect(throws: (any Error).self) { try script.environment("msg=hello") }
        for path in ["/", "/health", "/api/run", "/assets/run", "/events/run", "/health/run"] {
            #expect(!mount.matches(path))
            #expect(throws: (any Error).self) { try mount.lookup(path) }
        }
    }
}

@Test func scriptCatalogFollowsLookupRules() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/custom/hooks")
        let fm = FileManager.default
        func file(_ path: String) -> URL { root.appendingPathComponent(path) }
        for folder in ["tasks", ".hidden", "bad.name"] {
            try fm.createDirectory(at: file(folder), withIntermediateDirectories: true)
            try executable(file(folder + "/nested.py"))
        }
        for path in ["hello.sh", "off.sh", "bad.sh", "duplicate.sh", "duplicate.pl", "test.txt", "bad name.js"] {
            try executable(file(path))
        }
        try Data().write(to: file("not-executable.sh"))
        try Data(#"{"enabled":false}"#.utf8).write(to: file("off.json"))
        try Data("{".utf8).write(to: file("bad.json"))
        try Data(#"{"parameters":["text","a","text","hook_path","http_proxy","PATH"]}"#.utf8)
            .write(to: file("tasks/nested.json"))
        try fm.createSymbolicLink(at: file("alias"), withDestinationURL: file("tasks"))
        try fm.createSymbolicLink(at: file("link.sh"), withDestinationURL: file("hello.sh"))
        let entries = try mount.list()
        #expect(entries.map(\.path) == ["/custom/hooks/hello", "/custom/hooks/tasks/nested"])
        #expect(entries.map(\.directory) == ["", "tasks"])
        #expect(entries.map(\.parameters) == [["msg"], ["text", "a"]])
        let encoded = String(decoding: try jsonData(entries), as: UTF8.self)
        #expect(!encoded.contains(root.path))
        try fm.removeItem(at: file("duplicate.pl"))
        try fm.removeItem(at: file("hello.sh"))
        try Data(#"{"parameters":[]}"#.utf8).write(to: file("duplicate.json"))
        let updated = try mount.list()
        #expect(updated.map(\.path) == ["/custom/hooks/duplicate", "/custom/hooks/tasks/nested"])
        #expect(updated.first?.parameters == [])
    }
}

@Test func scriptFormOnlyDescribesAllowedInputs() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/c")
        try executable(root.appendingPathComponent("test.sh"))
        let config = root.appendingPathComponent("test.json")
        let example = """
            {"parameters":["msg","style"],"form":{"title":"示例","body":{"label":"消息","required":true},
            "query":{"style":{"label":"样式"}}}}
            """
        try Data(example.utf8).write(to: config)
        let entry = try #require(mount.list().first)
        #expect(entry.form?.title == "示例")
        #expect(entry.form?.body?.required == true)
        #expect(entry.form?.query?["style"]?.label == "样式")
        #expect(try mount.lookup(entry.path).environment("msg=hello")["msg"] == "hello")
        try Data(#"{"form":{"query":{"other":{"label":"额外字段"}}}}"#.utf8).write(to: config)
        #expect(try mount.list().isEmpty)
        try Data(#"{"form":{}}"#.utf8).write(to: config)
        let empty = try #require(mount.list().first?.form)
        #expect(empty.body == nil && empty.query == nil)
    }
}

@Test func formButtonsUseAllowedParameters() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/c")
        try executable(root.appendingPathComponent("run.sh"))
        let config = root.appendingPathComponent("run.json")
        let valid = #"{"parameters":["mode"],"form":{"buttons":[{"label":"Fast","query":{"mode":"fast"}}]}}"#
        try Data(valid.utf8).write(to: config)
        let entry = try #require(mount.list().first)
        #expect(entry.form?.buttons?.first?.label == "Fast")
        #expect(entry.form?.buttons?.first?.query == ["mode": "fast"])
        for form in [
            #"{"buttons":[]}"#,
            #"{"buttons":[{"label":"Fast","query":{"other":"fast"}}]}"#,
            #"{"buttons":[{"label":"","query":{"mode":"fast"}}]}"#,
            #"{"buttons":[{"label":"Fast","query":{}}]}"#,
            #"{"query":{"mode":{"label":"Mode"}},"buttons":[{"label":"Fast","query":{"mode":"fast"}}]}"#,
        ] {
            try Data(#"{"parameters":["mode"],"form":\#(form)}"#.utf8).write(to: config)
            #expect(try mount.list().isEmpty)
            #expect(throws: (any Error).self) { try mount.lookup("/c/run") }
        }
    }
}

@Test func scriptCatalogDepthLimit() throws {
    try fixture { root in
        let mount = try ScriptMount(directory: root, prefix: "/hooks")
        let path = Array(repeating: "level", count: 11).joined(separator: "/")
        let folder = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("extra"), withIntermediateDirectories: true)
        try executable(folder.appendingPathComponent("last.sh"))
        try executable(folder.appendingPathComponent("extra/too-deep.sh"))
        #expect(try mount.list().map(\.path) == ["/hooks/" + path + "/last"])
        #expect(try mount.list().first?.directory == path)
    }
}

@Test func switches() throws {
    try fixture { root in
        for config in ["{}", #"{"webhook":{"enabled":false}}"#] {
            let mount = try JSONDecoder().decode(Configuration.self, from: Data(config.utf8)).mount(
                relativeTo: root)
            #expect(mount == nil)
        }
    }
}

@Test func singleDecoding() throws {
    let queryString = "msg=%E4%BD%A0%E5%A5%BD+100%25%0AA%2BB%26C%2520"
    #expect(try query(queryString)["msg"] == "你好 100%\nA+B&C%20")
    for value in ["msg=%", "msg=%00", "msg=1&msg=2"] {
        #expect(throws: (any Error).self) { try query(value) }
    }
}

@Test func snapshotIsSmallAndConsistent() throws {
    var player = Player(id: "player", title: "Demo", playing: false)
    player.artwork = Data("artwork".utf8).base64EncodedString()
    var state = State()
    state.apply(Snapshot(active: player.id, players: [player]))
    let path = try #require(state.music.players.first?.artwork)
    #expect(state.artwork[path] == Data("artwork".utf8))
    #expect(!String(decoding: try jsonData(state), as: UTF8.self).contains(player.artwork!))
    player.artwork = nil
    player.position = 45
    state.apply(Snapshot(active: player.id, players: [player]))
    #expect(state.music.players.first?.artwork == path)
    #expect(state.artwork[path] == Data("artwork".utf8))
    player.title = "Different track"
    state.apply(Snapshot(active: player.id, players: [player]))
    #expect(state.music.players.first?.artwork == nil)
    #expect(state.artwork.isEmpty)
    state.apply(Snapshot())
    #expect(state.artwork.isEmpty)
}

@Test func stdoutIsUnmodified() async throws {
    final class Capture: ResponseBodyWriter {
        var bytes = Data()
        func write(_ buffer: ByteBuffer) async throws { bytes.append(contentsOf: buffer.readableBytesView) }
        func finish(_ trailingHeaders: HTTPFields?) async throws {}
    }
    let capture = Capture()
    let data = Data("first\n第二行 %20 +\n".utf8)
    let reply = ScriptRunner.result(stdout: data, exitCode: 0)
    #expect(reply.status.code == 200)
    #expect(reply.body.contentLength == data.count)
    try await reply.body.write(capture)
    #expect(capture.bytes == data)
    #expect(ScriptRunner.result(stdout: data, exitCode: 1).status.code == 500)
    #expect(ScriptRunner.result(stdout: data, exitCode: 100).status.code == 400)
}

@Test func playerScope() throws {
    let music = Player(id: "com.apple.Music", title: "Song", playing: true)
    let edge = Player(id: "com.microsoft.edgemac", title: "Video", playing: false)
    let podcasts = Player(id: "com.apple.podcasts", title: "Episode", playing: false)
    var state = State()
    state.apply(Snapshot(active: music.id, players: [music, podcasts, edge]))
    #expect(state.canControl(podcasts.id))
    #expect(!state.canControl(edge.id))
    #expect(state.canControl(nil))
    state.apply(Snapshot(active: edge.id, players: [edge]))
    #expect(state.canControl(edge.id))
    #expect(!state.canControl(podcasts.id))
    let data = try JSONEncoder().encode(RemoteCommand("pause", player: edge.id))
    #expect(try JSONDecoder().decode(RemoteCommand.self, from: data).player == edge.id)
}

@Test func missingMusicResultDoesNotHideOtherErrors() throws {
    let reply = NSAppleEventDescriptor(
        eventClass: 0, eventID: 0, targetDescriptor: nil, returnID: -1, transactionID: 0)
    let errorKey: UInt32 = 0x6572_726e  // errn
    reply.setParam(NSAppleEventDescriptor(int32: -1728), forKeyword: errorKey)
    #expect(try Music.responseValue(reply, allowMissing: true).stringValue == nil)
    #expect(throws: HTTPError.self) { try Music.responseValue(reply, allowMissing: false) }
    reply.setParam(NSAppleEventDescriptor(int32: -1743), forKeyword: errorKey)
    #expect(throws: HTTPError.self) { try Music.responseValue(reply, allowMissing: true) }
}

@Test func playlistShuffleRequiresTarget() async throws {
    let music = Music()
    let request = try JSONDecoder().decode(Payload.self, from: Data(#"{"shuffle":true}"#.utf8))
    await #expect(throws: HTTPError.self) { try await music.control("play", request) }
}

@Test func libraryPaginationPreservesIndices() throws {
    let matches = NSAppleEventDescriptor.list()
    for index in 1...43 {
        matches.insert(NSAppleEventDescriptor(int32: Int32(index)), at: index)
    }
    let results = LibraryResults(matches: matches, term: "artist")
    func metadata(_ row: NSAppleEventDescriptor) -> (String, String)? {
        let n = row.int32Value
        return [1, 22].contains(n) ? nil : ("Track \(n)", "Artist")
    }
    let first = results.page(start: 1, read: metadata)
    #expect(first.items.count == 20)
    #expect(first.items.first?.title == "Track 2")
    let next = try #require(first.next.flatMap(results.index))
    #expect(next == 22)
    let second = results.page(start: next, read: metadata)
    #expect(second.items.count == 20)
    let last = results.page(start: try #require(second.next.flatMap(results.index)), read: metadata)
    #expect(last.next == nil)
    #expect(last.items.map(\.title) == ["Track 43"])
    #expect(Set((first.items + second.items + last.items).map(\.id)).count == 41)
    #expect(results.index(for: results.id + ".0") == nil)
    #expect(results.index(for: results.id + ".44") == nil)
    #expect(results.index(for: "unknown.5") == nil)
}

@Test func podcastEpisodesAreScopedToTheirShow() throws {
    let data = Data(
        """
        {"results":[
          {"wrapperType":"track","collectionId":123,"trackId":123,"trackName":"Show"},
          {"wrapperType":"podcastEpisode","collectionId":123,"trackId":456,"trackName":"Episode","trackTimeMillis":87500},
          {"wrapperType":"podcastEpisode","collectionId":789,"trackId":999,"trackName":"Other"},
          {"wrapperType":"podcastEpisode","collectionId":123,"trackName":"Missing ID"}
        ]}
        """.utf8)
    let page = try JSONDecoder().decode(Podcasts.ResultPage.self, from: data)
    let items = page.episodes(for: 123)
    #expect(items.map(\.id) == ["456"])
    #expect(items.first?.duration == 87)
    #expect(page.episodes(for: 555).isEmpty)
}

@Test func podcastLinks() throws {
    #expect(
        try Podcasts.link("123", episodeId: nil).absoluteString
            == "podcasts://podcasts.apple.com/podcast/id123")
    #expect(
        try Podcasts.link("123", episodeId: "456").absoluteString
            == "podcasts://podcasts.apple.com/podcast/id123?i=456")
    for invalid in ["", "0", "-1", "123?i=1", "apple.com"] {
        #expect(throws: (any Error).self) { try Podcasts.link(invalid, episodeId: nil) }
        #expect(throws: (any Error).self) { try Podcasts.link("123", episodeId: invalid) }
    }
}

@Test func podcastPlayTarget() throws {
    #expect(try Podcasts.playTarget("play", Payload()) == nil)
    #expect(try Podcasts.playTarget("play", Payload(episodeId: "1000806923429")) == 1_000_806_923_429)
    #expect(throws: (any Error).self) { try Podcasts.playTarget("play", Payload(episodeId: "bad")) }
    #expect(throws: (any Error).self) { try Podcasts.playTarget("play", Payload(id: "123")) }
    #expect(throws: (any Error).self) { try Podcasts.playTarget("pause", Payload(episodeId: "456")) }
}

@Test func dashboardYAML() throws {
    let config = try Dashboard.parse("""
    version: 1
    panels:
      - title: Quick
        children:
          - {type: button, action: /a}
          - type: form
            action: {path: /b, body: $text, query: {arg: "2"}}
            fields: [{type: text, name: text, label: Message}]
    """)
    #expect(config.panels.first?.children.first?.action?.path == "/a")
    #expect(config.panels.first?.children.last?.action?.query?["arg"] == "2")
    #expect(throws: (any Error).self) { try Dashboard.parse("version: 2\npanels: []") }
    #expect(throws: (any Error).self) {
        try Dashboard.parse("version: 1\npanels: [{title: Bad, children: [{type: composer}]}]")
    }
    #expect(Set(APICatalog.builtins.map(\.path)).count == APICatalog.builtins.count)
}

@Test func dashboardReload() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let mount = try ScriptMount(directory: folder, prefix: "/")
    let store = DashboardStore(folder: folder)
    let file = folder.appendingPathComponent("dashboard.yaml")
    #expect(try await store.read(mount).dashboard == nil)
    try Data("version: 1\npanels: []".utf8).write(to: file)
    #expect(try await store.read(mount).dashboard?.version == 1)
    try Data("bad: [".utf8).write(to: file)
    let result = try await store.read(mount)
    #expect(result.warning != nil && result.dashboard?.version == 1)
}

@Test func connectedOutputsRespectOverridesAndIncludeNewDevices() throws {
    let a = OutputDevice(id: "a", name: "One")
    let b = OutputDevice(id: "b", name: "Two")
    let new = OutputDevice(id: "new", name: "USB")
    let config = try JSONDecoder().decode(Configuration.self, from: Data("""
    {"audioOutputs":[{"id":"offline"},{"id":"b","name":"Phone","icon":"smartphone"},
        {"id":"a","icon":"speaker"}],"hiddenAudioOutputs":["hidden"]}
    """.utf8))
    let settings = OutputSettings(overrides: config.audioOutputs ?? [], hidden: config.hiddenAudioOutputs ?? [])
    #expect(OutputSettings().available([a,b]) == [a,b])
    #expect(settings.available([a,new,b,b,OutputDevice(id:"hidden",name:"Hidden")], current:b) == [
        OutputDevice(id:"b",name:"Phone",icon:"smartphone"),
        OutputDevice(id:"a",name:"One",icon:"speaker"), new])
}

@Test func hiddenOutputRemainsVisibleUntilSwitchedAway() {
    let headphones = OutputDevice(id: "jack", name: "Headphones")
    let alias = OutputDevice(id: "jack", name: "Speakers", icon: "speaker")
    let other = OutputDevice(id: "usb", name: "USB")
    let settings = OutputSettings(overrides: [OutputOverride(id:"jack",name:"Speakers",icon:"speaker")], hidden: ["jack"])
    #expect(settings.available([headphones, other], current: other) == [other])
    #expect(settings.available([headphones, other], current: headphones) == [other,alias])
    #expect(settings.available([], current: headphones) == [alias])
    #expect(settings.available([], current: other) == [other])
}

@Test func inventoryIncludesHiddenDevicesAndOriginalNames() {
    let first = OutputDevice(id: "jack", name: "Headphones")
    let second = OutputDevice(id: "usb", name: "USB")
    let settings = OutputSettings(overrides: [OutputOverride(id: "jack", name: "Desk", icon: "speaker")],
                                  hidden: ["jack", "offline"])
    let all = settings.inventory([first, second], current: second)
    #expect(all.map(\.id) == ["jack", "usb"])
    #expect(all.first?.name == "Desk" && all.first?.systemName == "Headphones")
    #expect(all.first?.hidden == true && all.first?.icon == "speaker")
    #expect(all.last?.current == true && all.last?.hidden == false)
    #expect(settings.available([first, second], current: second) == [second])
}
