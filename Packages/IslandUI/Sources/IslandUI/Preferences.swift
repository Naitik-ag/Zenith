import Foundation
import IslandCore
import Observation

/// User preferences, persisted in `UserDefaults`. Observed by the coordinator and the Settings window.
@MainActor
@Observable
public final class ZenithPreferences {
    public static let shared = ZenithPreferences()

    @ObservationIgnored private let defaults: UserDefaults

    public var expandTrigger: ExpandTrigger { didSet { save(expandTrigger.rawValue, "expandTrigger") } }
    public var displayMode: DisplayMode { didSet { save(displayMode.rawValue, "displayMode") } }
    public var showInFullScreen: Bool { didSet { save(showInFullScreen, "showInFullScreen") } }
    public var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    /// How long the pointer rests on the notch before the island opens (Alcove's "Hover duration").
    public var hoverDelayMs: Int { didSet { save(hoverDelayMs, "hoverDelayMs") } }
    public var showSideBubbles: Bool { didSet { save(showSideBubbles, "showSideBubbles") } }
    public var isPaused: Bool { didSet { save(isPaused, "isPaused") } }
    /// Experimental: put the windows in their own SkyLight space (private API, kill-switched).
    public var pinnedSpace: Bool { didSet { save(pinnedSpace, "pinnedSpace") } }

    // Live activities (M2 · Pulse)
    /// Replace the macOS volume/brightness/keyboard-light HUDs (needs Accessibility).
    public var replaceSystemHUDs: Bool { didSet { save(replaceSystemHUDs, "replaceSystemHUDs") } }
    public var nowPlayingEnabled: Bool { didSet { save(nowPlayingEnabled, "nowPlayingEnabled") } }
    public var trackChangePeeks: Bool { didSet { save(trackChangePeeks, "trackChangePeeks") } }
    public var batteryEnabled: Bool { didSet { save(batteryEnabled, "batteryEnabled") } }
    public var privacyIndicatorEnabled: Bool { didSet { save(privacyIndicatorEnabled, "privacyIndicatorEnabled") } }
    /// Off until the user turns it on: it triggers the Bluetooth permission prompt (§9).
    public var bluetoothDevicesEnabled: Bool { didSet { save(bluetoothDevicesEnabled, "bluetoothDevicesEnabled") } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        expandTrigger = ExpandTrigger(rawValue: defaults.string(forKey: "expandTrigger") ?? "") ?? .hover
        displayMode = DisplayMode(rawValue: defaults.string(forKey: "displayMode") ?? "") ?? .mainScreen
        showInFullScreen = defaults.object(forKey: "showInFullScreen") as? Bool ?? false
        hapticsEnabled = defaults.object(forKey: "hapticsEnabled") as? Bool ?? true
        hoverDelayMs = defaults.object(forKey: "hoverDelayMs") as? Int ?? 30
        showSideBubbles = defaults.object(forKey: "showSideBubbles") as? Bool ?? true
        isPaused = defaults.object(forKey: "isPaused") as? Bool ?? false
        pinnedSpace = defaults.object(forKey: "pinnedSpace") as? Bool ?? false
        replaceSystemHUDs = defaults.object(forKey: "replaceSystemHUDs") as? Bool ?? true
        nowPlayingEnabled = defaults.object(forKey: "nowPlayingEnabled") as? Bool ?? true
        trackChangePeeks = defaults.object(forKey: "trackChangePeeks") as? Bool ?? true
        batteryEnabled = defaults.object(forKey: "batteryEnabled") as? Bool ?? true
        privacyIndicatorEnabled = defaults.object(forKey: "privacyIndicatorEnabled") as? Bool ?? true
        bluetoothDevicesEnabled = defaults.object(forKey: "bluetoothDevicesEnabled") as? Bool ?? false
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }
}
