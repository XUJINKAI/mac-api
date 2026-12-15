import Foundation
import Hummingbird

/// The Podcasts queue accepts a playback identifier, not a public show/episode page URL.
@MainActor
enum PodcastQueue {
    private typealias Object = Unmanaged<AnyObject>?
    private typealias Queue = OpaquePointer
    private typealias SetQueue =
        @convention(c) (
            Queue, NSDictionary, AnyObject, AnyObject?, DispatchQueue,
            @escaping @convention(block) (UInt32, NSArray?) -> Void
        ) -> Void

    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)

    private static func symbol<T>(_ name: String) throws -> T {
        guard let library, let address = dlsym(library, name) else {
            throw HTTPError(.serviceUnavailable, message: "系统不支持指定播客单集播放")
        }
        return unsafeBitCast(address, to: T.self)
    }

    static func play(_ episodeId: Int64) async throws {
        let origin: @convention(c) () -> Object = try symbol("MRMediaRemoteGetLocalOrigin")
        let client: @convention(c) (Int32, NSString) -> Object = try symbol("MRNowPlayingClientCreate")
        let player: @convention(c) (NSString, NSString?) -> Object = try symbol("MRNowPlayingPlayerCreate")
        let path: @convention(c) (AnyObject, AnyObject, AnyObject) -> Object = try symbol(
            "MRNowPlayingPlayerPathCreate")
        let create: @convention(c) (UnsafeRawPointer?, Int32) -> Queue? = try symbol(
            "MRSystemAppPlaybackQueueCreate")
        let destroy: @convention(c) (Queue) -> Void = try symbol("MRSystemAppPlaybackQueueDestroy")
        let tracks: @convention(c) (Queue, NSArray) -> Void = try symbol(
            "MRSystemAppPlaybackQueueSetGenericTrackIdentifiers")
        let immediate: @convention(c) (Queue, Bool) -> Void = try symbol(
            "MRSystemAppPlaybackQueueSetIsRequestingImmediatePlayback")
        let replace: @convention(c) (Queue, Int32) -> Void = try symbol(
            "MRSystemAppPlaybackQueueSetReplaceIntent")
        let option: UnsafePointer<NSString> = try symbol(
            "kMRMediaRemoteOptionAssistantSetQueueTrueCompletion")
        let setQueue: SetQueue = try symbol("MRMediaRemoteSetAppPlaybackQueueForPlayer")

        // Podcast extensions use a generic track queue (5) and play-now intent (2).
        guard let local = origin()?.takeUnretainedValue(),
            let app = client(0, "com.apple.podcasts")?.takeRetainedValue(),
            let podcast = player("Podcasts", nil)?.takeRetainedValue(),
            let target = path(local, app, podcast)?.takeRetainedValue(),
            let queue = create(nil, 5)
        else { throw HTTPError(.serviceUnavailable, message: "无法建立播客播放队列") }
        defer { destroy(queue) }
        tracks(queue, ["podcasts://playPodcast?storeTrackId=\(episodeId)"])
        immediate(queue, true)
        replace(queue, 2)

        let (results, reply) = AsyncStream<Bool>.makeStream()
        setQueue(queue, [option.pointee: true], target, nil, .main) { error, statuses in
            reply.yield(error == 0 && (statuses?.firstObject as? NSNumber)?.intValue == 0)
            reply.finish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { reply.finish() }
        for await accepted in results {
            guard accepted else { throw HTTPError(.badGateway, message: "播客未能播放这集") }
            return
        }
        throw HTTPError(.gatewayTimeout, message: "播客响应超时，请查看播放状态")
    }
}
