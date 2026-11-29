import IslandCore
@testable import IslandUI
import XCTest

final class PanelPagesTests: XCTestCase {
    func a(_ id: String, _ p: ActivityPriority) -> Activity { Activity(id: id, priority: p, title: id, symbol: "circle") }

    func testOrderActivitiesThenCalendar() {
        let r = ActivityArbiter.arbitrate([a("music", .media), a("timer", .timerEnding), a("idle", .idle)])
        XCTAssertEqual(PanelPages.list(r), [.activity("timer"), .activity("music"), .calendar])
        XCTAssertEqual(PanelPages.first(r), .activity("timer"))
    }

    func testIdleOnlyOpensOnCalendar() {
        let r = ActivityArbiter.arbitrate([a("idle", .idle)])
        XCTAssertEqual(PanelPages.list(r), [.calendar])
        XCTAssertEqual(PanelPages.first(r), .calendar)
    }

    func testNeighboursDontWrap() {
        let pages: [PanelPage] = [.activity("m"), .calendar]
        XCTAssertEqual(PanelPages.neighbour(of: .activity("m"), forward: true, in: pages), .calendar)
        XCTAssertNil(PanelPages.neighbour(of: .activity("m"), forward: false, in: pages))
        XCTAssertNil(PanelPages.neighbour(of: .calendar, forward: true, in: pages))
        XCTAssertEqual(PanelPages.neighbour(of: .activity("gone"), forward: true, in: pages), .activity("m"))
    }
}
