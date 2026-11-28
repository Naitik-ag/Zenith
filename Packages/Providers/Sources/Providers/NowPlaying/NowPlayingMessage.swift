import Foundation

/// One line from the Now Playing helper (see Helpers/NowPlaying/ZenithNowPlaying.m). Pure, tested.
public enum NowPlayingMessage: Equatable, Sendable {
    case ready
    case none
    case artwork(id: String, data: Data)
    case state(NowPlayingState)
    case error(String)

    public init?(line: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = obj["type"] as? String else { return nil }
        switch type {
        case "ready": self = .ready
        case "none": self = .none
        case "error": self = .error(obj["message"] as? String ?? "unknown")
        case "artwork":
            guard let id = obj["id"] as? String, let b64 = obj["data"] as? String,
                  let data = Data(base64Encoded: b64) else { return nil }
            self = .artwork(id: id, data: data)
        case "state":
            func num(_ k: String) -> Double? { (obj[k] as? NSNumber)?.doubleValue }
            func str(_ k: String) -> String? { (obj[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            self = .state(NowPlayingState(
                isPlaying: (obj["playing"] as? Bool) ?? false,
                title: str("title"), artist: str("artist"), album: str("album"),
                duration: num("duration"), elapsed: num("elapsed"),
                elapsedAt: num("elapsedAt").map { Date(timeIntervalSince1970: $0) } ?? .now,
                rate: num("rate"), bundleID: str("bundle"), artworkID: str("artworkId"),
                commands: (obj["commands"] as? [NSNumber])?.map(\.intValue),
                shuffleMode: (obj["shuffle"] as? NSNumber)?.intValue, repeatMode: (obj["repeat"] as? NSNumber)?.intValue,
                liked: (obj["liked"] as? NSNumber)?.boolValue, explicit: (obj["explicit"] as? NSNumber)?.boolValue ?? false
            ))
        default:
            return nil
        }
    }
}

public struct NowPlayingState: Equatable, Sendable {
    public var isPlaying: Bool
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: TimeInterval?
    public var elapsed: TimeInterval?
    public var elapsedAt: Date
    public var rate: Double?
    public var bundleID: String?
    public var artworkID: String?
    /// Supported MRMediaRemoteCommand ids; nil from sources that don't report them (fallback).
    public var commands: [Int]?
    /// MediaRemote shuffle mode (1 off, 2 albums, 3 songs) and repeat mode (1 off, 2 one, 3 all).
    public var shuffleMode: Int?
    public var repeatMode: Int?
    public var liked: Bool?
    public var explicit: Bool

    public init(isPlaying: Bool, title: String? = nil, artist: String? = nil, album: String? = nil, duration: TimeInterval? = nil,
                elapsed: TimeInterval? = nil, elapsedAt: Date = .now, rate: Double? = nil, bundleID: String? = nil, artworkID: String? = nil,
                commands: [Int]? = nil, shuffleMode: Int? = nil, repeatMode: Int? = nil, liked: Bool? = nil, explicit: Bool = false) {
        self.isPlaying = isPlaying
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsed = elapsed
        self.elapsedAt = elapsedAt
        self.rate = rate
        self.bundleID = bundleID
        self.artworkID = artworkID
        self.commands = commands
        self.shuffleMode = shuffleMode
        self.repeatMode = repeatMode
        self.liked = liked
        self.explicit = explicit
    }

    /// Identity of the track, for "track changed" peeks (artwork arrives later, so it's not part of it).
    public var trackKey: String { [title, artist, album].map { $0 ?? "" }.joined(separator: "\u{1F}") }
}
