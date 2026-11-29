import AppKit
import IslandCore
import SwiftUI

/// What the panel shows when nothing is live (docs/design/alcove-reference.md, "Idle panel"):
/// the day on the left with its events, the month on the right with a dot on days that have
/// events. Hover a day to preview it; click to pin it (so its Join stays reachable). Redraws once a
/// minute, only while the panel is open. The grid follows the locale's first weekday (Alcove is
/// Monday-first; following the locale is intentional).
struct CalendarHome: View {
    static let red = Color(ActivityTint.red)
    let state: CalendarPanelState
    var weather: WeatherSnapshot? = nil
    let onOpenURL: (URL) -> Void
    @State private var hoveredDay: Int?
    @State private var selectedDay: Int?

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date
            let cal = Calendar.current
            let today = cal.component(.day, from: now)
            let shownDay = hoveredDay ?? selectedDay ?? today
            let shownDate: Date = {
                var c = cal.dateComponents([.year, .month], from: now)
                c.day = shownDay
                return cal.date(from: c) ?? now
            }()
            let snapshot: CalendarSnapshot? = { if case .events(let s) = state { return s } else { return nil } }()
            let sameMonth = snapshot.map { cal.isDate($0.month, equalTo: now, toGranularity: .month) } ?? false
            let dayEvents = sameMonth ? (snapshot?.eventsByDay[shownDay] ?? []) : []
            let isToday = shownDay == today
            let events = isToday ? dayEvents.filter { $0.isAllDay || $0.end > now } : dayEvents
            let hadEventsToday = isToday && !dayEvents.isEmpty
            HStack(alignment: .top, spacing: IslandTokens.Space.l) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(shownDate.formatted(.dateTime.weekday(.wide)).uppercased())
                        .font(IslandTokens.Font.caption.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(isToday ? Self.red : IslandTokens.Color.secondary)
                    Text(shownDate.formatted(.dateTime.day()))
                        .font(IslandTokens.Font.dayNumber)
                        .tracking(-1)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.top, -4)
                    Spacer(minLength: IslandTokens.Space.xs)
                    // A clear day shows the weather instead (Alcove's "show weather on empty days").
                    if isToday, let w = weather, !w.isOld, events.isEmpty, state != .denied {
                        WeatherDayLines(weather: w, dayIsClear: { if case .events = state { return true } else { return false } }())
                    } else {
                    switch state {
                    case .off:
                        EmptyView()
                    case .denied:
                        Text("No calendar access")
                            .font(IslandTokens.Font.body.weight(.semibold))
                        Button("Open Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { onOpenURL(url) }
                        }
                        .buttonStyle(.plain)
                        .font(IslandTokens.Font.caption.weight(.semibold))
                        .foregroundStyle(IslandTokens.Color.accent)
                        .frame(minHeight: IslandTokens.hitTarget, alignment: .leading)
                    case .events:
                        if events.isEmpty {
                            Text(hadEventsToday ? "No more events" : "No events")
                                .font(IslandTokens.Font.body.weight(.semibold))
                            Text(hadEventsToday ? "Rest of the day is clear" : (isToday ? "Your day is clear" : "This day is clear"))
                                .font(IslandTokens.Font.caption)
                                .foregroundStyle(IslandTokens.Color.secondary)
                                .lineLimit(1)
                        } else {
                            // Room for two rows; with more, one row and "+n more" (no overflow).
                            let shown = events.count > 2 ? 1 : events.count
                            EventRows(events: Array(events.prefix(shown)), more: events.count - shown, day: shownDate, now: now,
                                      onOpenURL: onOpenURL)
                        }
                    }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                MonthGrid(today: now, eventsByDay: sameMonth ? (snapshot?.eventsByDay ?? [:]) : [:],
                          hovered: $hoveredDay, selected: $selectedDay)
            }
            .padding(.top, IslandTokens.Space.xs)
            .animation(.easeOut(duration: 0.12), value: hoveredDay ?? selectedDay)
        }
    }
}

/// Event rows: colour bar, title, time line; Join as a pill when the call is imminent, else a glyph.
struct EventRows: View {
    let events: [CalendarEvent]
    let more: Int
    let day: Date
    let now: Date
    let onOpenURL: (URL) -> Void

    var body: some View {
        let lead = TimeInterval(ZenithPreferences.shared.calendarLeadMinutes * 60)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(events) { e in
                let ended = !e.isAllDay && e.end <= now
                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Capsule()
                            .fill(e.color.map(Color.init) ?? CalendarHome.red)
                            .frame(width: 3, height: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title)
                                .font(IslandTokens.Font.body.weight(.semibold))
                                .foregroundStyle(IslandTokens.Color.primary)
                                .strikethrough(ended, color: IslandTokens.Color.secondary)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Text(CalendarRules.rowTime(e, day: day, now: now))
                                    .monospacedDigit()
                                if e.meetingURL != nil, !CalendarRules.joinIsImminent(e, now: now, lead: lead) {
                                    Image(systemName: "video.fill").accessibilityLabel("Video call")
                                }
                            }
                            .font(IslandTokens.Font.caption)
                            .foregroundStyle(IslandTokens.Color.secondary)
                        }
                    }
                    .opacity(ended ? 0.6 : 1)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(e.calendarTitle ?? "")
                    Spacer(minLength: IslandTokens.Space.s)
                    if let url = e.meetingURL, CalendarRules.joinIsImminent(e, now: now, lead: lead) {
                        JoinButton(url: url, iconOnly: true, onOpenURL: onOpenURL)
                    }
                }
            }
            if more > 0 {
                Text("+\(more) more")
                    .font(IslandTokens.Font.caption)
                    .foregroundStyle(IslandTokens.Color.secondary)
            }
        }
    }
}

