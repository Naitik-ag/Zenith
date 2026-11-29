import Foundation
import Testing
@testable import IslandCore

@Suite("Focus database")
struct FocusRulesTests {
    // Trimmed from a real macOS 27 database.
    let assertionsOn = #"""
    {"data":[{"storeInvalidationRecords":[{"invalidationAssertion":{"assertionStartDateTimestamp":817633992.9,"assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.donotdisturb.mode.default"}}}],
      "storeAssertionRecords":[{"assertionUUID":"1","assertionStartDateTimestamp":817634002.7,"assertionDetails":{"assertionDetailsModeIdentifier":"com.apple.focus.work","assertionDetailsReason":"user-action"}}]}],
     "header":{"version":8}}
    """#
    let assertionsOff = #"{"data":[{"storeInvalidationRecords":[],"storeAssertionRecords":[]}],"header":{"version":8}}"#
    let configurations = #"""
    {"data":[{"modeConfigurations":{
      "com.apple.focus.work":{"mode":{"name":"Work","tintColorName":"systemPinkColor","symbolImageName":"headphones","modeIdentifier":"com.apple.focus.work"}},
      "com.apple.focus.reading":{"mode":{"name":"Reading","tintColorName":"systemOrangeColor","symbolImageName":"book.closed.fill","modeIdentifier":"com.apple.focus.reading"}}}}]}
    """#

    @Test func activeMode() {
        #expect(FocusRules.activeModeID(assertions: Data(assertionsOn.utf8)) == "com.apple.focus.work")
        #expect(FocusRules.activeModeID(assertions: Data(assertionsOff.utf8)) == nil)
        #expect(FocusRules.activeModeID(assertions: Data("garbage".utf8)) == nil)
    }

    @Test func startTime() {
        let a = FocusRules.active(assertions: Data(assertionsOn.utf8))
        #expect(a?.since == Date(timeIntervalSinceReferenceDate: 817634002.7))
    }

    @Test func newestAssertionWins() {
        let two = #"{"data":[{"storeAssertionRecords":[{"assertionStartDateTimestamp":10,"assertionDetails":{"assertionDetailsModeIdentifier":"a"}},{"assertionStartDateTimestamp":20,"assertionDetails":{"assertionDetailsModeIdentifier":"b"}}]}]}"#
        #expect(FocusRules.activeModeID(assertions: Data(two.utf8)) == "b")
    }

    @Test func modesAndFallbacks() {
        let modes = FocusRules.modes(configurations: Data(configurations.utf8))
        #expect(modes["com.apple.focus.work"] == FocusMode(id: "com.apple.focus.work", name: "Work", symbol: "headphones", tint: FocusRules.tint(named: "systemPinkColor")))
        #expect(modes.count == 2)
        #expect(FocusRules.mode("com.apple.donotdisturb.mode.default", in: modes).name == "Do Not Disturb")
        #expect(FocusRules.mode("com.example.custom", in: modes).symbol == "moon.fill")
    }
}
