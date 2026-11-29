import AppKit
import Foundation
import IOKit.pwr_mgt
import IslandCore
import os

/// Keep Awake (Alcove's utility, PLAN §3.4): stops the Mac sleeping, and optionally the display,
/// for a while or until turned off. A coffee-cup activity shows it in the island.
///
/// Cost: one `IOPMAssertion` while on, and one sleeping task that wakes only when the compact label
/// changes ("2h" → "1h" → "59m" …) or the time is up. Nothing at all while off.
@MainActor
public final class KeepAwakeProvider {
    public static let activityID = "keepawake"
    private weak var sink: ActivitySink?
    private var assertion: IOPMAssertionID = 0
    private var task: Task<Void, Never>?
    private let log = Logger(subsystem: "dev.debz.zenith", category: "keepawake")

    /// When it ends (nil = until turned off). Only meaningful while `isOn`.
    public private(set) var endsAt: Date?
    public private(set) var isOn = false
    /// Keep the display on too, not just the system (Settings).
    public var keepsDisplayOn: () -> Bool = { true }
    public var onChange: () -> Void = {}

    public init(sink: ActivitySink) { self.sink = sink }

    /// Turn on for `duration` (nil = indefinitely). Calling again restarts with the new duration.
    public func start(for duration: Duration?) {
        stopAssertion()
        let type = (keepsDisplayOn() ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep) as CFString
        let ok = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Zenith Keep Awake" as CFString, &assertion)
        guard ok == kIOReturnSuccess else {
            log.error("keep awake: assertion failed \(ok)")
            return
        }
        isOn = true
        endsAt = duration.map { Date().addingTimeInterval(Double($0.components.seconds)) }
        update()
        onChange()
    }

    public func stop() {
        guard isOn else { return }
        stopAssertion()
        isOn = false
        endsAt = nil
        task?.cancel()
        task = nil
        sink?.end(Self.activityID)
        onChange()
    }

    private func stopAssertion() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
    }

    /// Publish the activity, then sleep until its label next changes (or the time is up).
    private func update() {
        task?.cancel()
        guard isOn else { return }
        let remaining = endsAt.map { $0.timeIntervalSinceNow }
        if let r = remaining, r <= 0.5 {
            stop()
            sink?.peek(Activity(id: "keepawake.ended", priority: .hud, title: "Keep Awake",
                                subtitle: "Your Mac can sleep again", symbol: "cup.and.saucer.fill", trailingText: "Ended", tint: .orange),
                       duration: .milliseconds(2000))
            return
        }
        let until = endsAt.map { $0.formatted(date: .omitted, time: .shortened) }
        var activity = Activity(
            id: Self.activityID, priority: .ambient,
            title: "Keeping Awake",
            subtitle: until.map { "Until \($0)" } ?? "Until you turn it off",
            symbol: "cup.and.heat.waves.fill",
            trailingText: remaining.map(KeepAwakeRules.label(remaining:)) ?? "∞",
            tint: .orange)
        activity.actionTitle = "Turn Off"
        sink?.upsert(activity)
        guard let r = remaining else { return }
        let wait = KeepAwakeRules.nextChange(remaining: r)
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.05))
            guard !Task.isCancelled else { return }
            self?.update()
        }
    }
}

/// Hourly chime (Alcove's utility): a soft sound on the hour, quiet from 22:00 to 08:00.
/// One wakeup per hour while on.
@MainActor
public final class HourlyChime {
    private var task: Task<Void, Never>?

    public init() {}

    public func start() {
        guard task == nil else { return }
        task = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(KeepAwakeRules.untilNextHour(from: Date()) + 0.2))
                guard !Task.isCancelled else { return }
                let hour = Calendar.current.component(.hour, from: Date())
                guard (8..<22).contains(hour), let sound = NSSound(named: "Glass")?.copy() as? NSSound else { continue }
                sound.volume = 0.4
                sound.play()
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
    }
}
