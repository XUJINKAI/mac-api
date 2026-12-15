import AppKit
import Hummingbird
import Shared

struct Payload: Decodable, Sendable {
    var value: Int?
    var position: Double?
    var enabled: Bool?
    var shuffle: Bool?
    var mode: String?
    var id: String?
    var episodeId: String?
    var player: String?
}

struct SearchItem: Encodable, Sendable {
    let id: String
    let title: String
    let artist: String
}

struct MusicModes: Encodable, Sendable {
    let shuffle: Bool
    let repeatMode: String
}

typealias Descriptor = NSAppleEventDescriptor

// Four-character event codes from the Music application's scripting dictionary.
private func code(_ value: String) -> UInt32 {
    value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

struct LibraryPage: Sendable {
    let items: [SearchItem]
    let next: String?
}

// Keep Music's object specifiers in the original order. Only fetch metadata for the visible page.
struct LibraryResults {
    let id = UUID().uuidString
    let matches: Descriptor
    let term: String?
    var playlist: Bool { term == nil }

    func index(for token: String) -> Int? {
        guard token.hasPrefix(id + "."), let index = Int(token.dropFirst(id.count + 1)),
            index >= 1, index <= matches.numberOfItems
        else { return nil }
        return index
    }

    func page(start: Int, read: (Descriptor) throws -> (String, String)?) rethrows -> LibraryPage {
        var items = [SearchItem]()
        var index = start
        let count = matches.numberOfItems
        while index <= count && items.count < 20 {
            defer { index += 1 }
            guard let object = matches.atIndex(index), let (title, artist) = try read(object) else {
                continue
            }
            items.append(SearchItem(id: "\(id).\(index)", title: title, artist: artist))
        }
        return LibraryPage(items: items, next: index <= count ? "\(id).\(index)" : nil)
    }
}

actor Music {
    private var results: [LibraryResults] = []
    private var settingShuffle = false
    private var session: pid_t?
    private let repeats = ["off": "kRpO", "one": "kRp1", "all": "kAll"]

    private func running() throws -> pid_t {
        guard
            let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first
        else { throw HTTPError(.conflict, message: "请先在 Mac 上打开音乐") }
        if session != app.processIdentifier {
            session = app.processIdentifier
            results.removeAll()
        }
        return app.processIdentifier
    }

    @discardableResult
    private func send(
        _ kind: String, _ action: String, _ target: Descriptor? = nil,
        _ args: [String: Descriptor] = [:], allowMissing: Bool = false
    ) throws -> Descriptor {
        let event = Descriptor(
            eventClass: code(kind), eventID: code(action),
            targetDescriptor: Descriptor(processIdentifier: try running()), returnID: -1, transactionID: 0)
        if let target { event.setParam(target, forKeyword: code("----")) }
        for (key, value) in args { event.setParam(value, forKeyword: code(key)) }
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 4)
            return try Self.responseValue(reply, allowMissing: allowMissing)
        } catch let error as HTTPError { throw error } catch {
            throw HTTPError(.badGateway, message: "请检查音乐的自动化授权和响应状态")
        }
    }

    static func responseValue(_ reply: NSAppleEventDescriptor, allowMissing: Bool) throws
        -> NSAppleEventDescriptor
    {
        let number = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value ?? 0
        // Music may return a stale URL track among otherwise valid search hits.
        if allowMissing && number == errAENoSuchObject { return .null() }
        guard number == 0 else { throw HTTPError(.badGateway, message: "Music error \(number)") }
        return reply.paramDescriptor(forKeyword: code("----")) ?? .null()
    }

    private func object(_ type: String, form: String, key: Descriptor, of parent: Descriptor? = nil) throws
        -> Descriptor
    {
        let item = Descriptor.record()
        item.setDescriptor(Descriptor(typeCode: code(type)), forKeyword: code("want"))
        item.setDescriptor(Descriptor(enumCode: code(form)), forKeyword: code("form"))
        item.setDescriptor(key, forKeyword: code("seld"))
        item.setDescriptor(parent ?? Descriptor.null(), forKeyword: code("from"))
        guard let object = item.coerce(toDescriptorType: code("obj ")) else { throw HTTPError(.badGateway) }
        return object
    }

    private func property(_ name: String, of parent: Descriptor? = nil) throws -> Descriptor {
        try object("prop", form: "prop", key: Descriptor(typeCode: code(name)), of: parent)
    }

    private func get(_ name: String, of parent: Descriptor? = nil, allowMissing: Bool = false) throws
        -> Descriptor
    {
        try send("core", "getd", property(name, of: parent), allowMissing: allowMissing)
    }

    func modes() throws -> MusicModes {
        let shuffle = try get("pShE").booleanValue
        let repeatCode = try get("pRpt").enumCodeValue
        guard let mode = repeats.first(where: { code($0.value) == repeatCode })?.key else {
            throw HTTPError(.badGateway, message: "无法读取音乐循环模式")
        }
        return MusicModes(shuffle: shuffle, repeatMode: mode)
    }

    func status() throws -> Player {
        let state = try get("pPlS").enumCodeValue
        let track = try property("pTrk")
        var player = Player(id: "com.apple.Music", title: "", playing: state == code("kPSP"))
        if state != code("kPSS") {
            player.title = try get("pnam", of: track).stringValue ?? ""
            player.artist = try get("pArt", of: track).stringValue ?? ""
            player.album = try get("pAlb", of: track).stringValue ?? ""
            player.duration = try get("pDur", of: track).doubleValue
            player.position = try get("pPos").doubleValue
        }
        let settings = try modes()
        player.shuffle = settings.shuffle
        player.repeatMode = settings.repeatMode
        return player
    }

    func control(_ action: String, _ payload: Payload) async throws {
        if payload.shuffle != nil && (action != "play" || payload.id == nil) {
            throw HTTPError(.badRequest, message: "歌单随机播放需要指定歌单 ID")
        }
        let transport = [
            "play": "Play", "pause": "Paus", "toggle": "PlPs", "stop": "Stop",
            "next": "Next", "previous": "Prev",
        ]
        if let command = transport[action] {
            var target: Descriptor?
            if let id = payload.id, action == "play" {
                let pid = try running()
                guard let reference = results.first(where: { $0.index(for: id) != nil }),
                    let index = reference.index(for: id), let object = reference.matches.atIndex(index)
                else { throw HTTPError(.notFound, message: "请重新搜索或打开歌单") }
                if let shuffle = payload.shuffle {
                    guard reference.playlist else {
                        throw HTTPError(.badRequest, message: "只能为歌单指定随机播放")
                    }
                    try await setShuffle(shuffle)
                    guard try running() == pid else { throw HTTPError(.conflict, message: "请重新获取歌单") }
                }
                target = object
            }
            try send("hook", command, target)
            return
        }
        switch action {
        case "shuffle":
            guard let enabled = payload.enabled else { throw HTTPError(.badRequest) }
            try await setShuffle(enabled)
        case "repeat":
            guard let mode = repeats[payload.mode ?? ""] else { throw HTTPError(.badRequest) }
            try send("core", "setd", property("pRpt"), ["data": Descriptor(enumCode: code(mode))])
            try await confirm { try get("pRpt").enumCodeValue == code(mode) }
        case "seek":
            guard let position = payload.position, position >= 0 else { throw HTTPError(.badRequest) }
            try send("core", "setd", property("pPos"), ["data": Descriptor(double: position)])
        default: throw HTTPError(.notFound)
        }
    }

    private func setShuffle(_ enabled: Bool) async throws {
        guard !settingShuffle else { throw HTTPError(.conflict, message: "正在切换随机播放") }
        guard try get("pShE").booleanValue != enabled else { return }
        settingShuffle = true
        defer { settingShuffle = false }
        try send("core", "setd", property("pShE"), ["data": Descriptor(boolean: enabled)])
        try await confirm { try get("pShE").booleanValue == enabled }
    }

    // Music acknowledges setd before the new value is visible. Never repeat the write.
    private func confirm(_ applied: () throws -> Bool) async throws {
        for delay in [60, 100, 180, 300, 500, 650, 800] {
            try await Task.sleep(for: .milliseconds(delay))
            if try applied() { return }
        }
        throw HTTPError(.conflict, message: "音乐未确认播放模式变更，请重试")
    }

    func library(term: String?, cursor: String?) throws -> LibraryPage {
        _ = try running()
        let playlist = term == nil
        let result: LibraryResults
        let start: Int
        if let cursor {
            guard let cached = results.first(where: { $0.term == term && $0.index(for: cursor) != nil }),
                let index = cached.index(for: cursor)
            else { throw HTTPError(.notFound, message: "列表已过期，请重新搜索或打开歌单") }
            result = cached
            start = index
        } else {
            let matches: Descriptor
            if let term {
                let library = try object("cLiP", form: "indx", key: Descriptor(int32: 1))
                matches = try send("hook", "Srch", library, ["pTrm": Descriptor(string: term)])
            } else {
                guard
                    let ordinal = Descriptor(
                        descriptorType: code("abso"), data: Descriptor(enumCode: code("all ")).data)
                else { throw HTTPError(.badGateway) }
                matches = try send("core", "getd", object("cUsP", form: "indx", key: ordinal))
            }
            result = LibraryResults(matches: matches, term: term)
            start = 1
            if results.count >= 8 { results.removeFirst() }
            results.append(result)
        }
        return try result.page(start: start) { track in
            guard let name = try get("pnam", of: track, allowMissing: true).stringValue, !name.isEmpty
            else { return nil }
            let artist = playlist ? "歌单" : try get("pArt", of: track, allowMissing: true).stringValue ?? ""
            return (name, artist)
        }
    }
}

