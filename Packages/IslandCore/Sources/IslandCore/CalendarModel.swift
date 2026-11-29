import Foundation

/// One calendar event as the island shows it (a value copy of an EKEvent; no EventKit here).
public struct CalendarEvent: Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var color: ActivityTint?
    public var calendarTitle: String?
    public var location: String?
    /// Zoom / Meet / Teams / Webex link found in the event, if any.
    public var meetingURL: URL?

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, color: ActivityTint? = nil,
                calendarTitle: String? = nil, location: String? = nil, meetingURL: URL? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.color = color
        self.calendarTitle = calendarTitle
        self.location = location
        self.meetingURL = meetingURL
    }
}

/// What the idle panel needs: events for the visible month, keyed by day of month.
public struct CalendarSnapshot: Sendable, Equatable {
    /// Day of month (1…31) → that day's events, sorted (all-day first, then by start).
    public var eventsByDay: [Int: [CalendarEvent]]
    /// The month these days belong to (any date inside it).
    public var month: Date

    public init(eventsByDay: [Int: [CalendarEvent]], month: Date) {
        self.eventsByDay = eventsByDay
        self.month = month
    }

    public static func group(_ events: [CalendarEvent], month: Date, calendar: Calendar = .current) -> CalendarSnapshot {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return .init(eventsByDay: [:], month: month) }
        var byDay: [Int: [CalendarEvent]] = [:]
        for e in events {
            // An event can span days: list it on each day of this month it touches.
            var day = calendar.startOfDay(for: max(e.start, interval.start))
            let last = min(e.isAllDay ? e.end.addingTimeInterval(-1) : e.end, interval.end.addingTimeInterval(-1))
            while day <= last {
                byDay[calendar.component(.day, from: day), default: []].append(e)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        for k in byDay.keys {
            byDay[k]?.sort { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return a.start < b.start
            }
        }
        return .init(eventsByDay: byDay, month: month)
    }
}

/// What the idle panel's calendar side can show.
public enum CalendarPanelState: Sendable, Equatable {
    /// Calendar is off: the day and month only, for a clean look.
    case off
    /// The user refused Calendar access.
    case denied
    case events(CalendarSnapshot)
}

/// Pure calendar rules (tested): meeting links, countdown text, what to show and when to wake.
public enum CalendarRules {
    /// Meeting links in an event's URL, location or notes.
    public static func meetingURL(url: URL?, location: String?, notes: String?) -> URL? {
        if let url, isMeeting(url) { return url }
        for text in [location, notes].compactMap({ $0 }) {
            guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { break }
            for m in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let u = m.url, isMeeting(u) { return u }
            }
        }
        return nil
    }

    static func isMeeting(_ u: URL) -> Bool {
        guard let host = u.host?.lowercased() else { return false }
        return host.hasSuffix("zoom.us") || host == "meet.google.com" || host.hasSuffix("teams.microsoft.com")
            || host.hasSuffix("teams.live.com") || host.hasSuffix("webex.com") || host == "facetime.apple.com"
            || host.hasSuffix("whereby.com") || host.hasSuffix("around.co")
    }

    /// The time line for an event row on `day`: under way, continuing from an earlier day,
    /// ended, or a plain start (or range, for days other than today).
    public static func rowTime(_ e: CalendarEvent, day: Date, now: Date, calendar: Calendar = .current) -> String {
        if e.isAllDay { return "All day" }
        let t = Date.FormatStyle(date: .omitted, time: .shortened)
        let dayStart = calendar.startOfDay(for: day)
        let isToday = calendar.isDate(day, inSameDayAs: now)
        if e.start < dayStart { return "Until \(e.end.formatted(t))" }                // continues from an earlier day
        if isToday, e.start <= now, now < e.end { return "Now · until \(e.end.formatted(t))" }
        if !isToday { return "\(e.start.formatted(t)) – \(e.end.formatted(t))" }
        return e.start.formatted(t)
    }

    /// Whether a Join button should be prominent: today, within the lead time or under way.
    public static func joinIsImminent(_ e: CalendarEvent, now: Date, lead: TimeInterval) -> Bool {
        e.meetingURL != nil && !e.isAllDay && now < e.end && e.start.timeIntervalSince(now) <= lead
    }

    /// Compact countdown: "now", "4m", "1h 5m", "2h".
    public static func countdown(to start: Date, from now: Date) -> String {
        let minutes = Int(ceil(start.timeIntervalSince(now) / 60))
        if minutes <= 0 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    public enum Phase: Equatable, Sendable {
        case idle
        /// Within the lead time before `event` starts.
        case upcoming(CalendarEvent)
        /// `event` started less than `startedWindow` ago.
        case started(CalendarEvent)
    }

    /// How long a just-started event stays in the island.
    public static let startedWindow: TimeInterval = 5 * 60

    /// The phase at `now`, from timed events (all-day events never count down).
    public static func phase(events: [CalendarEvent], now: Date, lead: TimeInterval) -> Phase {
        let timed = events.filter { !$0.isAllDay }.sorted { $0.start < $1.start }
        if let s = timed.last(where: { $0.start <= now && now < $0.start.addingTimeInterval(startedWindow) && now < $0.end }) {
            return .started(s)
        }
        if let u = timed.first(where: { $0.start > now && $0.start.timeIntervalSince(now) <= lead }) {
            return .upcoming(u)
        }
        return .idle
    }

    /// When the phase or its text can next change: the next minute while counting down, else the
    /// next lead-time boundary or start/expiry. nil when nothing is coming.
    public static func nextWake(events: [CalendarEvent], now: Date, lead: TimeInterval, calendar: Calendar = .current) -> Date? {
        var candidates: [Date] = []
        switch phase(events: events, now: now, lead: lead) {
        case .upcoming(let e):
            // Re-render on the next minute boundary of the countdown (and at the start itself).
            let secondsToStart = e.start.timeIntervalSince(now)
            let toNextMinute = secondsToStart.truncatingRemainder(dividingBy: 60)
            candidates.append(now.addingTimeInterval(toNextMinute > 0.5 ? toNextMinute : 60))
            candidates.append(e.start)
        case .started(let e):
            candidates.append(min(e.end, e.start.addingTimeInterval(startedWindow)))
        case .idle:
            break
        }
        for e in events where !e.isAllDay {
            let leadStart = e.start.addingTimeInterval(-lead)
            if leadStart > now { candidates.append(leadStart) }
            if e.start > now { candidates.append(e.start) }
        }
        // Midnight: the idle panel's "today" changes.
        if let midnight = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) {
            candidates.append(midnight)
        }
        return candidates.filter { $0 > now }.min()
    }
}

extension CalendarRules {
    /// The first day after `day` this month that has events ("Up next" under an empty day).
    public static func nextBusyDay(after day: Int, in byDay: [Int: [CalendarEvent]]) -> (day: Int, events: [CalendarEvent])? {
        guard let d = byDay.keys.filter({ $0 > day && !(byDay[$0]?.isEmpty ?? true) }).min() else { return nil }
        return (d, byDay[d] ?? [])
    }
}
