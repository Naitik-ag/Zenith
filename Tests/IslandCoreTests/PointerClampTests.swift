import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Pointer at the screen edge")
struct PointerClampTests {
    let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let notch = CGRect(x: 771, y: 1085, width: 185, height: 32)

    @Test func topEdgePointIsInsideTheNotch() {
        let raw = CGPoint(x: 864, y: 1117) // pointer pushed against the top
        #expect(!notch.contains(raw))      // the M1 bug
        #expect(notch.contains(PointerClamp.clamped(raw, screens: [screen])))
    }

    @Test func pointsBelowTheEdgeAreUntouched() {
        let p = CGPoint(x: 864, y: 1100)
        #expect(PointerClamp.clamped(p, screens: [screen]) == p)
    }

    @Test func secondScreenAbove() {
        let upper = CGRect(x: 0, y: 1117, width: 1920, height: 1080)
        // y == 1117 is the bottom of the upper screen, not the top of the lower one.
        let p = CGPoint(x: 100, y: 2197)
        #expect(PointerClamp.clamped(p, screens: [screen, upper]).y == 2196.5)
        let boundary = CGPoint(x: 100, y: 1117)
        #expect(PointerClamp.clamped(boundary, screens: [screen, upper]) == boundary)
    }
}
