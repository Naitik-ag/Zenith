import Foundation
import Testing
@testable import IslandCore

@Suite("Activity arbiter")
struct ArbiterTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func a(_ id: String, _ p: ActivityPriority, _ secondsAfter: Double = 0) -> Activity {
        Activity(id: id, priority: p, title: id, symbol: "circle", updatedAt: t0.addingTimeInterval(secondsAfter))
    }

    @Test func emptyIsEmpty() {
        #expect(ActivityArbiter.arbitrate([]) == .empty)
    }

    @Test func priorityThenRecency() {
        let r = ActivityArbiter.arbitrate([a("music", .media, 10), a("timer", .timerEnding, 0), a("note", .ambient, 20), a("podcast", .media, 30)])
        #expect(r.primary?.id == "timer")
        #expect(r.bubbles.map(\.id) == ["podcast", "music"])
        #expect(r.waiting.map(\.id) == ["note"])
    }

    @Test func idleFillsOnlyAnEmptyIsland() {
        let alone = ActivityArbiter.arbitrate([a("idle", .idle)])
        #expect(alone.primary?.id == "idle")
        #expect(alone.livePrimary == nil)
        let r = ActivityArbiter.arbitrate([a("idle", .idle, 50), a("note", .ambient, 0)])
        #expect(r.primary?.id == "note")
        #expect(r.bubbles.isEmpty && r.waiting.isEmpty)
        // Pinning or focusing can't promote the filler over a live activity.
        let f = ActivityArbiter.arbitrate([a("idle", .idle), a("note", .ambient)], pinned: ["idle"], focused: "idle")
        #expect(f.primary?.id == "note")
        #expect(ActivityArbiter.cycle([a("idle", .idle), a("note", .ambient)], current: "note", forward: true) == nil)
    }

    @Test func idleNextChange() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let t = Date(timeIntervalSince1970: 1_000_000 * 60 + 15) // 15 s past a minute
        #expect(IdleActivity.nextChange(for: .clock, from: t, calendar: cal) == 45)
        #expect(IdleActivity.nextChange(for: .battery, from: t, calendar: cal) == nil)
        let d = IdleActivity.nextChange(for: .date, from: t, calendar: cal)!
        #expect(d > 0 && d <= 86_400)
    }

    @Test func atMostTwoBubbles() {
        let r = ActivityArbiter.arbitrate((0..<6).map { a("x\($0)", .ambient, Double($0)) })
        #expect(r.bubbles.count == 2)
        #expect(r.waiting.count == 3)
    }

    @Test func pinsBeatPriorityButNotCritical() {
        let list = [a("call", .call), a("music", .media), a("alert", .critical)]
        let r = ActivityArbiter.arbitrate(list, pinned: ["music"])
        #expect(r.primary?.id == "alert")
        #expect(r.bubbles.first?.id == "music")
    }

    @Test func focusBeatsPinsButNotCritical() {
        let list = [a("call", .call), a("music", .media), a("timer", .timerEnding)]
        #expect(ActivityArbiter.arbitrate(list, pinned: ["call"], focused: "timer").primary?.id == "timer")
        let withAlert = list + [a("alert", .critical)]
        #expect(ActivityArbiter.arbitrate(withAlert, focused: "timer").primary?.id == "alert")
    }

    @Test func dismissedHiddenUntilItUpdates() {
        let music = a("music", .media, 5)
        let dismissedAt = t0.addingTimeInterval(10)
        #expect(ActivityArbiter.arbitrate([music], dismissed: ["music": dismissedAt]).primary == nil)
        var updated = music
        updated.updatedAt = t0.addingTimeInterval(11)
        #expect(ActivityArbiter.arbitrate([updated], dismissed: ["music": dismissedAt]).primary?.id == "music")
        // Critical alerts can't be dismissed by swiping.
        #expect(ActivityArbiter.arbitrate([a("alert", .critical)], dismissed: ["alert": dismissedAt]).primary?.id == "alert")
    }

    @Test func cycleWalksTheWholeListAndStopsAtEnds() {
        let list = [a("a", .call), a("b", .media, 2), a("c", .media, 1)]
        #expect(ActivityArbiter.cycle(list, current: "a", forward: true) == "b")
        #expect(ActivityArbiter.cycle(list, current: "b", forward: true) == "c")
        #expect(ActivityArbiter.cycle(list, current: "c", forward: true) == nil) // rubber-band
        #expect(ActivityArbiter.cycle(list, current: "a", forward: false) == nil)
        #expect(ActivityArbiter.cycle(list, current: "c", forward: false) == "b")
    }

    @Test func cannotCycleAwayFromCritical() {
        let list = [a("alert", .critical), a("music", .media)]
        #expect(ActivityArbiter.cycle(list, current: "alert", forward: true) == nil)
    }

    @Test func orderIsDeterministicOnTies() {
        let r1 = ActivityArbiter.arbitrate([a("b", .media), a("a", .media)])
        let r2 = ActivityArbiter.arbitrate([a("a", .media), a("b", .media)])
        #expect(r1 == r2)
        #expect(r1.primary?.id == "a")
    }
}

