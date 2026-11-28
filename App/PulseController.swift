import AppKit
import IslandCore
import IslandRender
import IslandUI
import Observation
import Providers

/// Starts and stops the M2 · Pulse providers as their Settings toggles change. Each provider is
/// event-driven, so an enabled provider with nothing happening costs nothing.
@MainActor
final class PulseController {
    private let coordinator: IslandCoordinator
    private let prefs: ZenithPreferences
    private lazy var hud = HUDController(sink: coordinator)
    private lazy var nowPlaying = NowPlayingProvider(sink: coordinator)
    private lazy var battery = BatteryProvider(sink: coordinator)
    private lazy var privacy = PrivacyIndicatorProvider(sink: coordinator)
    private lazy var bluetooth = BluetoothDeviceProvider(sink: coordinator)
    private var applied: [String: Bool] = [:]

    init(coordinator: IslandCoordinator, prefs: ZenithPreferences) {
        self.coordinator = coordinator
        self.prefs = prefs
    }

    func start() {
        coordinator.onMediaAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggle: self.nowPlaying.send(.toggle)
            case .next: self.nowPlaying.send(.next)
            case .previous: self.nowPlaying.send(.previous)
            case .seek(let t): self.nowPlaying.seek(to: t)
            case .showOutputs: self.showOutputMenu()
            }
        }
        apply(launch: true)
        observe()
    }

    /// The media panel's output button: a menu of speakers, headphones and AirPlay devices.
    private func showOutputMenu() {
        let menu = NSMenu()
        let current = AudioOutputs.defaultOutput
        for d in AudioOutputs.devices() {
            let item = ClosureMenuItem(d.name) { AudioOutputs.setDefaultOutput(d.id) }
            item.image = NSImage(systemSymbolName: d.symbol, accessibilityDescription: nil)
            item.state = d.id == current ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Sound Settings…") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
        })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Whether HUD replacement is on but waiting for Accessibility.
    var hudNeedsAccessibility: Bool { prefs.replaceSystemHUDs && !hud.isActive }

    func requestAccessibility() { hud.setEnabled(true, prompt: true) }

    private func observe() {
        withObservationTracking {
            _ = prefs.replaceSystemHUDs
            _ = prefs.nowPlayingEnabled
            _ = prefs.trackChangePeeks
            _ = prefs.batteryEnabled
            _ = prefs.privacyIndicatorEnabled
            _ = prefs.bluetoothDevicesEnabled
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.apply(launch: false)
                self?.observe()
            }
        }
    }

    private func apply(launch: Bool) {
        // Turning HUDs on in Settings shows macOS's Accessibility prompt. At launch it's shown once
        // ever (the feature is on by default, and without the prompt nothing told you it needs
        // permission); after that the menu bar item and Settings button ask.
        let askAtLaunch = launch && !UserDefaults.standard.bool(forKey: "askedAccessibilityAtLaunch")
        toggle("hud", prefs.replaceSystemHUDs, on: { [hud] in
            if askAtLaunch { UserDefaults.standard.set(true, forKey: "askedAccessibilityAtLaunch") }
            hud.setEnabled(true, prompt: !launch || askAtLaunch)
        }, off: { [hud] in hud.setEnabled(false, prompt: false) })
        nowPlaying.peeksOnTrackChange = prefs.trackChangePeeks
        toggle("nowPlaying", prefs.nowPlayingEnabled, on: nowPlaying.start, off: nowPlaying.stop)
        toggle("battery", prefs.batteryEnabled, on: battery.start, off: battery.stop)
        toggle("privacy", prefs.privacyIndicatorEnabled, on: privacy.start, off: privacy.stop)
        toggle("bluetooth", prefs.bluetoothDevicesEnabled, on: bluetooth.start, off: bluetooth.stop)
    }

    private func toggle(_ key: String, _ value: Bool, on: () -> Void, off: () -> Void) {
        guard applied[key] != value else { return }
        let wasOn = applied[key] ?? false
        applied[key] = value
        if value { on() } else if wasOn { off() }
    }

    func stopAll() {
        hud.setEnabled(false, prompt: false)
        nowPlaying.stop()
        battery.stop()
        privacy.stop()
        bluetooth.stop()
    }
}
