import Foundation
import Testing
@testable import IslandCore

@Suite("Calendar rules")
struct CalendarRulesTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000) // a fixed instant
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func event(_ id: String, startIn minutes: Double, length: Double = 30, allDay: Bool = false) -> CalendarEvent {
        let s = t0.addingTimeInterval(minutes * 60)
        return CalendarEvent(id: id, title: id, start: s, end: s.addingTimeInterval(length * 60), isAllDay: allDay)
    }

    @Test func nextBusyDay() {
        let byDay: [Int: [CalendarEvent]] = [3: [event("a", startIn: 0)], 9: [event("b", startIn: 0)], 12: []]
        #expect(CalendarRules.nextBusyDay(after: 1, in: byDay)?.day == 3)
        #expect(CalendarRules.nextBusyDay(after: 3, in: byDay)?.day == 9)
        #expect(CalendarRules.nextBusyDay(after: 9, in: byDay) == nil)
    }

    @Test func meetingLinks() {
        #expect(CalendarRules.meetingURL(url: URL(string: "https://us02web.zoom.us/j/123"), location: nil, notes: nil) != nil)
        #expect(CalendarRules.meetingURL(url: nil, location: "Room 4", notes: "Join: https://meet.google.com/abc-defg-hij thanks")?.host == "meet.google.com")
        #expect(CalendarRules.meetingURL(url: nil, location: "https://teams.microsoft.com/l/meetup-join/x", notes: nil) != nil)
        #expect(CalendarRules.meetingURL(url: URL(string: "https://example.com"), location: "Cafe", notes: "see https://docs.google.com/x") == nil)
    }

    @Test func countdownText() {
        #expect(CalendarRules.countdown(to: t0.addingTimeInterval(9 * 60 + 5), from: t0) == "10m")
        #expect(CalendarRules.countdown(to: t0.addingTimeInterval(60 * 65), from: t0) == "1h 5m")
        #expect(CalendarRules.countdown(to: t0.addingTimeInterval(7200), from: t0) == "2h")
        #expect(CalendarRules.countdown(to: t0.addingTimeInterval(-30), from: t0) == "now")
    }

    @Test func phases() {
        let lead: TimeInterval = 600
        #expect(CalendarRules.phase(events: [event("later", startIn: 30)], now: t0, lead: lead) == .idle)
        #expect(CalendarRules.phase(events: [event("soon", startIn: 8)], now: t0, lead: lead) == .upcoming(event("soon", startIn: 8)))
        #expect(CalendarRules.phase(events: [event("now", startIn: -2)], now: t0, lead: lead) == .started(event("now", startIn: -2)))
        // Started more than 5 minutes ago: no longer shown.
        #expect(CalendarRules.phase(events: [event("old", startIn: -6)], now: t0, lead: lead) == .idle)
        // All-day events never count down.
        #expect(CalendarRules.phase(events: [event("holiday", startIn: 5, allDay: true)], now: t0, lead: lead) == .idle)
        // A just-started event wins over the next upcoming one.
        let both = [event("a", startIn: -1), event("b", startIn: 4)]
        #expect(CalendarRules.phase(events: both, now: t0, lead: lead) == .started(both[0]))
    }

    @Test func wakesAtLeadBoundaryThenEveryMinute() {
        let lead: TimeInterval = 600
        let e = event("m", startIn: 30)
        let w1 = CalendarRules.nextWake(events: [e], now: t0, lead: lead, calendar: cal)!
        #expect(abs(w1.timeIntervalSince(t0) - 20 * 60) < 0.001)        // lead time starts
        let during = t0.addingTimeInterval(22 * 60 + 15)                   // 7m45s before start
        let w2 = CalendarRules.nextWake(events: [e], now: during, lead: lead, calendar: cal)!
        #expect(abs(w2.timeIntervalSince(during) - 45) < 0.001)           // next minute of the countdown
    }

    @Test func rowTimes() {
        var c = cal
        c.locale = Locale(identifier: "en_US_POSIX")
        let now = t0
        let live = event("live", startIn: -10)
        #expect(CalendarRules.rowTime(live, day: now, now: now, calendar: c).hasPrefix("Now · until"))
        let later = event("later", startIn: 60)
        #expect(!CalendarRules.rowTime(later, day: now, now: now, calendar: c).contains("–"))
        let tomorrow = c.date(byAdding: .day, value: 1, to: now)!
        let e2 = CalendarEvent(id: "x", title: "x", start: tomorrow, end: tomorrow.addingTimeInterval(1800))
        #expect(CalendarRules.rowTime(e2, day: tomorrow, now: now, calendar: c).contains("–"))
        // Continuing from yesterday.
        let overnight = CalendarEvent(id: "o", title: "o", start: now.addingTimeInterval(-86_400), end: now.addingTimeInterval(3600))
        #expect(CalendarRules.rowTime(overnight, day: now, now: now, calendar: c).hasPrefix("Until"))
        #expect(CalendarRules.rowTime(event("h", startIn: 0, allDay: true), day: now, now: now, calendar: c) == "All day")
    }

    @Test func joinProminence() {
        let url = URL(string: "https://meet.google.com/x")!
        var soon = event("s", startIn: 5); soon.meetingURL = url
        var hours = event("h", startIn: 180); hours.meetingURL = url
        #expect(CalendarRules.joinIsImminent(soon, now: t0, lead: 600))
        #expect(!CalendarRules.joinIsImminent(hours, now: t0, lead: 600))
        #expect(!CalendarRules.joinIsImminent(event("n", startIn: 5), now: t0, lead: 600)) // no link
    }

    @Test func groupsMultiDayEvents() {
        let start = cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 22))!
        let trip = CalendarEvent(id: "trip", title: "Trip", start: start, end: start.addingTimeInterval(26 * 3600))
        let snap = CalendarSnapshot.group([trip], month: start, calendar: cal)
        #expect(snap.eventsByDay[29]?.count == 1)
        #expect(snap.eventsByDay[30]?.count == 1)
        #expect(snap.eventsByDay[1] == nil)   // December isn't in this month
    }
}
