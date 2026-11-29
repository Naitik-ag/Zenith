import Foundation

/// Countdown labels and the Pomodoro cycle. Pure, so every rule is tested.
public enum TimerRules {
    /// "4:59", "1:02:03"; rounds up so a fresh 5-minute timer reads 5:00, not 4:59.
    public static func label(remaining: TimeInterval) -> String {
        let s = max(0, Int(remaining.rounded(.up)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Spoken form for VoiceOver ("4 minutes, 59 seconds").
    public static func spoken(remaining: TimeInterval) -> String {
        Duration.seconds(max(0, remaining.rounded(.up))).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}

/// The lengths a Pomodoro cycle uses. Classic is 4 × 25 minutes with 5-minute breaks, then 15.
public struct PomodoroPlan: Equatable, Hashable, Sendable {
    public var focus: Int
    public var shortBreak: Int
    public var longBreak: Int
    public var rounds: Int

    public init(focus: Int, shortBreak: Int, longBreak: Int, rounds: Int) {
        self.focus = focus
        self.shortBreak = shortBreak
        self.longBreak = longBreak
        self.rounds = rounds
    }

    public static let focusRange = 5...120
    public static let shortBreakRange = 1...30
    public static let longBreakRange = 5...60
    public static let roundsRange = 1...8

    public static let classic = PomodoroPlan(focus: 25, shortBreak: 5, longBreak: 15, rounds: 4)
    public static let deepWork = PomodoroPlan(focus: 50, shortBreak: 10, longBreak: 30, rounds: 3)
    public static let sprint = PomodoroPlan(focus: 15, shortBreak: 3, longBreak: 10, rounds: 4)

    /// Named presets, in menu order; anything else is "Custom".
    public static let presets: [(name: String, plan: PomodoroPlan)] = [("Classic", .classic), ("Deep Work", .deepWork), ("Sprint", .sprint)]
    public var presetName: String? { Self.presets.first { $0.plan == self }?.name }

    /// Every value inside its range, so a hand-edited default can't make a 0-minute phase.
    public var clamped: PomodoroPlan {
        PomodoroPlan(focus: focus.clamped(to: Self.focusRange), shortBreak: shortBreak.clamped(to: Self.shortBreakRange),
                     longBreak: longBreak.clamped(to: Self.longBreakRange), rounds: rounds.clamped(to: Self.roundsRange))
    }

    /// VoiceOver: "25-minute focus, 5-minute breaks, 4 rounds".
    public var spokenSummary: String {
        "\(focus)-minute focus, \(shortBreak)-minute breaks, \(rounds) round\(rounds == 1 ? "" : "s")"
    }

    /// "25 / 5 min · 4 rounds"
    public var summary: String { "\(focus) / \(shortBreak) min · \(rounds) round\(rounds == 1 ? "" : "s")" }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}

public enum PomodoroPhase: Equatable, Sendable {
    case focus(round: Int)
    case shortBreak(afterRound: Int)
    case longBreak

    public func minutes(in plan: PomodoroPlan) -> Int {
        switch self {
        case .focus: plan.focus
        case .shortBreak: plan.shortBreak
        case .longBreak: plan.longBreak
        }
    }

    /// `rounds` focus rounds with short breaks between, then a long break, then round 1 again.
    /// A one-round plan goes focus, long break, focus.
    public func next(in plan: PomodoroPlan) -> PomodoroPhase {
        switch self {
        case .focus(let r): r >= plan.rounds ? .longBreak : .shortBreak(afterRound: r)
        case .shortBreak(let r): .focus(round: r + 1)
        case .longBreak: .focus(round: 1)
        }
    }

    public var isBreak: Bool { if case .focus = self { false } else { true } }

    public var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        }
    }

    public func subtitle(in plan: PomodoroPlan) -> String {
        switch self {
        case .focus(let r): plan.rounds == 1 ? "\(plan.focus) min focus" : "Round \(r) of \(plan.rounds)"
        case .shortBreak: "Stretch, look away"
        case .longBreak: "Take a real break"
        }
    }
}

/// Download progress: "42%", or the size so far when the total isn't known.
public enum DownloadRules {
    public static func trailing(fraction: Double?, completed: Int64) -> String {
        if let f = fraction, f.isFinite, f >= 0 { return "\(min(99, Int((f * 100).rounded(.down))))%" }
        return ByteCountFormatter.string(fromByteCount: completed, countStyle: .file)
    }

    /// Browsers download into "name.crdownload", "name.part", "name.download".
    public static func displayName(_ url: URL) -> String {
        var u = url
        while ["crdownload", "part", "download", "partial"].contains(u.pathExtension.lowercased()) { u.deletePathExtension() }
        return u.lastPathComponent
    }
}
