import AppKit
import IslandCore
import SwiftUI

/// What the panel shows when nothing is live (docs/design/alcove-reference.md, "Idle panel"):
/// the day on the left with its events, the month on the right with a dot on days that have
/// events. Click a day to open it: a ring springs to it and the day's column blurs across; click
/// it again (or today) to come back. Redraws once a minute, only while the panel is open. The grid
/// follows the locale's first weekday (Alcove is Monday-first; following the locale is intentional).
struct CalendarHome: View {
    static let red = Color(ActivityTint.red)
    let state: CalendarPanelState
    var weather: WeatherSnapshot? = nil
    let onOpenURL: (URL) -> Void
    @State private var hoveredDay: Int?
    @State private var selectedDay: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Day changes: a quick spring for the ring, a blur-slide for the column.
    static let dayChange = Animation.spring(duration: 0.38, bounce: 0.18)

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date
            let cal = Calendar.current
            let today = cal.component(.day, from: now)
            let shownDay = selectedDay ?? today
            let shownDate: Date = {
                var c = cal.dateComponents([.year, .month], from: now)
                c.day = shownDay
                return cal.date(from: c) ?? now
            }()
            let snapshot: CalendarSnapshot? = { if case .events(let s) = state { return s } else { return nil } }()
            let sameMonth = snapshot.map { cal.isDate($0.month, equalTo: now, toGranularity: .month) } ?? false
            let byDay = sameMonth ? (snapshot?.eventsByDay ?? [:]) : [:]
            let dayEvents = byDay[shownDay] ?? []
            let isToday = shownDay == today
            let events = isToday ? dayEvents.filter { $0.isAllDay || $0.end > now } : dayEvents
            let hadEventsToday = isToday && !dayEvents.isEmpty
            let showWeatherLines = isToday && weather.map { !$0.isOld } == true && events.isEmpty && state != .denied
            HStack(alignment: .top, spacing: IslandTokens.Space.l) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(shownDate.formatted(.dateTime.weekday(.wide)).uppercased())
                            .font(IslandTokens.Font.caption.weight(.semibold))
                            .tracking(0.6)
                            .foregroundStyle(isToday ? Self.red : IslandTokens.Color.secondary)
                        // Today's weather, once: beside the day (the full lines replace an empty day).
                        if isToday, !showWeatherLines, let w = weather, !w.isOld {
                            WeatherMini(weather: w)
                        }
                    }
                    Text(shownDate.formatted(.dateTime.day()))
                        .font(IslandTokens.Font.dayNumber)
                        .tracking(-1)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: selectedDay.map { $0 < today } ?? false))
                        .padding(.top, -4)
                    Spacer(minLength: IslandTokens.Space.xs)
                    Group {
                        if showWeatherLines, let w = weather {
                            WeatherDayLines(weather: w, dayIsClear: { if case .events = state { return true } else { return false } }())
                        } else {
                            dayBody(events: events, hadEventsToday: hadEventsToday, isToday: isToday, shownDate: shownDate,
                                    now: now, byDay: byDay, today: today)
                        }
                    }
                    .id(shownDay)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: AnyTransition(.blurReplace).combined(with: .offset(y: 5)),
                        removal: .opacity))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
                .accessibilityElement(children: .contain)
                MonthGrid(today: now, eventsByDay: byDay, hovered: $hoveredDay,
                          selected: Binding(get: { selectedDay }, set: { d in
                              withAnimation(reduceMotion ? .easeOut(duration: 0.15) : Self.dayChange) {
                                  selectedDay = (d == today) ? nil : d
                              }
                          }))
            }
            .padding(.top, IslandTokens.Space.xs)
        }
    }

    @ViewBuilder
    private func dayBody(events: [CalendarEvent], hadEventsToday: Bool, isToday: Bool, shownDate: Date,
                         now: Date, byDay: [Int: [CalendarEvent]], today: Int) -> some View {
        switch state {
        case .off:
            EmptyView()
        case .denied:
            VStack(alignment: .leading, spacing: 0) {
                Text("No calendar access")
                    .font(IslandTokens.Font.body.weight(.semibold))
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { onOpenURL(url) }
                }
                .buttonStyle(.plain)
                .font(IslandTokens.Font.caption.weight(.semibold))
                .foregroundStyle(IslandTokens.Color.accent)
                .frame(minHeight: IslandTokens.hitTarget, alignment: .leading)
            }
        case .events:
            if events.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    Text(hadEventsToday ? "No more events" : "No events")
                        .font(IslandTokens.Font.body.weight(.semibold))
                    // A clear day still says something useful: what's next this month.
                    if let next = CalendarRules.nextBusyDay(after: isToday ? today : Calendar.current.component(.day, from: shownDate), in: byDay),
                       let e = next.events.first {
                        UpNextLine(day: next.day, event: e, month: now)
                    } else {
                        Text(hadEventsToday ? "Rest of the day is clear" : (isToday ? "Your day is clear" : "This day is clear"))
                            .font(IslandTokens.Font.caption)
                            .foregroundStyle(IslandTokens.Color.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                // Room for two rows; with more, one row and "+n more" (no overflow).
                let shown = events.count > 2 ? 1 : events.count
                EventRows(events: Array(events.prefix(shown)), more: events.count - shown, day: shownDate, now: now,
                          onOpenURL: onOpenURL)
            }
        }
    }
}

