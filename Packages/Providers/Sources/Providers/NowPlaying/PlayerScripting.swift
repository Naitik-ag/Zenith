import Foundation

/// App-specific extras over Apple Events, for what MediaRemote doesn't expose (Spotify's shuffle,
/// repeat and song link; Music's favourite). Runs off the main thread: the first call shows
/// macOS's Automation prompt, and AppleScript blocks until the user answers.
public enum PlayerScripting {
    public static let spotify = "com.spotify.client"
    public static let music = "com.apple.Music"
    static let musicToggleFavorite = "tell application \"Music\" to set favorited of current track to not (favorited of current track)"

    private static let queue = DispatchQueue(label: "dev.debz.zenith.applescript")

    /// Fire and forget.
    static func run(_ source: String) {
        queue.async { _ = execute(source) }
    }

    /// Returns the script's string/boolean result, or nil on error (e.g. Automation denied).
    public static func evaluate(_ source: String) async -> String? {
        await withCheckedContinuation { c in
            queue.async { c.resume(returning: execute(source)) }
        }
    }

    private static func execute(_ source: String) -> String? {
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil else { return nil }
        if result.descriptorType == typeAEList, result.numberOfItems > 0 {
            return (1...result.numberOfItems).compactMap { result.atIndex($0).map(text) }.joined(separator: ",")
        }
        return text(result)
    }

    private static func text(_ d: NSAppleEventDescriptor) -> String {
        switch d.descriptorType {
        case typeTrue: "true"
        case typeFalse: "false"
        case typeBoolean: d.booleanValue ? "true" : "false"
        default: d.stringValue ?? ""
        }
    }

    /// Spotify's shuffle and repeat flags (asks for Automation the first time).
    public static func spotifyModes() async -> (shuffle: Bool, repeating: Bool)? {
        guard let r = await evaluate("tell application \"Spotify\" to {shuffling, repeating}") else { return nil }
        let parts = r.split(separator: ",").map { $0 == "true" }
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    /// A shareable https link for the current Spotify track.
    public static func spotifyLink() async -> URL? {
        guard let uri = await evaluate("tell application \"Spotify\" to spotify url of current track") else { return nil }
        return spotifyWebURL(fromURI: uri)
    }

    /// `spotify:track:ID` → `https://open.spotify.com/track/ID`. Pure, tested.
    public static func spotifyWebURL(fromURI uri: String) -> URL? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else { return nil }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }
}

/// Strips release noise from titles: "Song (Remastered 2011)" → "Song". Pure, tested.
public enum TitleCleaner {
    private static let patterns: [NSRegularExpression] = [
        #"\s*[\(\[][^\)\]]*\b(remaster(ed)?|remix(ed)?|live|mono|stereo|deluxe|edit|version|mix|bonus track|official (music )?video|lyric video|audio)\b[^\)\]]*[\)\]]"#,
        #"\s+[-–—]\s+.*\b(remaster(ed)?|radio edit|single version|live|mono|stereo|bonus track|edit)\b.*$"#,
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    public static func clean(_ title: String) -> String {
        var t = title
        for p in patterns {
            t = p.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "")
        }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? title : t
    }
}
