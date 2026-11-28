import IslandCore
import IslandRender

/// Placeholder activities so Compact, Peek and side bubbles can be seen before the M2 providers.
/// Static content on purpose: a ticking countdown would wake the app every second.
@MainActor
final class DemoActivities {
    private let coordinator: IslandCoordinator
    private let ids = ["demo.music", "demo.timer", "demo.build", "demo.alert"]

    init(coordinator: IslandCoordinator) { self.coordinator = coordinator }

    func startAll() {
        coordinator.upsert(Activity(id: "demo.music", priority: .media, title: "Midnight City",
                                    subtitle: "M83 · Hurry Up, We're Dreaming", symbol: "music.note",
                                    trailingSymbol: "waveform", progress: 0.42))
        coordinator.upsert(Activity(id: "demo.timer", priority: .timerEnding, title: "Focus",
                                    subtitle: "Pomodoro 2 of 4", symbol: "timer", trailingText: "24:12"))
        coordinator.upsert(Activity(id: "demo.build", priority: .ambient, title: "Building Zenith",
                                    subtitle: "xcodebuild · Release", symbol: "hammer.fill", trailingText: "62%", progress: 0.62))
    }

    func peekAirPods() {
        coordinator.peek(Activity(id: "demo.airpods", priority: .hud, title: "AirPods Pro connected",
                                  subtitle: "82%", symbol: "airpodspro", progress: 0.82), duration: .milliseconds(2500))
    }

    func peekVolume() {
        let level = LevelState(kind: .volume, value: 0.625)
        coordinator.showLevel(Activity(id: "hud.level", priority: .hud, title: level.title, subtitle: "63%",
                                       symbol: level.symbol, progress: level.value, level: level))
    }

    func criticalAlert() {
        coordinator.upsert(Activity(id: "demo.alert", priority: .critical, title: "Battery at 5%",
                                    subtitle: "Plug in soon", symbol: "battery.0percent", trailingText: "5%"))
    }

    func endAll() { ids.forEach(coordinator.end) }
}
