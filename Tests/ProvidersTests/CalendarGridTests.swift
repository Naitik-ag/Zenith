import Foundation
@testable import IslandUI
import XCTest

final class CalendarGridTests: XCTestCase {
    private func cal(firstWeekday: Int) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = firstWeekday
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ c: Calendar) -> Date {
        c.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testNovember2026SundayFirst() {
        let c = cal(firstWeekday: 1)
        let weeks = MonthGrid.weeks(for: date(2026, 11, 29, c), calendar: c)
        XCTAssertEqual(weeks.first?.first ?? nil, 1)            // 1 Nov 2026 is a Sunday
        XCTAssertEqual(weeks.count, 6)                           // always six rows: the panel never changes height
        XCTAssertEqual(weeks[4].prefix(2).compactMap { $0 }, [29, 30])
        XCTAssertTrue(weeks[5].allSatisfy { $0 == nil })
    }

    func testMondayFirstPadsTheFirstWeek() {
        let c = cal(firstWeekday: 2)
        let weeks = MonthGrid.weeks(for: date(2026, 11, 1, c), calendar: c)
        XCTAssertEqual(weeks[0].compactMap { $0 }, [1])         // Sunday is the 7th column
        XCTAssertEqual(weeks[0].firstIndex(of: 1), 6)
        XCTAssertTrue(weeks.allSatisfy { $0.count == 7 })
    }

    func testWeekendColumnsFollowFirstWeekday() {
        XCTAssertTrue(MonthGrid.isWeekend(column: 0, cal(firstWeekday: 1)))   // Sunday
        XCTAssertTrue(MonthGrid.isWeekend(column: 5, cal(firstWeekday: 2)))   // Saturday
        XCTAssertFalse(MonthGrid.isWeekend(column: 0, cal(firstWeekday: 2)))  // Monday
        XCTAssertEqual(MonthGrid.weekdaySymbols(cal(firstWeekday: 2)).count, 7)
    }
}
