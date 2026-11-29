import Foundation
import Testing
@testable import IslandCore

@Suite("Keep Awake")
struct KeepAwakeRulesTests {
    @Test func labels() {
        #expect(KeepAwakeRules.label(remaining: 5 * 3600) == "5:00")
        #expect(KeepAwakeRules.label(remaining: 119 * 60) == "1:59")
        #expect(KeepAwakeRules.label(remaining: 3600 + 1) == "1:01")
        #expect(KeepAwakeRules.label(remaining: 3600) == "60m")
        #expect(KeepAwakeRules.label(remaining: 45 * 60) == "45m")
        #expect(KeepAwakeRules.label(remaining: 61) == "2m")
        #expect(KeepAwakeRules.label(remaining: 10) == "1m")
    }

    @Test func nextChangeLandsWhereTheLabelChanges() {
        for r: TimeInterval in [18000, 7199, 3630, 3600, 2710, 90, 59] {
            let d = KeepAwakeRules.nextChange(remaining: r)
            #expect(d > 0 && d <= 60)
            #expect(KeepAwakeRules.label(remaining: r - d + 0.001) == KeepAwakeRules.label(remaining: r))
            if r - d > 0 { #expect(KeepAwakeRules.label(remaining: r - d) != KeepAwakeRules.label(remaining: r)) }
        }
    }

    @Test func nextHour() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let t = Date(timeIntervalSince1970: 1_800_000_000) // 08:00:00 UTC? compute against the calendar
        let minute = cal.component(.minute, from: t), second = cal.component(.second, from: t)
        let expected = TimeInterval(3600 - minute * 60 - second)
        #expect(KeepAwakeRules.untilNextHour(from: t, calendar: cal) == (expected == 0 ? 3600 : expected))
    }
}
