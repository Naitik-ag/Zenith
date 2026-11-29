import Foundation

/// Keep Awake's label ("1:59", "45m") and when it next changes, so the activity is updated only
/// when the text actually differs: one wakeup a minute while on.
public enum KeepAwakeRules {
    /// Minutes are rounded up, so the label never claims less time than is left (and never reads
    /// "0m" while still on). Over an hour it's h:mm, which stays exact without getting longer.
    public static func label(remaining r: TimeInterval) -> String {
        let minutes = max(1, Int((r / 60).rounded(.up)))
        if minutes > 60 { return "\(minutes / 60):\(String(format: "%02d", minutes % 60))" }
        return "\(minutes)m"
    }

    /// Seconds until `label(remaining:)` would read differently.
    public static func nextChange(remaining r: TimeInterval) -> TimeInterval {
        guard r > 0 else { return 0 }
        return r - ((r / 60).rounded(.up) - 1) * 60
    }

    /// Seconds until the next top of the hour (the hourly chime's single wakeup).
    public static func untilNextHour(from date: Date, calendar: Calendar = .current) -> TimeInterval {
        let next = calendar.nextDate(after: date, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? date.addingTimeInterval(3600)
        return next.timeIntervalSince(date)
    }
}
