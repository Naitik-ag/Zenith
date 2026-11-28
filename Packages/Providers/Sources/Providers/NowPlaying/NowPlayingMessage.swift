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
                rate: num("rate"), bundleID: str("bundle"), artworkID: str("artworkId")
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

    public init(isPlaying: Bool, title: String? = nil, artist: String? = nil, album: String? = nil, duration: TimeInterval? = nil,
                elapsed: TimeInterval? = nil, elapsedAt: Date = .now, rate: Double? = nil, bundleID: String? = nil, artworkID: String? = nil) {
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
    }

    /// Identity of the track, for "track changed" peeks (artwork arrives later, so it's not part of it).
    public var trackKey: String { [title, artist, album].map { $0 ?? "" }.joined(separator: "\u{1F}") }
}
