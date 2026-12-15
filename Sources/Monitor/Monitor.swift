import Foundation
import Shared

@MainActor
private final class Monitor {
    static let shared = Monitor()
    private let media = MediaRemote()
    private let pipe = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: .main)
    private let fallback = DispatchSource.makeTimerSource(queue: .main)
    private var commands = Data()
    private var scheduled = false
    private var pending = false
    private var reading = false
    private var revision = 0

    func start() {
        let parent = getppid()
        _ = NotificationCenter.default.addObserver(forName: nil, object: nil, queue: nil) {
            [weak self] event in
            let name = event.name.rawValue
            if name.hasPrefix("kMRMediaRemote") || name.hasPrefix("_MRMediaRemote") {
                Task { @MainActor in self?.schedule() }
            }
        }
        media.subscribe(.main)
        pipe.setEventHandler { [weak self] in
            guard let self else { exit(0) }
            let chunk = FileHandle.standardInput.availableData
            guard !chunk.isEmpty else { exit(0) }
            commands.append(chunk)
            while let end = commands.firstIndex(of: 10) {
                if let request = try? JSONDecoder().decode(RemoteCommand.self, from: commands[..<end]) {
                    media.command(request)
                }
                commands.removeSubrange(...end)
            }
            schedule()
        }
        pipe.resume()
        fallback.schedule(deadline: .now() + .milliseconds(200), repeating: .seconds(5))
        fallback.setEventHandler { [weak self] in
            guard getppid() == parent else { exit(0) }
            self?.schedule()
        }
        fallback.resume()
    }

    // 合并短时间内的重复通知，同一时间只读取一次。
    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(65)) { [self] in
            scheduled = false
            if reading { pending = true } else { refresh() }
        }
    }

    private func refresh() {
        revision += 1
        let token = revision
        reading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) { [self] in
            guard reading, revision == token else { return }
            revision += 1
            reading = false
            schedule()
        }
        media.read { [self] snapshot in
            guard token == revision else { return }
            reading = false
            guard var line = try? JSONEncoder().encode(snapshot) else { return }
            line.append(10)
            do { try FileHandle.standardOutput.write(contentsOf: line) } catch { exit(0) }
            if pending {
                pending = false
                schedule()
            }
        }
    }
}

@c(monitor)
public func startMonitor() {
    DispatchQueue.main.async { Monitor.shared.start() }
    dispatchMain()
}
