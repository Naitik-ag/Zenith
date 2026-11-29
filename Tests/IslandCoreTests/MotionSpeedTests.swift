import Testing
@testable import IslandCore

@Suite("Animation speed")
struct MotionSpeedTests {
    @Test func smoothIsTheTunedDefault() {
        #expect(MotionSpeed.smooth.adjust(MotionTokens.islandExpand) == MotionTokens.islandExpand)
    }

    @Test func fastIsShorterAndNoBouncier() {
        for t in [MotionTokens.islandExpand, MotionTokens.islandCollapse, MotionTokens.islandPeek, MotionTokens.islandFling] {
            let f = MotionSpeed.fast.adjust(t)
            #expect(f.settlingDuration() < t.settlingDuration())
            #expect(f.overshoot <= t.overshoot)
        }
    }

    @Test func instantSettlesInAboutATenthAndNeverOvershoots() {
        let i = MotionSpeed.instant.adjust(MotionTokens.islandFling)
        #expect(i.overshoot == 0)
        #expect(i.settlingDuration() < 0.2)
    }
}
