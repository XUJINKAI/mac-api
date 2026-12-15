import Foundation
import Shared

/// 私有接口集中在这里。函数不存在时停止监听，不向播放器发出全局指令。
@MainActor
struct MediaRemote {
    typealias List =
        @convention(c) (DispatchQueue, @escaping @convention(block) @MainActor (NSArray?) -> Void) -> Void
    typealias Origin = @convention(c) () -> Unmanaged<AnyObject>?
    typealias Path = @convention(c) (AnyObject, AnyObject, AnyObject?) -> Unmanaged<AnyObject>?
    typealias State =
        @convention(c) (AnyObject, DispatchQueue, @escaping @convention(block) @MainActor (UInt32) -> Void) ->
        Void
    typealias Info =
        @convention(c) (
            AnyObject, Bool, DispatchQueue,
            @escaping @convention(block) @MainActor (NSDictionary?, AnyObject?) -> Void
        ) -> Void
    typealias Primary =
        @convention(c) (DispatchQueue, @escaping @convention(block) @MainActor (Int32) -> Void) -> Void
    typealias Subscribe = @convention(c) (DispatchQueue) -> Void

    let clients: List
    let origin: Origin
    let makePath: Path
    let state: State
    let info: Info
    let primary: Primary
    let subscribe: Subscribe

    init() {
        guard
            let library = dlopen(
                "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
        else { exit(2) }
        func symbol<T>(_ name: String) -> T {
            guard let address = dlsym(library, name) else { exit(3) }
            return unsafeBitCast(address, to: T.self)
        }
        clients = symbol("MRMediaRemoteGetNowPlayingClients")
        origin = symbol("MRMediaRemoteGetLocalOrigin")
        makePath = symbol("MRNowPlayingPlayerPathCreate")
        state = symbol("MRMediaRemoteGetPlaybackStateForPlayer")
        info = symbol("MRMediaRemoteGetNowPlayingInfoForPlayer")
        primary = symbol("MRMediaRemoteGetNowPlayingApplicationPID")
        subscribe = symbol("MRMediaRemoteRegisterForNowPlayingNotifications")
    }

    private typealias Send = @convention(c) (Int32, NSDictionary?) -> Bool
    private typealias Seek = @convention(c) (Double) -> Void

    private typealias SendToPlayer =
        @convention(c) (
            Int, NSDictionary?, AnyObject, AnyObject?, DispatchQueue,
            @escaping @convention(block) (AnyObject?) -> Void
        ) -> Bool

    func command(_ request: RemoteCommand) {
        guard let id = request.player else { return global(request) }
        clients(.main) { list in
            guard let list else { return }
            let matches = list.compactMap { $0 as? NSObject }.filter {
                $0.responds(to: NSSelectorFromString("bundleIdentifier"))
                    && $0.value(forKey: "bundleIdentifier") as? String == id
            }
            guard matches.count == 1, let client = matches.first else { return }
            if id == "com.apple.podcasts" {
                guard let local = origin()?.takeUnretainedValue(),
                    let path = makePath(local, client, nil)?.takeRetainedValue()
                else { return }
                sendPodcast(request, path: path)
                return
            }
            // Browser targets can silently redirect to another app. Recheck the primary PID
            // immediately before dispatch, including after the request passed HTTP validation.
            guard client.responds(to: NSSelectorFromString("processIdentifier")),
                let pid = client.value(forKey: "processIdentifier") as? Int32, pid > 0
            else { return }
            primary(.main) { current in
                if pid == current { global(request) }
            }
        }
    }

    private func sendPodcast(_ request: RemoteCommand, path: AnyObject) {
        guard
            let library = dlopen(
                "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
        else { return }
        defer { dlclose(library) }
        guard let address = dlsym(library, "MRMediaRemoteSendCommandToPlayerWithResult") else { return }
        let key: Int
        var options: NSDictionary?
        switch request.action {
        case "play": key = 0
        case "pause": key = 1
        case "seek":
            guard let value = request.value, value.isFinite, value >= 0,
                let symbol = dlsym(library, "kMRMediaRemoteOptionPlaybackPosition")
            else { return }
            key = 24
            options = [symbol.assumingMemoryBound(to: NSString.self).pointee: value]
        default: return
        }
        let send = unsafeBitCast(address, to: SendToPlayer.self)
        _ = send(key, options, path, nil, .main) { _ in }
    }

    private func global(_ request: RemoteCommand) {
        guard
            let library = dlopen(
                "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
        else { return }
        defer { dlclose(library) }
        let keys: [String: Int32] = ["play": 0, "pause": 1, "toggle": 2, "stop": 3, "next": 4, "previous": 5]
        if request.action == "seek", let value = request.value, value.isFinite, value >= 0,
            let address = dlsym(library, "MRMediaRemoteSetElapsedTime")
        {
            unsafeBitCast(address, to: Seek.self)(value)
        } else if let key = keys[request.action], let address = dlsym(library, "MRMediaRemoteSendCommand") {
            _ = unsafeBitCast(address, to: Send.self)(key, nil)
        }
    }

    func read(_ complete: @escaping @MainActor (Snapshot) -> Void) {
        clients(.main) { list in
            guard let list, let local = origin()?.takeUnretainedValue() else { return }
            let group = DispatchGroup()
            var current: Int32 = 0
            var entries: [(Int32, Player)] = []
            group.enter()
            primary(.main) {
                current = $0
                group.leave()
            }

            for case let client as NSObject in list {
                guard client.responds(to: NSSelectorFromString("bundleIdentifier")),
                    client.responds(to: NSSelectorFromString("processIdentifier")),
                    let id = client.value(forKey: "bundleIdentifier") as? String, !id.isEmpty,
                    let pid = client.value(forKey: "processIdentifier") as? Int32, pid > 0,
                    let path = makePath(local, client, nil)?.takeRetainedValue()
                else { continue }
                group.enter()
                state(path, .main) { value in
                    guard value == 1 || value == 2 else {
                        group.leave()
                        return
                    }
                    info(path, true, .main) { metadata, _ in

                        func field(_ key: String) -> Any? {
                            metadata?["kMRMediaRemoteNowPlayingInfo" + key]
                        }
                        func number(_ key: String) -> Double? {
                            guard let v = (field(key) as? NSNumber)?.doubleValue, v.isFinite else {
                                return nil
                            }
                            return v
                        }
                        let rate = number("PlaybackRate") ?? 1
                        var position = number("ElapsedTime")
                        if let start = position, value == 1, let stamp = field("Timestamp") as? Date {
                            position = max(0, start + rate * max(0, -stamp.timeIntervalSinceNow))
                        }
                        var player = Player(
                            id: id, title: field("Title") as? String ?? "",
                            artist: field("Artist") as? String ?? "", album: field("Album") as? String ?? "",
                            playing: value == 1, duration: number("Duration"), position: position, rate: rate)
                        if client.responds(to: NSSelectorFromString("displayName")) {
                            player.displayName = client.value(forKey: "displayName") as? String
                        }
                        if let art = field("ArtworkData") as? Data, !art.isEmpty, art.count <= 2_000_000 {
                            player.artwork = art.base64EncodedString()
                        }
                        entries.append((pid, player))
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) {
                let active = entries.first { $0.0 == current }?.1.id
                var seen = Set<String>()
                let players = entries.sorted { $0.0 < $1.0 }.compactMap {
                    seen.insert($0.1.id).inserted ? $0.1 : nil
                }
                complete(Snapshot(active: active, players: players))
            }
        }
    }
}
