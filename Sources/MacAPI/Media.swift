import CryptoKit
import Foundation
import Hummingbird
import Shared

struct State: Encodable, Sendable {
    var music = Snapshot()
    var volume: Volume?
    var monitor = false
    var artwork: [String: Data] = [:]
    enum CodingKeys: String, CodingKey { case music, volume, monitor }

    func canControl(_ target: String?) -> Bool {
        guard monitor else { return false }
        guard let target else { return music.active != nil }
        guard music.players.contains(where: { $0.id == target }) else { return false }
        return target == "com.apple.podcasts" || target == music.active
    }

    mutating func apply(_ snapshot: Snapshot) {
        let previous = music.players
        let previousArtwork = artwork
        music = snapshot
        monitor = true
        artwork = [:]
        for i in music.players.indices {
            let player = music.players[i]
            guard let blob = player.artwork else {
                // Music can briefly omit artwork when shuffle or repeat changes.
                if !player.title.isEmpty,
                    let path = previous.first(where: {
                        $0.id == player.id && $0.title == player.title && $0.artist == player.artist
                            && $0.album == player.album && $0.duration == player.duration
                    })?.artwork, let data = previousArtwork[path]
                {
                    music.players[i].artwork = path
                    artwork[path] = data
                }
                continue
            }
            music.players[i].artwork = nil
            guard let data = Data(base64Encoded: blob) else { continue }
            let path = "/api/artwork/" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            artwork[path] = data
            music.players[i].artwork = path
        }
    }
}

actor Media {
    let audioOutputs: OutputSettings
    init(audioOutputs: OutputSettings) { self.audioOutputs = audioOutputs }

    func selectOutput(_ id: String) async throws -> Volume {
        try AudioOutput.select(id, settings: audioOutputs)
        for _ in 0..<20 {
            if let volume = try? AudioOutput().state(settings: audioOutputs), volume.outputID == id {
                state.volume = volume
                publish()
                return volume
            }
            try await Task.sleep(for: .milliseconds(75))
        }
        throw HTTPError(.conflict, message: "未能确认输出设备，请重新选择")
    }

    private var state = State()
    private var listeners: [UUID: AsyncStream<ByteBuffer>.Continuation] = [:]
    private var input: FileHandle?
    private var lastUpdate = ContinuousClock.now
    private var lastHeartbeat = ContinuousClock.now

    func current() -> State { state }

    func changeVolume(_ action: String, value: Int?) throws -> Volume {
        let volume = try AudioOutput().change(action, value: value, settings: audioOutputs)
        state.volume = volume
        publish()
        return volume
    }

    func transport(_ action: String, position: Double?, player: String?) throws {
        guard ["play", "pause", "toggle", "stop", "next", "previous", "seek"].contains(action) else {
            throw HTTPError(.notFound)
        }
        if player == "com.apple.podcasts" && !["play", "pause", "seek"].contains(action) {
            throw HTTPError(.badRequest, message: "播客定向控制只支持播放、暂停和跳转")
        }
        if action == "seek" && (position ?? -1) < 0 { throw HTTPError(.badRequest) }
        guard let input, state.canControl(player) else {
            throw HTTPError(.conflict, message: "播放器已切换或当前无法控制")
        }
        var command = try JSONEncoder().encode(RemoteCommand(action, value: position, player: player))
        command.append(10)
        try input.write(contentsOf: command)
    }

    private func frame() throws -> ByteBuffer {
        let data = try jsonData(state)
        return ByteBuffer(string: "event: state\ndata: \(String(decoding: data, as: UTF8.self))\n\n")
    }

    private func publish() {
        guard !listeners.isEmpty, let message = try? frame() else { return }
        for subscriber in listeners.values { subscriber.yield(message) }
    }

    private func subscribe() throws -> AsyncStream<ByteBuffer> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<ByteBuffer>.makeStream(bufferingPolicy: .bufferingNewest(2))
        continuation.yield(try frame())
        continuation.onTermination = { _ in Task { await self.remove(id) } }
        listeners[id] = continuation
        return stream
    }

    private func remove(_ id: UUID) { listeners[id] = nil }

    nonisolated func events() -> Response {
        Response(
            status: .ok,
            headers: [.contentType: "text/event-stream", .cacheControl: "no-cache, no-transform"],
            body: .init { writer in
                for await message in try await self.subscribe() {
                    try await writer.write(message)
                }
                try await writer.finish(nil)
            })
    }

    func tick() async {
        while !Task.isCancelled {
            let volume = try? AudioOutput().state(settings: audioOutputs)
            if volume != state.volume {
                state.volume = volume
                publish()
            }
            if state.monitor && ContinuousClock.now - lastUpdate > .seconds(15) {
                offline()
            }
            if ContinuousClock.now - lastHeartbeat >= .seconds(15) {
                for listener in listeners.values { listener.yield(ByteBuffer(string: "event: heartbeat\ndata: {}\n\n")) }
                lastHeartbeat = .now
            }
            try? await Task.sleep(for: .seconds(1))
        }
        for listener in listeners.values { listener.finish() }
    }

    private func offline() {
        state.monitor = false
        state.music = Snapshot()
        state.artwork = [:]
        publish()
    }

    private func receive(_ snapshot: Snapshot) {
        lastUpdate = .now
        state.apply(snapshot)
        publish()
    }

    func monitor(_ assets: Assets) async {
        while !Task.isCancelled {
            do { try await connect(assets) } catch {
                FileHandle.standardError.write(Data("Playback monitor unavailable. Retrying.\n".utf8))
            }
            input = nil
            offline()
            try? await Task.sleep(for: .seconds(10))
        }
    }

    private func connect(_ assets: Assets) async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("mac-api-" + UUID().uuidString)
        try fm.createDirectory(
            at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let library = dir.appendingPathComponent("Monitor.dylib")
        try assets.dylib.write(to: library)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", assets.loader, library.path]
        process.environment = ["PATH": "/usr/bin:/bin"]
        let commands = Pipe()
        let output = Pipe()
        process.standardInput = commands
        process.standardOutput = output
        try process.run()
        input = commands.fileHandleForWriting
        let handle = output.fileHandleForReading
        defer {
            try? commands.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }
        try await withTaskCancellationHandler {
            let stream = AsyncThrowingStream<Snapshot, Error>(bufferingPolicy: .bufferingNewest(1)) {
                continuation in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        var pending = Data()
                        // A fixed-size Foundation read can wait for the next snapshot
                        // to fill the buffer. Drain the pipe as soon as bytes arrive.
                        while true {
                            let chunk = handle.availableData
                            guard !chunk.isEmpty else { break }
                            pending.append(chunk)
                            while let end = pending.firstIndex(of: 10) {
                                let snapshot = try JSONDecoder().decode(Snapshot.self, from: pending[..<end])
                                continuation.yield(snapshot)
                                pending.removeSubrange(...end)
                            }
                        }
                        continuation.finish()
                    } catch { continuation.finish(throwing: error) }
                }
            }
            for try await snapshot in stream { receive(snapshot) }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
