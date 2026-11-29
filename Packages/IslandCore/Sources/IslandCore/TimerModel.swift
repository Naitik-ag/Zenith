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

public enum PomodoroPhase: Equatable, Sendable {
    case focus(round: Int)
    case shortBreak(afterRound: Int)
    case longBreak

    public static let rounds = 4
    public static let focusMinutes = 25
    public static let shortBreakMinutes = 5
    public static let longBreakMinutes = 15

    public var minutes: Int {
        switch self {
        case .focus: Self.focusMinutes
        case .shortBreak: Self.shortBreakMinutes
        case .longBreak: Self.longBreakMinutes
        }
    }

    /// Four focus rounds with short breaks between, then a long break, then round 1 again.
    public var next: PomodoroPhase {
        switch self {
        case .focus(let r): r >= Self.rounds ? .longBreak : .shortBreak(afterRound: r)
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

    public var subtitle: String {
        switch self {
        case .focus(let r): "Round \(r) of \(Self.rounds)"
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