enum Podcasts {
    struct Episode: Encodable, Sendable {
        let id: String
        let title: String
        let releaseDate: String?
        let duration: Int?
    }

    struct ResultPage: Decodable {
        struct Entry: Decodable {
            let collectionId: Int64?
            let collectionName: String?
            let artistName: String?
            let wrapperType: String?
            let trackId: Int64?
            let trackName: String?
            let releaseDate: String?
            let trackTimeMillis: Int?
        }
        let results: [Entry]

        func episodes(for show: Int64) -> [Episode] {
            // Lookup also returns the parent show, which has its own trackId.
            results.compactMap { entry in
                guard entry.wrapperType == "podcastEpisode", entry.collectionId == show,
                    let id = entry.trackId, id > 0, let title = entry.trackName, !title.isEmpty
                else { return nil }
                return Episode(
                    id: String(id), title: title, releaseDate: entry.releaseDate,
                    duration: entry.trackTimeMillis.map { $0 / 1000 })
            }
        }
    }

    static func catalog(_ path: String, _ params: [URLQueryItem]) async throws -> ResultPage {
        var url = URL(string: "https://itunes.apple.com/")!.appendingPathComponent(path)
        url.append(queryItems: params + [.init(name: "country", value: "US")])
        do {
            let (data, response) = try await URLSession.shared.data(
                for: URLRequest(url: url, timeoutInterval: 12))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw HTTPError(.badGateway) }
            return try JSONDecoder().decode(ResultPage.self, from: data)
        } catch { throw HTTPError(.badGateway, message: "暂时无法读取播客目录") }
    }

    static func search(_ term: String) async throws -> [SearchItem] {
        let page = try await catalog(
            "search",
            [
                .init(name: "media", value: "podcast"), .init(name: "entity", value: "podcast"),
                .init(name: "limit", value: "20"), .init(name: "term", value: term),
            ])
        return page.results.compactMap { entry in
            guard let id = entry.collectionId, id > 0, let title = entry.collectionName else { return nil }
            return SearchItem(id: String(id), title: title, artist: entry.artistName ?? "")
        }
    }

    static func number(_ id: String?) throws -> Int64 {
        guard let id, let value = Int64(id), value > 0 else { throw HTTPError(.badRequest) }
        return value
    }

    static func playTarget(_ action: String, _ payload: Payload) throws -> Int64? {
        guard payload.id == nil else {
            throw HTTPError(.badRequest, message: "指定单集播放请使用 episodeId")
        }
        guard let episode = payload.episodeId else { return nil }
        guard action == "play" else { throw HTTPError(.badRequest) }
        return try number(episode)
    }

    static func episodes(_ id: String?) async throws -> [Episode] {
        let show = try number(id)
        let page = try await catalog(
            "lookup",
            [
                .init(name: "id", value: String(show)), .init(name: "entity", value: "podcastEpisode"),
                .init(name: "limit", value: "50"),
            ])
        return page.episodes(for: show)
    }

    static func link(_ id: String?, episodeId: String?) throws -> URL {
        let show = try number(id)
        var url = URL(string: "podcasts://podcasts.apple.com/podcast/id\(show)")!
        if let episodeId {
            url.append(queryItems: [.init(name: "i", value: String(try number(episodeId)))])
        }
        return url
    }

    @MainActor static func open(_ id: String?, episodeId: String?) async throws {
        let url = try link(id, episodeId: episodeId)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let app = try await NSWorkspace.shared.open(url, configuration: configuration)
        guard app.bundleIdentifier == "com.apple.podcasts" else {
            throw HTTPError(.badGateway, message: "未能将链接交给 Mac 播客")
        }
    }
}
