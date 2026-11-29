import Foundation

/// What the closed island shows when nothing is live (Alcove's idle activity). Off by default:
/// an empty notch is the calmest state.
public enum IdleActivity: String, CaseIterable, Sendable, Codable {
    case off, battery, clock, date

    public var title: String {
        switch self {
        case .off: "None"
        case .battery: "Battery"
        case .clock: "Clock"
        case .date: "Date"
        }
    }

    public static let activityID = "idle"

    /// Seconds until the clock's label changes (the next minute) or the date's (midnight).
    public static func nextChange(for kind: IdleActivity, from now: Date, calendar: Calendar = .current) -> TimeInterval? {
        switch kind {
        case .clock:
            let next = calendar.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
            return max(1, next.timeIntervalSince(now))
        case .date:
            let next = calendar.startOfDay(for: now.addingTimeInterval(86_400))
            return max(1, next.timeIntervalSince(now))
        case .off, .battery:
            return nil
        }
    }
}
