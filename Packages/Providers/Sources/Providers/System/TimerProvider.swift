import AppKit
import Foundation
import IslandCore

/// Timers and Pomodoro (PLAN §3.4). Started from the menu bar or the island's right-click menu;
/// the countdown lives in the ears and the open card has a Stop button.
///
/// Cost: one wakeup a second while a countdown runs (the ears show seconds); nothing otherwise.
@MainActor
public final class TimerProvider {
    public static let timerID = "timer"
    public static let pomodoroID = "pomodoro"
    private weak var sink: ActivitySink?

    // A plain timer
    public private(set) var timerEnds: Date?
    private var timerTotal: TimeInterval = 0
    private var timerLabel = "Timer"
    private var pausedRemaining: TimeInterval?
    public var isTimerPaused: Bool { pausedRemaining != nil }
    public var isTimerRunning: Bool { timerEnds != nil || pausedRemaining != nil }

    // Pomodoro
    public private(set) var phase: PomodoroPhase?
    private var phaseEnds: Date?
    /// The plan the running phase was started with (its length and "Round 2 of 4" come from it).
    public private(set) var phasePlan: PomodoroPlan = .classic

    private var tick: Task<Void, Never>?
    public var playsSounds: () -> Bool = { true }
    /// The user's Pomodoro lengths, read when each phase starts (a change applies from the next one).
    public var plan: () -> PomodoroPlan = { .classic }
    public var onChange: () -> Void = {}

    public init(sink: ActivitySink) { self.sink = sink }

    // MARK: - Timer

    public func startTimer(minutes: Int, label: String = "Timer") {
        timerTotal = TimeInterval(minutes * 60)
        timerEnds = Date().addingTimeInterval(timerTotal)
        timerLabel = label
        pausedRemaining = nil
        changed()
    }

    public func pauseOrResumeTimer() {
        if let r = pausedRemaining {
            timerEnds = Date().addingTimeInterval(r)
            pausedRemaining = nil
        } else if let e = timerEnds {
            pausedRemaining = max(0, e.timeIntervalSinceNow)
            timerEnds = nil
        }
        changed()
    }

    public func stopTimer() {
        timerEnds = nil
        pausedRemaining = nil
        sink?.end(Self.timerID)
        changed()
    }

    // MARK: - Pomodoro

    public func startPomodoro() {
        let plan = plan().clamped
        phasePlan = plan
        phase = .focus(round: 1)
        phaseEnds = Date().addingTimeInterval(TimeInterval(plan.focus * 60))
        changed()
    }

    public func skipPhase() {
        guard let p = phase else { return }
        advance(from: p, announce: false)
    }

    public func stopPomodoro() {
        phase = nil
        phaseEnds = nil
        sink?.end(Self.pomodoroID)
        changed()
    }

    public func stopAll() {
        stopTimer()
        stopPomodoro()
        tick?.cancel()
        tick = nil
    }

    /// The open card's button.
    public func performAction(_ id: String) {
        if id == Self.timerID { stopTimer() }
        if id == Self.pomodoroID { stopPomodoro() }
    }

    // MARK: - Ticking

    private func changed() {
        publish()
        onChange()
        tick?.cancel()
        guard timerEnds != nil || phaseEnds != nil else { tick = nil; return }
        tick = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                // Wake on the second boundary of the soonest countdown, so labels change on time.
                let next = [self?.timerEnds, self?.phaseEnds].compactMap { $0 }.map { $0.timeIntervalSinceNow }.min() ?? 1
                let frac = next - next.rounded(.down)
                try? await Task.sleep(for: .seconds(frac > 0.02 ? frac : 1))
                guard !Task.isCancelled, let self else { return }
                self.publish()
            }
        }
    }

    private func publish() {
        let now = Date()
        if let e = timerEnds, e.timeIntervalSince(now) <= 0.05 {
            timerEnds = nil
            sink?.end(Self.timerID)
            sink?.peek(Activity(id: "timer.done", priority: .critical, title: timerLabel, subtitle: "Done",
                                symbol: "timer", trailingText: "Done", tint: .orange), duration: .milliseconds(4000))
            sound("Hero")
            onChange()
        } else if timerEnds != nil || pausedRemaining != nil {
            let remaining = pausedRemaining ?? timerEnds!.timeIntervalSince(now)
            var a = Activity(id: Self.timerID, priority: remaining <= 60 ? .timerEnding : .ambient, title: timerLabel,
                             subtitle: pausedRemaining != nil ? "Paused" : "Ends at \(timerEnds!.formatted(date: .omitted, time: .shortened))",
                             symbol: pausedRemaining != nil ? "pause.circle" : "timer",
                             trailingText: TimerRules.label(remaining: remaining),
                             progress: timerTotal > 0 ? 1 - remaining / timerTotal : nil, tint: .orange)
            a.actionTitle = "Stop"
            sink?.upsert(a)
        }
        if let p = phase, let e = phaseEnds {
            let remaining = e.timeIntervalSince(now)
            if remaining <= 0.05 {
                advance(from: p, announce: true)
                return
            }
            let total = TimeInterval(p.minutes(in: phasePlan) * 60)
            var a = Activity(id: Self.pomodoroID, priority: .ambient, title: p.title, subtitle: p.subtitle(in: phasePlan),
                             symbol: p.isBreak ? "cup.and.saucer.fill" : "brain.head.profile",
                             trailingText: TimerRules.label(remaining: remaining), progress: 1 - remaining / total,
                             tint: p.isBreak ? .green : .red)
            a.actionTitle = "Stop"
            sink?.upsert(a)
        }
    }

    private func advance(from p: PomodoroPhase, announce: Bool) {
        let plan = plan().clamped
        let next = p.next(in: plan)
        let minutes = next.minutes(in: plan)
        phasePlan = plan
        phase = next
        phaseEnds = Date().addingTimeInterval(TimeInterval(minutes * 60))
        if announce {
            sink?.peek(Activity(id: "pomodoro.change", priority: .hud, title: next.title,
                                subtitle: "\(minutes) min", symbol: next.isBreak ? "cup.and.saucer.fill" : "brain.head.profile",
                                trailingText: "\(minutes) min", tint: next.isBreak ? .green : .red), duration: .milliseconds(3000))
            sound("Glass")
        }
        changed()
    }

    private func sound(_ name: String) {
        guard playsSounds(), let s = NSSound(named: name)?.copy() as? NSSound else { return }
        s.volume = 0.5
        s.play()
    }
}
