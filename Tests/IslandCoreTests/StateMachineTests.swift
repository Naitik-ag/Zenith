import Testing
@testable import IslandCore

@Suite("Island state machine")
struct StateMachineTests {
    @Test func hoverIntentExpandsFromDormant() {
        var m = IslandStateMachine()
        let t = m.handle(.hoverIntent)
        #expect(t == IslandTransition(from: .dormant, to: .expanded, origin: .pointer))
        #expect(t?.spring == MotionTokens.islandExpand)
    }

    @Test func clickModeIgnoresHoverButNotPress() {
        var m = IslandStateMachine(expandTrigger: .click)
        #expect(m.handle(.hoverIntent) == nil)
        #expect(m.handle(.press)?.to == .expanded)
        #expect(m.handle(.press) == nil) // pressing inside the open panel does nothing
    }

    @Test func collapseReturnsToRestState() {
        var m = IslandStateMachine()
        m.handle(.primaryActivityChanged(present: true))
        #expect(m.state == .compact)
        m.handle(.press)
        let t = m.handle(.pointerLeft)
        #expect(t?.to == .compact)
        #expect(t?.spring == MotionTokens.islandCollapse)
        m.handle(.primaryActivityChanged(present: false))
        #expect(m.state == .dormant)
    }

    @Test func keyboardTogglesWithKeyboardToken() {
        var m = IslandStateMachine()
        let open = m.handle(.keyboardToggle)
        #expect(open?.to == .expanded)
        #expect(open?.spring == MotionTokens.islandKeyboard)
        #expect(m.handle(.keyboardToggle)?.to == .dormant)
        #expect(m.handle(.escape) == nil)
        m.handle(.keyboardToggle)
        #expect(m.handle(.escape)?.spring == MotionTokens.islandKeyboard)
    }

    @Test func gesturesCarryVelocity() {
        var m = IslandStateMachine()
        let pull = m.handle(.pullDown(velocity: 2.5))
        #expect(pull?.to == .expanded)
        #expect(pull?.initialVelocity == 2.5)
        #expect(pull?.spring == MotionTokens.islandFling)
        #expect(m.handle(.swipeUp(velocity: 1))?.to == .dormant)
        // Swipe up on a resting island is the arbiter's business (dismiss), not a state change.
        #expect(m.handle(.swipeUp(velocity: 1)) == nil)
    }

    @Test func peekOnlyFromRestAndReturnsThere() {
        var m = IslandStateMachine()
        m.handle(.primaryActivityChanged(present: true))
        #expect(m.handle(.peekStarted)?.to == .peek)
        #expect(m.handle(.peekStarted) == nil)
        // An activity ending mid-peek updates the rest state without interrupting the peek.
        m.handle(.primaryActivityChanged(present: false))
        #expect(m.state == .peek)
        #expect(m.handle(.peekEnded)?.to == .dormant)
        m.handle(.press)
        #expect(m.handle(.peekStarted) == nil) // never interrupts the open panel
    }

    @Test func peekCanBeOpened() {
        var m = IslandStateMachine()
        m.handle(.peekStarted)
        #expect(m.handle(.press)?.to == .expanded)
        #expect(m.handle(.peekEnded) == nil)
    }

    @Test func pauseHidesActivitiesAndBlocksHover() {
        var m = IslandStateMachine()
        m.handle(.primaryActivityChanged(present: true))
        #expect(m.handle(.setPaused(true))?.to == .dormant)
        #expect(m.handle(.hoverIntent) == nil)
        #expect(m.handle(.peekStarted) == nil)
        #expect(m.handle(.press)?.to == .expanded) // a deliberate click still works
        m.handle(.escape)
        #expect(m.handle(.setPaused(false))?.to == .compact)
    }

    @Test func clickOutsideCollapses() {
        var m = IslandStateMachine()
        #expect(m.handle(.clickOutside) == nil)
        m.handle(.press)
        #expect(m.handle(.clickOutside)?.to == .dormant)
    }
}
