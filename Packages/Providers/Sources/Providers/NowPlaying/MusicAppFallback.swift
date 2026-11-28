import AppKit
import IslandCore

/// Fallback when the helper can't run: Music and Spotify broadcast every track change as a
/// distributed notification, which needs no permission. Controls go through AppleScript, so the
/// first button press asks for Automation permission (PLAN.md §9). No artwork on this path.
@MainActor
final class MusicAppFallback {
    private let onState: @MainActor (NowPlayingState) -> Void
    private var observers: [NSObjectProtocol] = []
    private var activeApp: String?

    init(onState: @escaping @MainActor (NowPlayingState) -> Void) { self.onState = onState }

    var canControl: Bool { true }

    func start() {
        let dnc = DistributedNotificationCenter.default()
        let sources = [("com.apple.Music.playerInfo", "com.apple.Music"), ("com.spotify.client.PlaybackStateChanged", "com.spotify.client")]
        for (name, bundle) in sources {
            observers.append(dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] n in
                let info = n.userInfo ?? [:]
                let state = Self.parse(info, bundle: bundle)
                MainActor.assumeIsolated {
                    self?.activeApp = bundle
                    self?.onState(state)
                }
            })
        }
    }

    func stop() {
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
        observers.removeAll()
    }

    nonisolated static func parse(_ info: [AnyHashable: Any], bundle: String) -> NowPlayingState {
        let playing = (info["Player State"] as? String) == "Playing"
        var duration = (info["Total Time"] as? NSNumber)?.doubleValue
        if let d = duration, bundle == "com.apple.Music" || d > 10_000 { duration = d / 1000 } // milliseconds
        return NowPlayingState(isPlaying: playing, title: info["Name"] as? String, artist: info["Artist"] as? String,
                               album: info["Album"] as? String, duration: duration,
                               elapsed: (info["Playback Position"] as? NSNumber)?.doubleValue, elapsedAt: .now,
                               rate: playing ? 1 : 0, bundleID: bundle, artworkID: nil)
    }

    func send(_ command: MediaCommand) {
        guard let bundle = activeApp else { return }
        let app = bundle == "com.spotify.client" ? "Spotify" : "Music"
        let verb: String = switch command {
        case .toggle: "playpause"
        case .play: "play"
        case .pause: "pause"
        case .next: "next track"
        case .previous: "previous track"
        }
        NSAppleScript(source: "tell application \"\(app)\" to \(verb)")?.executeAndReturnError(nil)
    }
}