/// "Next · Tue 2 · Standup 10:00" under an empty day.
struct UpNextLine: View {
    let day: Int
    let event: CalendarEvent
    let month: Date

    var body: some View {
        let cal = Calendar.current
        var c = cal.dateComponents([.year, .month], from: month)
        c.day = day
        let date = cal.date(from: c) ?? month
        let when = cal.isDateInTomorrow(date) ? "Tomorrow" : date.formatted(.dateTime.weekday(.abbreviated).day())
        let time = event.isAllDay ? "" : " " + event.start.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: 4) {
            Circle().fill(event.color.map(Color.init) ?? CalendarHome.red).frame(width: 5, height: 5)
            Text("\(when) · \(event.title)\(time)")
                .lineLimit(1)
        }
        .font(IslandTokens.Font.caption)
        .foregroundStyle(IslandTokens.Color.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next: \(event.title), \(when)\(time)")
    }
}

/// Glyph and temperature beside the weekday.
struct WeatherMini: View {
    let weather: WeatherSnapshot

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: weather.symbol)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 10, weight: .semibold))
            Text(weather.temperatureText)
                .font(IslandTokens.Font.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(IslandTokens.Color.secondary)
        }
        .help("\(weather.condition) · \(weather.rangeText) · \(weather.place)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weather.condition), \(weather.temperatureText)")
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
/// with events (first event's calendar colour). Hover draws a faint ring; click opens the day and a
/// ring springs over to it. Each day is a button for keyboard and VoiceOver users.
struct MonthGrid: View {
    let today: Date
    var eventsByDay: [Int: [CalendarEvent]] = [:]
    @Binding var hovered: Int?
    @Binding var selected: Int?
    private let cal = Calendar.current
    @Namespace private var ring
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
            .pointerStyle(.link)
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
        let isSelected = day != nil && selected == day
        let isHovered = day != nil && hovered == day && !isSelected
        return Text(day.map(String.init) ?? "")
            .foregroundStyle(isToday ? Color.white : (Self.isWeekend(column: column, cal) ? IslandTokens.Color.secondary : IslandTokens.Color.primary))
            .frame(width: Self.cell.width, height: Self.cell.height)
            .background {
                // Today: a filled red disc (Calendar.app). Hovered/selected: an outline that
                // doesn't compete with today and keeps the event dot visible.
                if isToday {
                    Circle().fill(CalendarHome.red).frame(width: 16, height: 16)
                }
                if isSelected && !isToday {
                    Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.25).frame(width: 18, height: 18)
                        .matchedGeometryEffect(id: "ring", in: ring)
                } else if isHovered && !isToday {
                    Circle().fill(Color.white.opacity(0.12)).frame(width: 17, height: 17)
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
