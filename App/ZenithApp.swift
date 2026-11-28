import AppKit
import IslandCore
import IslandRender

/// Zenith is an agent app (`LSUIElement`): no Dock icon, no main menu, never activates itself.
@main
@MainActor
enum ZenithMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: IslandController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        // Debug switches, settable as launch arguments, e.g. `-ZenithMorphEngine swiftui`.
        let engine = MorphEngineKind(rawValue: defaults.string(forKey: "ZenithMorphEngine") ?? "") ?? .coreAnimation
        let island = IslandController(engine: engine, screen: screen)
        island.onQuit = { NSApp.terminate(nil) }
        island.setShowsOutline(defaults.bool(forKey: "ZenithOutline"))
        island.setAllowsCapture(defaults.bool(forKey: "ZenithAllowCapture"))
        if let s = defaults.string(forKey: "ZenithInitialState"), let state = IslandState(rawValue: s) {
            island.transition(to: state, motion: MorphMotion.none)
        }
        island.show()
        self.island = island

        // Measurement driver: `-ZenithBenchmarkCycles 20 -ZenithBenchmarkIntervalMs 700 [-ZenithBenchmarkQuit YES]`.
        let cycles = defaults.integer(forKey: "ZenithBenchmarkCycles")
        if cycles > 0 {
            let ms = max(defaults.integer(forKey: "ZenithBenchmarkIntervalMs"), 50)
            let delay = defaults.integer(forKey: "ZenithBenchmarkDelayMs")
            let quit = defaults.bool(forKey: "ZenithBenchmarkQuit")
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(delay))
                island.runBenchmark(cycles: cycles, interval: .milliseconds(ms)) {
                    if quit { NSApp.terminate(nil) }
                }
            }
        }
    }
}
