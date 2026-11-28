import AppKit
import IslandCore
import os

/// Replaces the macOS volume, brightness and keyboard-light HUDs with the island's (PLAN.md §3.2).
///
/// A key is consumed only when Zenith can both apply the change and show it. Otherwise it goes on
/// to macOS, which shows its own HUD: when the island is hidden (paused, full screen), when the
/// output has no volume control, when the lid is closed, and for ⌥-modified keys (macOS opens
/// the matching settings pane for those).
@MainActor
public final class HUDController {
    private weak var sink: ActivitySink?
    private lazy var tap = MediaKeyTap { [weak self] key, mods in self?.handle(key, mods) ?? false }
    private let volume = SystemVolume()
    private lazy var brightness = DisplayBrightness()
    private lazy var keyboard = KeyboardBacklight()
    private var axObserver: NSObjectProtocol?
    private let log = Logger(subsystem: "dev.debz.zenith", category: "hud")
    /// Remembered so the keyboard-light toggle key restores the previous level.
    private var keyboardBeforeOff: Double = 0.5

    public init(sink: ActivitySink) { self.sink = sink }

    public private(set) var isEnabled = false

    /// True once the tap is live. False when Accessibility hasn't been granted yet.
    public var isActive: Bool { tap.isRunning }

    public func setEnabled(_ on: Bool, prompt: Bool) {
        isEnabled = on
        log.info("HUD replacement \(on ? "on" : "off", privacy: .public); Accessibility trusted: \(MediaKeyTap.isTrusted)")
        if on {
            if tap.start() {
                log.info("Media key tap running")
            } else {
                log.info("Media key tap waiting for Accessibility")
                if prompt { MediaKeyTap.requestTrust() }
                waitForTrust()
            }
        } else {
            tap.stop()
            stopWaiting()
        }
    }

    /// macOS posts this distributed notification whenever the Accessibility list changes, so the tap
    /// starts the moment the user ticks Zenith (no polling).
    private func waitForTrust() {
        guard axObserver == nil else { return }
        axObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            // The trust database updates just after the notification.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, self.isEnabled else { return }
                if self.tap.start() {
                    self.log.info("Accessibility granted; media key tap running")
                    self.stopWaiting()
                }
            }
        }
    }

    private func stopWaiting() {
        if let axObserver { DistributedNotificationCenter.default().removeObserver(axObserver) }
        axObserver = nil
    }

    // MARK: - Keys

    private func handle(_ key: MediaKey, _ mods: NSEvent.ModifierFlags) -> Bool {
        log.debug("key \(key.code.rawValue) down=\(key.isDown) canShow=\(self.sink?.canShowHUD ?? false)")
        guard let sink, sink.canShowHUD else { return false }
        let fine = mods.contains(.option) && mods.contains(.shift)
        if mods.contains(.option), !fine { return false } // ⌥ + key opens System Settings
        switch key.code {
        case .soundUp, .soundDown, .mute:
            return handleVolume(key, fine: fine, sink: sink)
        case .brightnessUp, .brightnessDown:
            return handleBrightness(key, fine: fine, sink: sink)
        case .illuminationUp, .illuminationDown, .illuminationToggle:
            return handleKeyboard(key, fine: fine, sink: sink)
        }
    }

    private func handleVolume(_ key: MediaKey, fine: Bool, sink: ActivitySink) -> Bool {
        guard volume.canSetVolume, var level = volume.volume else { return false }
        // Key-up: consume it too (macOS would otherwise see half a press), and play the
        // "volume changed" pop if the user has that turned on in Sound settings.
        guard key.isDown else {
            if key.code != .mute { playFeedback() }
            return true
        }
        var muted = volume.isMuted
        var bump = 0
        switch key.code {
        case .mute:
            if key.isRepeat { return true }
            muted.toggle()
            volume.isMuted = muted
        case .soundUp:
            if muted { muted = false; volume.isMuted = false } else if level >= 1 { bump = 1 }
            level = LevelMath.step(level, up: true, fine: fine)
            volume.volume = level
        default:
            if level <= 0 { bump = -1 }
            level = LevelMath.step(level, up: false, fine: fine)
            volume.volume = level
        }
        sink.showLevel(Self.activity(.init(kind: .volume, value: level, muted: muted, deviceName: volume.deviceName,
                                           decibels: volume.decibels, bump: bump, bumpCount: nextBump(bump))))
        return true
    }

    private func handleBrightness(_ key: MediaKey, fine: Bool, sink: ActivitySink) -> Bool {
        guard let b = brightness, let id = b.builtInDisplay, let current = b.brightness(of: id) else { return false }
        guard key.isDown else { return true }
        let up = key.code == .brightnessUp
        let bump = up && current >= 0.999 ? 1 : (!up && current <= 0.001 ? -1 : 0)
        let value = LevelMath.step(current, up: up, fine: fine)
        b.setBrightness(value, of: id)
        let screenName = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }?.localizedName
        sink.showLevel(Self.activity(.init(kind: .brightness, value: value, deviceName: screenName,
                                           bump: bump, bumpCount: nextBump(bump))))
        return true
    }

    private func handleKeyboard(_ key: MediaKey, fine: Bool, sink: ActivitySink) -> Bool {
        guard let kb = keyboard else { return false }
        guard key.isDown else { return true }
        let current = kb.brightness
        let value: Double
        switch key.code {
        case .illuminationToggle:
            if key.isRepeat { return true }
            if current > 0 { keyboardBeforeOff = current; value = 0 } else { value = max(keyboardBeforeOff, LevelMath.coarse) }
        default:
            value = LevelMath.step(current, up: key.code == .illuminationUp, fine: fine)
        }
        let bump = key.code == .illuminationUp && current >= 0.999 ? 1 : (key.code == .illuminationDown && current <= 0.001 ? -1 : 0)
        kb.brightness = value
        sink.showLevel(Self.activity(.init(kind: .keyboard, value: value, bump: bump, bumpCount: nextBump(bump))))
        return true
    }

    /// Counts presses past either end, so each one replays the overshoot bounce.
    private var bumps = 0
    private func nextBump(_ bump: Int) -> Int {
        if bump != 0 { bumps += 1 }
        return bumps
    }

    /// One activity id for every level HUD, so switching from volume to brightness updates in place.
    static func activity(_ level: LevelState) -> Activity {
        let pct = LevelMath.percent(level.value)
        return Activity(id: "hud.level", priority: .hud, title: level.title,
                        subtitle: level.muted ? "Muted" : "\(pct)%", symbol: level.symbol,
                        progress: level.value, level: level)
    }

    // MARK: - Feedback sound

    private static let feedbackURL = URL(fileURLWithPath: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff")
    private lazy var feedbackSound: NSSound? = NSSound(contentsOf: Self.feedbackURL, byReference: true)

    /// Sound settings › "Play feedback when volume is changed" (`com.apple.sound.beep.feedback`).
    private func playFeedback() {
        guard UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1 else { return }
        feedbackSound?.stop()
        feedbackSound?.play()
    }
}