/// Join a video call. Black on green: ≈ 8.8:1 (white on this green fails 4.5:1). ≥ 28pt tall.
struct JoinButton: View {
    let url: URL
    var large = false
    /// A 28pt round button (rows in the narrow idle column, where a pill would truncate the title).
    var iconOnly = false
    let onOpenURL: (URL) -> Void

    var body: some View {
        Button { onOpenURL(url) } label: {
            Group {
                if iconOnly {
                    Image(systemName: "video.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: IslandTokens.hitTarget, height: IslandTokens.hitTarget)
                        .background(Color(ActivityTint.green), in: Circle())
                } else {
                    Label("Join", systemImage: "video.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: large ? 14 : 12, weight: .semibold))
                        .padding(.horizontal, large ? 16 : 10)
                        .frame(minHeight: large ? 36 : IslandTokens.hitTarget)
                        .background(Color(ActivityTint.green), in: Capsule())
                }
            }
            .foregroundStyle(Color.black)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("Join video call")
        .help(url.host ?? "Join")
    }
}

/// The calendar activity in the open panel. Before the start: a ring that loses one segment per
/// minute of the lead time around the event glyph, and the countdown. Once started: Join leads.
struct EventCard: View {
    let activity: Activity
    let event: CalendarEvent
    let onOpenURL: (URL) -> Void

    var body: some View {
        let tint = activity.tint.map(Color.init) ?? CalendarHome.red
        let started = activity.trailingText == "now"
        let lead = max(1, ZenithPreferences.shared.calendarLeadMinutes)
        let minutesLeft = max(0, Int(ceil(event.start.timeIntervalSinceNow / 60)))
        HStack(alignment: .center, spacing: IslandTokens.Space.m) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(IslandTokens.Color.card)
                CountdownRing(segments: lead, remaining: started ? 0 : min(lead, minutesLeft), color: tint)
                    .frame(width: 40, height: 40)
                Image(systemName: activity.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 48, height: 48)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(IslandTokens.Font.peekTitle)
                    .lineLimit(1)
                if let subtitle = activity.subtitle {
                    Text(subtitle)
                        .font(IslandTokens.Font.body)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: IslandTokens.Space.s)
            if started, let url = event.meetingURL {
                JoinButton(url: url, large: true, onOpenURL: onOpenURL)
            } else {
                VStack(alignment: .trailing, spacing: 4) {
                    if let t = activity.trailingText {
                        Text(t)
                            .font(IslandTokens.Font.hero)
                            .foregroundStyle(tint)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .accessibilityLabel(started ? "Starting now" : "Starts in \(t)")
                    }
                    if let url = event.meetingURL { JoinButton(url: url, onOpenURL: onOpenURL) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// Segmented ring: `remaining` of `segments` lit. Redrawn by the provider's per-minute update only.
struct CountdownRing: View {
    let segments: Int
    let remaining: Int
    let color: Color

    var body: some View {
        let n = max(1, segments)
        let gap = 0.18 / Double(n) + 0.012
        ZStack {
            ForEach(0..<n, id: \.self) { i in
                Circle()
                    .trim(from: Double(i) / Double(n) + gap / 2, to: Double(i + 1) / Double(n) - gap / 2)
                    .stroke(i < remaining ? color : IslandTokens.Color.tertiary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

/// A compact month: weekday initials, days, weekends dimmed, today in a red disc, a dot under days
/// with events (first event's calendar colour). Hover previews a day, click pins it; each day is a
/// button so keyboard and VoiceOver users can reach it.
struct MonthGrid: View {
    let today: Date
    var eventsByDay: [Int: [CalendarEvent]] = [:]
    @Binding var hovered: Int?
    @Binding var selected: Int?
    private let cal = Calendar.current
    /// Six rows every month, so the grid (and the panel) never changes height.
    static let cell = CGSize(width: 22, height: 16)

    init(today: Date, eventsByDay: [Int: [CalendarEvent]] = [:], hovered: Binding<Int?> = .constant(nil), selected: Binding<Int?> = .constant(nil)) {
        self.today = today
        self.eventsByDay = eventsByDay
        self._hovered = hovered
        self._selected = selected
    }

    var body: some View {
        let weeks = Self.weeks(for: today, calendar: cal)
        let todayDay = cal.component(.day, from: today)
        let symbols = Self.weekdaySymbols(cal)
        VStack(alignment: .leading, spacing: 0) {
            Text(today.formatted(.dateTime.month(.wide)).uppercased())
                .font(IslandTokens.Font.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(CalendarHome.red)
                .padding(.leading, 4)
                .padding(.bottom, 1)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { i, s in
                    Text(s)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Self.isWeekend(column: i, cal) ? IslandTokens.Color.tertiaryText : IslandTokens.Color.secondary)
                        .frame(width: Self.cell.width, height: 15)
                        .accessibilityHidden(true)
                }
            }
            // Plain cells; one hover and one click handler for the whole grid (42 per-cell buttons
            // with hover tracking made opening the panel measurably heavier).
            VStack(spacing: 0) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.offset) { col, day in
                            dayCell(day, column: col, isToday: day == todayDay)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = day(at: p, weeks: weeks)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { e in
                guard let d = day(at: e.location, weeks: weeks) else { return }
                selected = selected == d ? nil : d
            })
            // VoiceOver and keyboard: one button per day (not drawn).
            .accessibilityRepresentation {
                VStack {
                    ForEach(weeks.flatMap { $0 }.compactMap { $0 }, id: \.self) { d in
                        Button(dayLabel(d, events: eventsByDay[d]?.count ?? 0, isToday: d == todayDay)) {
                            selected = selected == d ? nil : d
                        }
                        .accessibilityAddTraits(selected == d ? .isSelected : [])
                    }
                }
            }
        }
        .font(IslandTokens.Font.grid)
    }

    private func day(at p: CGPoint, weeks: [[Int?]]) -> Int? {
        let row = Int(p.y / Self.cell.height), col = Int(p.x / Self.cell.width)
        guard weeks.indices.contains(row), (0..<7).contains(col) else { return nil }
        return weeks[row][col]
    }

    private func dayCell(_ day: Int?, column: Int, isToday: Bool) -> some View {
        let events = day.flatMap { eventsByDay[$0] } ?? []
        let dot = events.first.map { $0.color.map(Color.init) ?? IslandTokens.Color.secondary }
        let marked = day != nil && (hovered == day || selected == day)
        return Text(day.map(String.init) ?? "")
            .foregroundStyle(isToday ? Color.white : (Self.isWeekend(column: column, cal) ? IslandTokens.Color.secondary : IslandTokens.Color.primary))
            .frame(width: Self.cell.width, height: Self.cell.height)
            .background {
                // Today: a filled red disc (Calendar.app). Hovered/selected: an outline that
                // doesn't compete with today and keeps the event dot visible.
                if isToday {
                    Circle().fill(CalendarHome.red).frame(width: 16, height: 16)
                } else if marked {
                    Circle().strokeBorder(Color.white.opacity(selected == day ? 0.85 : 0.55), lineWidth: 1).frame(width: 17, height: 17)
                }
            }
            .overlay(alignment: .bottom) {
                if let dot, !isToday {
                    Circle().fill(dot).frame(width: 3, height: 3).offset(y: 1)
                }
            }
    }

    private func dayLabel(_ day: Int, events: Int, isToday: Bool) -> String {
        var c = cal.dateComponents([.year, .month], from: today)
        c.day = day
        let date = cal.date(from: c) ?? today
        let base = date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let count = events == 0 ? "no events" : (events == 1 ? "1 event" : "\(events) events")
        return (isToday ? "Today, " : "") + base + ", " + count
    }

    /// Weekday initials starting at the locale's first weekday.
    static func weekdaySymbols(_ cal: Calendar) -> [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    static func isWeekend(column: Int, _ cal: Calendar) -> Bool {
        let weekday = (cal.firstWeekday - 1 + column) % 7 + 1 // 1 = Sunday
        return weekday == 1 || weekday == 7
    }

    /// Rows of day numbers (nil = padding) for the month containing `date`; always six rows.
    static func weeks(for date: Date, calendar cal: Calendar) -> [[Int?]] {
        guard let interval = cal.dateInterval(of: .month, for: date),
              let days = cal.range(of: .day, in: .month, for: date) else { return [] }
        let firstWeekday = cal.component(.weekday, from: interval.start)
        let lead = (firstWeekday - cal.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: lead) + days.map { Optional($0) }
        while cells.count < 42 { cells.append(nil) } // always six rows
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}

/// The idle panel's left column on a clear day: today's conditions in place of "No events".
struct WeatherDayLines: View {
    let weather: WeatherSnapshot
    /// Calendar is on and today has nothing left, so say so under the weather.
    let dayIsClear: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: weather.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(IslandTokens.Glyph.small)
                    .accessibilityHidden(true)
                Text("\(weather.temperatureText) \(weather.condition)")
                    .font(IslandTokens.Font.body.weight(.semibold))
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
            Text([weather.rangeText, weather.precipitationChance.flatMap { $0 >= 30 ? "\($0)% rain" : nil }]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(IslandTokens.Font.caption.monospacedDigit())
                .foregroundStyle(IslandTokens.Color.secondary)
                .lineLimit(1)
            if dayIsClear {
                Text("No events")
                    .font(IslandTokens.Font.caption)
                    .foregroundStyle(IslandTokens.Color.tertiaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
