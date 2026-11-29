import Foundation
import Testing
@testable import IslandCore

@Suite("Timers, Pomodoro, downloads")
struct TimerRulesTests {
    @Test func labels() {
        #expect(TimerRules.label(remaining: 300) == "5:00")
        #expect(TimerRules.label(remaining: 299.2) == "5:00")
        #expect(TimerRules.label(remaining: 59) == "0:59")
        #expect(TimerRules.label(remaining: 3723) == "1:02:03")
        #expect(TimerRules.label(remaining: -4) == "0:00")
    }

    @Test func pomodoroCycle() {
        var p = PomodoroPhase.focus(round: 1)
        var seen: [PomodoroPhase] = []
        for _ in 0..<9 { seen.append(p); p = p.next(in: .classic) }
        #expect(seen == [.focus(round: 1), .shortBreak(afterRound: 1), .focus(round: 2), .shortBreak(afterRound: 2),
                         .focus(round: 3), .shortBreak(afterRound: 3), .focus(round: 4), .longBreak, .focus(round: 1)])
        #expect(PomodoroPhase.longBreak.minutes(in: .classic) == 15)
        #expect(PomodoroPhase.focus(round: 2).isBreak == false)
    }

    @Test func customPomodoro() {
        let plan = PomodoroPlan(focus: 50, shortBreak: 10, longBreak: 30, rounds: 2)
        var p = PomodoroPhase.focus(round: 1)
        var seen: [PomodoroPhase] = []
        for _ in 0..<5 { seen.append(p); p = p.next(in: plan) }
        #expect(seen == [.focus(round: 1), .shortBreak(afterRound: 1), .focus(round: 2), .longBreak, .focus(round: 1)])
        #expect(PomodoroPhase.focus(round: 1).minutes(in: plan) == 50)
        #expect(PomodoroPhase.shortBreak(afterRound: 1).minutes(in: plan) == 10)
        #expect(PomodoroPhase.focus(round: 2).subtitle(in: plan) == "Round 2 of 2")
        // One round: focus, long break, focus.
        let single = PomodoroPlan(focus: 30, shortBreak: 5, longBreak: 10, rounds: 1)
        #expect(PomodoroPhase.focus(round: 1).next(in: single) == .longBreak)
        #expect(PomodoroPhase.focus(round: 1).subtitle(in: single) == "30 min focus")
        // Out-of-range values are clamped; presets are named.
        #expect(PomodoroPlan(focus: 0, shortBreak: 99, longBreak: 1, rounds: 0).clamped == PomodoroPlan(focus: 5, shortBreak: 30, longBreak: 5, rounds: 1))
        #expect(PomodoroPlan.classic.presetName == "Classic")
        #expect(plan.presetName == nil)
        #expect(PomodoroPlan.classic.summary == "25 / 5 min · 4 rounds")
        #expect(PomodoroPlan.classic.spokenSummary == "25-minute focus, 5-minute breaks, 4 rounds")
    }

    @Test func compactEarFitsCountdowns() {
        // The ear grows past its 40 pt minimum to clear the camera, and is capped.
        #expect(IslandLayout.compactEar(fittingText: 10) == IslandLayout.compactEarWidth)
        #expect(IslandLayout.compactEar(fittingText: 38) == 38 + 1 + IslandLayout.earInnerPad + IslandLayout.earOuterPad)
        #expect(IslandLayout.compactEar(fittingText: 20) == IslandLayout.compactEarWidth)
        // Inside a pill there's no camera, so no paddings.
        #expect(IslandLayout.compactEar(fittingText: 52, onNotch: false) == CGFloat(53))
        #expect(IslandLayout.compactEar(fittingText: 400) == IslandLayout.maxCompactEar)
        var layout = IslandLayout(notch: NotchGeometry(kind: .notch, rect: CGRect(x: 0, y: 0, width: 185, height: 32), screenFrame: .zero))
        layout.compactEar = 60
        #expect(layout.compactWidth == CGFloat(305))
    }

    @Test func downloads() {
        #expect(DownloadRules.trailing(fraction: 0.425, completed: 0) == "42%")
        #expect(DownloadRules.trailing(fraction: 1, completed: 0) == "99%")
        #expect(DownloadRules.displayName(URL(fileURLWithPath: "/d/movie.mkv.crdownload")) == "movie.mkv")
        #expect(DownloadRules.displayName(URL(fileURLWithPath: "/d/app.dmg.download")) == "app.dmg")
        #expect(DownloadRules.displayName(URL(fileURLWithPath: "/d/notes.txt")) == "notes.txt")
    }
}