@Suite("Spring solver and rubber band")
struct SpringSolverTests {
    @Test func startsAtFromAndSettles() {
        for token in [MotionTokens.islandExpand, MotionTokens.islandCollapse, MotionTokens.islandPeek] {
            let s = SpringSolver(token: token)
            #expect(s.progress(at: 0) == 0)
            #expect(abs(s.progress(at: token.settlingDuration()) - 1) < 0.0011)
            #expect(abs(s.progressVelocity(at: 0)) < 1e-9)
        }
    }

    @Test func velocityMatchesNumericalDerivative() {
        let s = SpringSolver(token: MotionTokens.islandExpand, initialVelocity: 3)
        for t in stride(from: 0.01, to: 0.6, by: 0.05) {
            let h = 1e-5
            let numeric = (s.progress(at: t + h) - s.progress(at: t - h)) / (2 * h)
            #expect(abs(numeric - s.progressVelocity(at: t)) < 1e-4)
        }
        #expect(abs(s.progressVelocity(at: 0) - 3) < 1e-9)
    }

    @Test func criticallyDampedNeverOvershoots() {
        let s = SpringSolver(token: SpringToken(response: 0.34, dampingRatio: 1.0), initialVelocity: 0)
        for t in stride(from: 0.0, to: 1.0, by: 0.01) { #expect(s.progress(at: t) <= 1.0000001) }
    }

    @Test func underDampedOvershootsByTheTokenAmount() {
        let token = MotionTokens.islandExpand
        let s = SpringSolver(token: token)
        let peak = stride(from: 0.0, to: 1.0, by: 0.001).map { s.progress(at: $0) }.max() ?? 0
        #expect(abs((peak - 1) - token.overshoot) < 0.0005)
    }

    @Test func rubberBandResists() {
        #expect(rubberBand(0, dimension: 100) == 0)
        #expect(rubberBand(10, dimension: 100) < 10)
        #expect(rubberBand(1000, dimension: 100) < 100)
        #expect(rubberBand(-50, dimension: 100) == -rubberBand(50, dimension: 100))
        #expect(rubberBand(200, dimension: 100) > rubberBand(100, dimension: 100))
    }
}

@Suite("Notchless pill placement")
struct PillPlacementTests {
    let pill = NotchGeometry.compute(for: Fixtures.external)

    @Test func clearMenuBarKeepsFullWidth() {
        #expect(pill.placed(avoiding: [])?.rect == pill.rect)
    }

    @Test func shrinksSymmetricallyAroundCentre() {
        let cx = pill.rect.midX
        let menus = CGRect(x: Fixtures.external.frame.minX, y: pill.rect.minY, width: cx - 80 - Fixtures.external.frame.minX, height: 24)
        let placed = pill.placed(avoiding: [menus])
        guard let placed else { Issue.record("pill hidden"); return }
        #expect(placed.rect.midX == cx)
        #expect(placed.rect.minX >= menus.maxX + NotchGeometry.pillClearance - 0.001)
        #expect(placed.rect.width == 2 * (80 - NotchGeometry.pillClearance))
    }

    @Test func hidesWhenTooCrowded() {
        let cx = pill.rect.midX
        let status = CGRect(x: cx + 30, y: pill.rect.minY, width: 400, height: 24)
        #expect(pill.placed(avoiding: [status]) == nil)
        let straddling = CGRect(x: cx - 5, y: pill.rect.minY, width: 10, height: 24)
        #expect(pill.placed(avoiding: [straddling]) == nil)
    }

    @Test func ignoresThingsOutsideTheMenuBarStrip() {
        let window = CGRect(x: pill.rect.midX - 300, y: pill.rect.minY - 500, width: 600, height: 400)
        #expect(pill.placed(avoiding: [window])?.rect == pill.rect)
    }

    @Test func autoHidingMenuBarHidesThePillAtRest() {
        var m = Fixtures.external
        m.menuBarAutoHides = true
        let layout = IslandLayout(notch: NotchGeometry.compute(for: m))
        #expect(layout.spec(for: .compact) == layout.spec(for: .dormant))
        #expect(layout.spec(for: .expanded).height > 100)
        var notched = Fixtures.mbp14
        notched.menuBarAutoHides = true // the hardware notch is always there
        let n = IslandLayout(notch: NotchGeometry.compute(for: notched))
        #expect(n.spec(for: .compact) != n.spec(for: .dormant))
    }

    @Test func realNotchNeverMoves() {
        let notch = NotchGeometry.compute(for: Fixtures.mbp14)
        #expect(notch.placed(avoiding: [notch.rect]) == notch)
    }
}
