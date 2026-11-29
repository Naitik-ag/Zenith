import Testing
@testable import IslandCore

@Suite("Custom accent colour")
struct AccentTests {
    @Test func hexRoundTrip() {
        let t = ActivityTint(hex: "#FF8000")!
        #expect(t.hex == "#FF8000")
        #expect(ActivityTint(hex: "3366cc")?.hex == "#3366CC")
        #expect(ActivityTint(hex: "nope") == nil)
        #expect(ActivityTint(hex: "#12345") == nil)
    }

    @Test func darkColoursAreLiftedToReadOnBlack() {
        let navy = ActivityTint(hex: "#0A1A5C")!
        #expect(navy.contrastOnBlack < 4.5)
        let lifted = navy.readableOnBlack
        #expect(lifted.contrastOnBlack >= 4.5)
        // Still the same hue family: blue stays the strongest channel.
        #expect(lifted.blue > lifted.red && lifted.blue > lifted.green)
    }

    @Test func lightColoursAreUntouched() {
        let mint = ActivityTint(hex: "#66E3C4")!
        #expect(mint.readableOnBlack == mint)
    }
}
