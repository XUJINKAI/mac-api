import Foundation
import Hummingbird

func jsonData(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .millisecondsSince1970
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return try encoder.encode(value)
}

func json(_ value: some Encodable, _ status: HTTPResponse.Status = .ok) throws -> Response {
    Response(
        status: status, headers: [.contentType: "application/json", .cacheControl: "no-store"],
        body: .init(byteBuffer: ByteBuffer(bytes: try jsonData(value))))
}

struct Server: Sendable {
    let assets: Assets
    let mount: ScriptMount?
    let dashboard: DashboardStore
    let media: Media
    let apple = Music()
    let runner = ScriptRunner()

    func routes() -> Router<BasicRequestContext> {
        let router = Router()
        router.get("/") { _, _ in try assets.serve("/") }
        router.get("/**") { request, _ in try await get(request) }
        router.post("/**") { request, _ in try await post(request) }
        return router
    }

    func get(_ request: Request) async throws -> Response {
        let path = request.uri.path
        switch path {
        case "/health": return try json(["ok": true])
        case "/events": return media.events()
        case "/api/dashboard": return try await json(dashboard.read(mount))
        case "/api/catalog":
            return try await json(APICatalog(scripts: dashboard.read(mount).scripts))
        case "/api/webhooks":
            guard let mount else { return try json(ScriptCatalog(enabled: false, scripts: [])) }
            let scripts = try await Task.detached(priority: .utility) {
                do { return try mount.list() }
                catch { throw HTTPError(.serviceUnavailable, message: "无法读取脚本目录") }
            }.value
            return try json(ScriptCatalog(enabled: true, scripts: scripts))
        case "/api/status": return try await json(media.current())
        case "/api/music/status": return try await json(media.current().music)
        case "/api/volume/outputs/all": return try json(AudioOutput.inventory(settings: media.audioOutputs))
        case "/api/volume/outputs": return try json(AudioOutput.outputs(settings: media.audioOutputs))
        case "/api/volume/status": return try await json(media.current().volume)
        case "/api/music/applemusic/status": return try await json(apple.status())
        case "/api/music/applemusic/modes": return try await json(apple.modes())
        case "/api/music/podcasts/episodes":
            let params = try query(request.uri.query)
            return try await json(Podcasts.episodes(params["id"]))
        case "/api/music/podcasts/status":
            let player = await media.current().music.players.first { $0.id == "com.apple.podcasts" }
            return try json(player)
        case "/api/music/applemusic/search", "/api/music/applemusic/playlists", "/api/music/podcasts/search":
            let params = try query(request.uri.query)
            var term: String?
            if path.hasSuffix("/search") {
                guard let q = params["q"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !q.isEmpty, q.count <= 120
                else { throw HTTPError(.badRequest) }
                if path.contains("/podcasts/") { return try await json(Podcasts.search(q)) }
                term = q
            }
            let page = try await apple.library(term: term, cursor: params["cursor"])
            var response = try json(page.items)
            response.headers[.init("X-Next-Cursor")!] = page.next
            return response
        default:
            if let data = await media.current().artwork[path] {
                let mime = data.starts(with: [137, 80, 78, 71]) ? "image/png" : "image/jpeg"
                return Response(
                    status: .ok, headers: [.contentType: mime],
                    body: .init(byteBuffer: ByteBuffer(bytes: data)))
            }
            if path.hasPrefix("/assets/") { return try assets.serve(path) }
            if let mount, mount.matches(path), !mount.prefix.isEmpty || (try? mount.lookup(path)) != nil {
                throw HTTPError(.methodNotAllowed, headers: [.allow: "POST"])
            }
            throw HTTPError(.notFound)
        }
    }

    func post(_ request: Request) async throws -> Response {
        let path = request.uri.path
        if let origin = request.headers[.origin] {
            guard let host = request.head.authority,
                origin == "http://" + host || origin == "https://" + host
            else { throw HTTPError(.forbidden) }
        }
        let body = try await request.body.collect(upTo: 65536)
        let data = Data(body.readableBytesView)
        if let mount, mount.matches(path) {
            return try await runner.run(mount.lookup(path), input: data, query: request.uri.query)
        }
        let payload: Payload
        do { payload = data.isEmpty ? Payload() : try JSONDecoder().decode(Payload.self, from: data) } catch {
            throw HTTPError(.badRequest, message: "Expected a JSON object")
        }
        let route = path.components(separatedBy: "/")
        let action = route.last ?? ""
        switch Array(route.dropLast()) {
        case ["", "api", "volume"] where action == "output":
            guard let id = payload.id else { throw HTTPError(.badRequest) }
            return try await json(media.selectOutput(id))
        case ["", "api", "volume"]:
            return try await json(media.changeVolume(action, value: payload.value))
        case ["", "api", "music"]:
            try await media.transport(action, position: payload.position, player: payload.player)
            return try json(["accepted": true], .accepted)
        case ["", "api", "music", "applemusic"]:
            try await apple.control(action, payload)
        case ["", "api", "music", "podcasts"] where action == "open":
            try await Podcasts.open(payload.id, episodeId: payload.episodeId)
        case ["", "api", "music", "podcasts"] where ["play", "pause", "seek"].contains(action):
            if let episode = try Podcasts.playTarget(action, payload) {
                try await PodcastQueue.play(episode)
                return try json(["accepted": true], .accepted)
            }
            try await media.transport(action, position: payload.position, player: "com.apple.podcasts")
            return try json(["accepted": true], .accepted)
        default: throw HTTPError(.notFound)
        }
        return try json(["ok": true])
    }
}

@main
struct MacAPI {
    static func main() async throws {
        let args = Array(CommandLine.arguments.dropFirst())
        let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let config: Configuration
        let folder: URL
        if args == ["--list-outputs"] {
            print(String(decoding: try jsonData(AudioOutput.outputs()), as: UTF8.self))
            return
        }
        if args.isEmpty {
            config = Configuration()
            folder = base
        } else if args.count == 2 && args[0] == "--config" {
            let file = URL(fileURLWithPath: args[1], relativeTo: base).standardizedFileURL
            folder = file.deletingLastPathComponent()
            config = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: file))
        } else {
            print("mac-api [--config path/to/config.json | --list-outputs]")
            return
        }
        let port = config.port ?? 8787
        guard (1...65535).contains(port) else { throw HTTPError(.badRequest, message: "Invalid port") }
        let server = try Server(
            assets: Assets.bundled(), mount: config.mount(relativeTo: folder),
            dashboard: DashboardStore(folder: folder), media: Media(audioOutputs: OutputSettings(
                overrides: config.audioOutputs ?? [], hidden: config.hiddenAudioOutputs ?? [])))
        let app = Application(
            router: server.routes(),
            configuration: .init(address: .hostname(config.host ?? "0.0.0.0", port: port)))
        let monitor = Task { await server.media.monitor(server.assets) }
        let tick = Task { await server.media.tick() }
        defer {
            monitor.cancel()
            tick.cancel()
        }
        try await app.runService()
    }
}
