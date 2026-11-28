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
    public var showSideBubbles: Bool { didSet { save(showSideBubbles, "showSideBubbles") } }
    public var isPaused: Bool { didSet { save(isPaused, "isPaused") } }
    /// Experimental: put the windows in their own SkyLight space (private API, kill-switched).
    public var pinnedSpace: Bool { didSet { save(pinnedSpace, "pinnedSpace") } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        expandTrigger = ExpandTrigger(rawValue: defaults.string(forKey: "expandTrigger") ?? "") ?? .hover
        displayMode = DisplayMode(rawValue: defaults.string(forKey: "displayMode") ?? "") ?? .mainScreen
        showInFullScreen = defaults.object(forKey: "showInFullScreen") as? Bool ?? false
        hapticsEnabled = defaults.object(forKey: "hapticsEnabled") as? Bool ?? true
        showSideBubbles = defaults.object(forKey: "showSideBubbles") as? Bool ?? true
        isPaused = defaults.object(forKey: "isPaused") as? Bool ?? false
        pinnedSpace = defaults.object(forKey: "pinnedSpace") as? Bool ?? false
    }

    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }
}
