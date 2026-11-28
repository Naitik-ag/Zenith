import AppKit
import EventKit
import IslandCore
import os

/// Calendar events (PLAN.md §3.4, Alcove's calendar): a countdown activity before each timed event,
/// a "starting now" peek (with Join for Zoom/Meet/Teams), and the month's events for the idle panel.
///
/// Event-driven: EventKit's change notification, the day changing, waking from sleep, and one task
/// sleeping until the next moment that matters (`CalendarRules.nextWake`). It wakes once a minute
/// only while a countdown is on screen. Asks for Calendar access only when the user turns it on.
@MainActor
public final class CalendarProvider {
    public static let activityID = "calendar.next"

    private weak var sink: ActivitySink?
    private let store = EKEventStore()
    private var observers: [NSObjectProtocol] = []
    private var wakeTask: Task<Void, Never>?
    private var events: [CalendarEvent] = []
    private var announcedStart: Set<String> = []
    private var running = false
    private let log = Logger(subsystem: "dev.debz.zenith", category: "calendar")

    /// Minutes before an event that the countdown appears.
    public var leadMinutes = 10 { didSet { if running, leadMinutes != oldValue { reschedule() } } }
    /// Calendar identifiers to leave out.
    public var excludedCalendars: Set<String> = [] { didSet { if running, excludedCalendars != oldValue { reload() } } }
    public var playsSoundOnStart = false
    /// The idle panel's data. Called after every reload, on denial and when stopped.
    public var onState: (@MainActor (CalendarPanelState) -> Void)?

    public init(sink: ActivitySink) { self.sink = sink }

    public static var authorization: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    public static var hasAccess: Bool { authorization == .fullAccess }
    public static var isDenied: Bool { authorization == .denied || authorization == .restricted || authorization == .writeOnly }

    /// Turns the feature on. Shows macOS's Calendar prompt the first time (user-initiated only).
    public func start(requestAccess: Bool) {
        guard !running else { return }
        running = true
        if Self.hasAccess {
            begin()
        } else if requestAccess, Self.authorization == .notDetermined {
            Task { @MainActor [weak self] in
                let granted = (try? await self?.store.requestFullAccessToEvents()) ?? false
                guard let self, self.running else { return }
                if granted { self.begin() } else { self.log.info("Calendar access not granted"); self.onState?(.denied) }
            }
        } else if Self.isDenied {
            onState?(.denied)
        }
    }

    public func stop() {
        running = false
        wakeTask?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        events = []
        sink?.end(Self.activityID)
        onState?(.off)
    }

    /// Calendars the user can choose from (title, colour, id), for Settings.
    public func calendars() -> [(id: String, title: String, color: NSColor)] {
        guard Self.hasAccess else { return [] }
        return store.calendars(for: .event).map { ($0.calendarIdentifier, $0.title, $0.color ?? .systemRed) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private func begin() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        })
        observers.append(nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        })
        reload()
    }

    // MARK: - Data

    private func reload() {
        guard running, Self.hasAccess else { return }
        let cal = Calendar.current
        let now = Date()
        guard let month = cal.dateInterval(of: .month, for: now),
              let horizon = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) else { return }
        let end = max(month.end, horizon)
        let calendars = store.calendars(for: .event).filter { !excludedCalendars.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { events = []; onState?(.events(CalendarSnapshot(eventsByDay: [:], month: now))); reschedule(); return }
        let predicate = store.predicateForEvents(withStart: month.start, end: end, calendars: calendars)
        events = store.events(matching: predicate)
            .filter { $0.status != .canceled && !Self.declined($0) }
            .map(Self.value)
        onState?(.events(CalendarSnapshot.group(events, month: now)))
        reschedule()
    }

    /// Events you declined don't count down.
    private static func declined(_ e: EKEvent) -> Bool {
        e.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    private static func value(_ e: EKEvent) -> CalendarEvent {
        let c = e.calendar?.color?.usingColorSpace(.sRGB)
        let tint = c.map { ActivityTint(red: Double($0.redComponent), green: Double($0.greenComponent), blue: Double($0.blueComponent)) }
        // Lift dark calendar colours once, so every surface (bars, dots, countdown) is readable on black.
        return CalendarEvent(id: e.calendarItemIdentifier + "@" + String(e.startDate.timeIntervalSince1970),
                             title: e.title?.isEmpty == false ? e.title! : "Untitled event",
                             start: e.startDate, end: e.endDate, isAllDay: e.isAllDay, color: tint.map(readable),
                             calendarTitle: e.calendar?.title, location: e.location,
                             meetingURL: CalendarRules.meetingURL(url: e.url, location: e.location, notes: e.notes))
    }

    // MARK: - Activity and timing

    private var lead: TimeInterval { TimeInterval(leadMinutes * 60) }

    private func reschedule() {
        wakeTask?.cancel()
        let now = Date()
        present(CalendarRules.phase(events: events, now: now, lead: lead), now: now)
        guard let next = CalendarRules.nextWake(events: events, now: now, lead: lead) else { return }
        let delay = max(0.05, next.timeIntervalSince(now)) + 0.05
        wakeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.reschedule()
        }
    }

    private func present(_ phase: CalendarRules.Phase, now: Date) {
        guard let sink else { return }
        switch phase {
        case .idle:
            sink.end(Self.activityID)
        case .upcoming(let e):
            sink.upsert(Self.activity(e, trailing: CalendarRules.countdown(to: e.start, from: now), subtitle: Self.timeRange(e)))
        case .started(let e):
            let a = Self.activity(e, trailing: "now", subtitle: e.meetingURL != nil ? "Starting now · Join from the island" : "Starting now")
            sink.upsert(a)
            if !announcedStart.contains(e.id) {
                announcedStart.insert(e.id)
                sink.peek(a, duration: .milliseconds(3500))
                if playsSoundOnStart { NSSound(named: "Glass")?.play() }
            }
        }
    }

    static func activity(_ e: CalendarEvent, trailing: String, subtitle: String) -> Activity {
        // Calendar red unless the calendar has its own colour (lifted to stay readable on black).
        Activity(id: activityID, priority: .timerEnding, title: e.title, subtitle: subtitle,
                 symbol: e.meetingURL != nil ? "video.fill" : "calendar", trailingText: trailing,
                 tint: e.color ?? .red, calendarEvent: e)
    }

    static func timeRange(_ e: CalendarEvent) -> String {
        let f = Date.FormatStyle(date: .omitted, time: .shortened)
        return "\(e.start.formatted(f)) – \(e.end.formatted(f))" + (e.location.map { $0.isEmpty ? "" : " · \($0)" } ?? "")
    }

    /// Calendar colours can be dark; lift them to ≥ 4.5:1 on black (same rule as album art).
    static func readable(_ t: ActivityTint) -> ActivityTint {
        Artwork.accent(samples: [(t.red, t.green, t.blue)]) ?? t
    }
}
