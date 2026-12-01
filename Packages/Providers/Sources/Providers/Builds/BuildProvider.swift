import AppKit
import Foundation
import IslandCore

/// Builds in progress (Gradle and Xcode) as live activities that count up while they run, then a
/// peek when one fails or finishes after a while. Fed by `XcodeBuildWatcher` and by Gradle's
/// init script through the Activity API.
///
/// Cost: nothing at rest. While a build runs, one wakeup a second for the elapsed label.
@MainActor
public final class BuildProvider {
    /// Builds' own tint (purple), whichever tool: green and red stay for done and failed.
    public static let tint = ActivityTint(hex: "#BF5AF2")!
    public static let androidStudio = "com.google.android.studio"
    public static let xcode = "com.apple.dt.Xcode"

    struct Run {
        var tool: BuildTool
        var project: String
        var detail: String?
        var started: Date
        var app: String?
        var sync: Bool
    }

    private weak var sink: ActivitySink?
    private var runs: [String: Run] = [:]
    private var tick: Task<Void, Never>?
    /// A sound when a build finishes (Settings).
    public var playsSound: () -> Bool = { false }
    public var now: () -> Date = { Date() }

    public init(sink: ActivitySink) { self.sink = sink }

    public var isRunning: Bool { !runs.isEmpty }

    static func activityID(_ key: String) -> String {
        // Stable and short: build ids end up in the ears' bookkeeping.
        var h: UInt64 = 0xcbf29ce484222325
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return "build." + String(h, radix: 36)
    }

    /// A build began. A second start for a build already running is ignored (Gradle reports the
    /// start twice on a configuration cache miss).
    public func started(key: String, tool: BuildTool, project: String, detail: String? = nil, app: String? = nil,
                        sync: Bool = false, at: Date? = nil) {
        guard runs[key] == nil else { return }
        runs[key] = Run(tool: tool, project: project, detail: detail, started: at ?? now(), app: app, sync: sync)
        tick?.cancel()
        tick = nil // re-aim the wakeup at when this one should appear
        publish()
    }

    public func isTracking(_ key: String) -> Bool { runs[key] != nil }

    /// A build ended. `duration` overrides the time Zenith saw it run (Xcode's log knows better).
    /// A build Zenith never saw start still gets its failure announced.
    public func ended(key: String, outcome: BuildOutcome, tool: BuildTool, project: String? = nil,
                      duration: TimeInterval? = nil, app: String? = nil, sync: Bool = false) {
        let run = runs.removeValue(forKey: key)
        sink?.end(Self.activityID(key))
        let took = duration ?? run.map { now().timeIntervalSince($0.started) }
        let isSync = run?.sync ?? sync
        defer { publish() }
        guard BuildRules.announces(outcome, duration: took, sync: isSync) else { return }
        let name = project ?? run?.project ?? tool.title
        let failed = outcome == .failed
        let what = isSync ? "Sync" : "Build"
        let subtitle = took.map { failed ? "\(what) failed after \(BuildRules.spoken($0))" : (isSync ? "Synced in" : "Built in") + " \(BuildRules.spoken($0))" }
            ?? (failed ? "\(what) failed" : (isSync ? "Synced" : "Built"))
        // The peek's value: how long a success took (the check and green already say done).
        var a = Activity(id: "build.done", priority: .hud, title: name, subtitle: subtitle,
                         symbol: failed ? "xmark.circle.fill" : "checkmark.circle.fill",
                         trailingText: failed ? "Failed" : took.map(BuildRules.elapsed) ?? "Done", tint: failed ? .red : .green)
        a.appBundleID = app ?? run?.app
        sink?.peek(a, duration: .milliseconds(failed ? 4000 : 2600))
        if playsSound() { Self.chime(failed: failed) }
    }

    /// Every build of one tool ends without a word (its source was turned off, or Xcode quit).
    public func endAll(_ tool: BuildTool) {
        for (key, r) in runs where r.tool == tool {
            runs[key] = nil
            sink?.end(Self.activityID(key))
        }
        publish()
    }

    public func keys(for tool: BuildTool) -> [String] { runs.filter { $0.value.tool == tool }.map(\.key) }

    public func stop() {
        tick?.cancel()
        tick = nil
        for key in runs.keys { sink?.end(Self.activityID(key)) }
        runs.removeAll()
    }

    private func publish() {
        let t = now()
        for (key, r) in runs where t.timeIntervalSince(r.started) > BuildRules.staleAfter {
            runs[key] = nil
            sink?.end(Self.activityID(key))
        }
        for (key, r) in runs where t.timeIntervalSince(r.started) >= BuildRules.showAfter {
            let subtitle = r.sync ? "Syncing" : r.detail.map { "Building · \($0)" } ?? "Building"
            var a = Activity(id: Self.activityID(key), priority: .ambient, title: r.project, subtitle: subtitle,
                             symbol: "hammer.fill", trailingText: BuildRules.elapsed(t.timeIntervalSince(r.started)),
                             updatedAt: r.started, tint: Self.tint)
            a.appBundleID = r.app
            sink?.upsert(a)
        }
        schedule()
    }

    private func schedule() {
        guard let oldest = runs.values.map(\.started).min() else {
            tick?.cancel()
            tick = nil
            return
        }
        guard tick == nil else { return }
        // Wake on whole seconds since the oldest build started, so its label changes on time (and
        // a new build appears once it passes `showAfter`).
        let t = now()
        let newest = runs.values.map(\.started).max() ?? oldest
        let reveal = BuildRules.showAfter - t.timeIntervalSince(newest)
        let age = t.timeIntervalSince(oldest)
        let wait = min(1 - age.truncatingRemainder(dividingBy: 1), reveal > 0 ? reveal : .infinity) + 0.01
        tick = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.tick = nil
            self.publish()
        }
    }

    private static func chime(failed: Bool) {
        guard let s = NSSound(named: failed ? "Basso" : "Glass")?.copy() as? NSSound else { return }
        s.volume = 0.4
        s.play()
    }
}
