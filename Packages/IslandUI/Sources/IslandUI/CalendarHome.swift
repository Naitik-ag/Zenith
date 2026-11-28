import IslandCore
import SwiftUI

/// What the panel shows when nothing is live (docs/design/alcove-reference.md, "Idle panel"):
/// today's weekday and date on the left, the month on the right. No permission needed; events
/// arrive with the Today milestone (EventKit). Redraws once a minute, only while the panel is open.
struct CalendarHome: View {
    static let red = Color(ActivityTint.red)

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date
            HStack(alignment: .top, spacing: IslandTokens.Space.l) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(now.formatted(.dateTime.weekday(.wide)).uppercased())
                        .font(IslandTokens.Font.caption.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(Self.red)
                    Text(now.formatted(.dateTime.day()))
                        .font(.system(size: 46, weight: .light))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.top, -4)
                    Spacer(minLength: IslandTokens.Space.s)
                    Text("Nothing playing")
                        .font(IslandTokens.Font.body.weight(.semibold))
                    Text("Today at a glance")
                        .font(IslandTokens.Font.caption)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                MonthGrid(today: now)
            }
            .padding(.top, IslandTokens.Space.xs)
        }
    }
}

/// A compact month: weekday initials, days, weekends dimmed, today in red, hover circles a day.
struct MonthGrid: View {
    let today: Date
    @State private var hovered: Int?
    private let cal = Calendar.current
    /// Six rows every month, so the grid (and the panel) never changes height.
    static let cell = CGSize(width: 22, height: 15)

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
                .padding(.bottom, 2)
            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { i, s in
                    Text(s)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Self.isWeekend(column: i, cal) ? IslandTokens.Color.tertiaryText : IslandTokens.Color.secondary)
                        .frame(width: Self.cell.width, height: Self.cell.height)
                }
            }
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { col, day in
                        dayCell(day, column: col, isToday: day == todayDay)
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(today.formatted(.dateTime.month(.wide).year()))
        .accessibilityValue("Today is \(today.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
    }

    @ViewBuilder
    private func dayCell(_ day: Int?, column: Int, isToday: Bool) -> some View {
        if let day {
            Text("\(day)")
                .foregroundStyle(isToday ? Color.white : (hovered == day ? Color.black : (Self.isWeekend(column: column, cal) ? IslandTokens.Color.secondary : IslandTokens.Color.primary)))
                .frame(width: Self.cell.width, height: Self.cell.height)
                .background {
                    // Today: a filled red disc (Calendar.app); hover: a white one.
                    if isToday {
                        Circle().fill(CalendarHome.red).frame(width: 16, height: 16)
                    } else if hovered == day {
                        Circle().fill(Color.white.opacity(0.9)).frame(width: 16, height: 16)
                    }
                }
                .onHover { hovered = $0 ? day : (hovered == day ? nil : hovered) }
        } else {
            Color.clear.frame(width: Self.cell.width, height: Self.cell.height)
        }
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

    /// Rows of day numbers (nil = padding) for the month containing `date`.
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
