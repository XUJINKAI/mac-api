import Foundation

public struct Player: Codable, Sendable, Equatable {
    public var id: String
    public var displayName: String?
    public var title: String
    public var artist: String
    public var album: String
    public var playing: Bool
    public var duration: Double?
    public var position: Double?
    public var rate: Double
    public var artwork: String?
    public var shuffle: Bool?
    public var repeatMode: String?

    public init(
        id: String, title: String, artist: String = "", album: String = "",
        playing: Bool, duration: Double? = nil, position: Double? = nil, rate: Double = 1
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.playing = playing
        self.duration = duration
        self.position = position
        self.rate = rate
    }
}

public struct Snapshot: Codable, Sendable, Equatable {
    public var active: String?
    public var players: [Player]
    public var sampledAt: Date

    public init(active: String? = nil, players: [Player] = []) {
        self.active = active
        self.players = players
        sampledAt = Date()
    }
}

public struct RemoteCommand: Codable, Sendable {
    public let action: String
    public let value: Double?
    public let player: String?
    public init(_ action: String, value: Double? = nil, player: String? = nil) {
        self.player = player
        self.action = action
        self.value = value
    }
}
