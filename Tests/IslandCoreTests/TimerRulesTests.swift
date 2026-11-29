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
        for _ in 0..<9 { seen.append(p); p = p.next }
        #expect(seen == [.focus(round: 1), .shortBreak(afterRound: 1), .focus(round: 2), .shortBreak(afterRound: 2),
                         .focus(round: 3), .shortBreak(afterRound: 3), .focus(round: 4), .longBreak, .focus(round: 1)])
        #expect(PomodoroPhase.longBreak.minutes == 15)
        #expect(PomodoroPhase.focus(round: 2).isBreak == false)
    }

    @Test func downloads() {
        #expect(DownloadRules.trailing(fraction: 0.425, completed: 0) == "42%")
        #expect(DownloadRules.trailing(fraction: 1, completed: 0) == "99%")
        #expect(DownloadRules.displayName(URL(fileURLWithPath: "/d/movie.mkv.crdownload")) == "movie.mkv")
        #expect(DownloadRules.displayName(URL(fileURLWithPath: "/d/app.dmg.download")) == "app.dmg")
        #expect(DownloadRules.displayName(URL(fileURLWithPath: "/d/notes.txt")) == "notes.txt")
    }
}
