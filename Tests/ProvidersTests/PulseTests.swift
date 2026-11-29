import IslandCore
@testable import Providers
import XCTest

final class MediaKeyTests: XCTestCase {
    private func data1(code: Int, down: Bool, repeat r: Bool = false) -> Int {
        (code << 16) | ((down ? 0xA : 0xB) << 8) | (r ? 1 : 0)
    }

    func testDecodesVolumeUpDown() {
        let k = MediaKey(subtype: 8, data1: data1(code: 0, down: true))
        XCTAssertEqual(k?.code, .soundUp)
        XCTAssertEqual(k?.isDown, true)
        XCTAssertEqual(k?.isRepeat, false)
        let up = MediaKey(subtype: 8, data1: data1(code: 1, down: false))
        XCTAssertEqual(up?.code, .soundDown)
        XCTAssertEqual(up?.isDown, false)
    }

    func testRepeatFlag() {
        XCTAssertEqual(MediaKey(subtype: 8, data1: data1(code: 2, down: true, repeat: true))?.isRepeat, true)
    }

    func testIgnoresOtherSubtypesAndKeys() {
        XCTAssertNil(MediaKey(subtype: 7, data1: data1(code: 0, down: true)))
        XCTAssertNil(MediaKey(subtype: 8, data1: data1(code: 16, down: true))) // play/pause passes through
        XCTAssertNil(MediaKey(subtype: 8, data1: (0 << 16) | (0x3 << 8)))   // unknown key state
    }
}

final class LevelMathTests: XCTestCase {
    func testSixteenSteps() {
        XCTAssertEqual(LevelMath.step(0.5, up: true, fine: false), 0.5625, accuracy: 1e-9)
        XCTAssertEqual(LevelMath.step(0.5, up: false, fine: false), 0.4375, accuracy: 1e-9)
    }

    func testFineSteps() {
        XCTAssertEqual(LevelMath.step(0.5, up: true, fine: true), 0.515625, accuracy: 1e-4)
    }

    func testClampsAtEnds() {
        XCTAssertEqual(LevelMath.step(1, up: true, fine: false), 1)
        XCTAssertEqual(LevelMath.step(0, up: false, fine: false), 0)
        XCTAssertEqual(LevelMath.step(0.98, up: true, fine: false), 1)
    }

    func testOffGridValueSnapsThenSteps() {
        // A slider left the volume at 0.51: one press up lands on the next grid step.
        XCTAssertEqual(LevelMath.step(0.51, up: true, fine: false), 0.5625, accuracy: 1e-9)
        XCTAssertEqual(LevelMath.step(0.51, up: false, fine: false), 0.4375, accuracy: 1e-9)
    }

    func testLevelSymbols() {
        XCTAssertEqual(LevelState(kind: .volume, value: 0.5, muted: true).symbol, "speaker.slash.fill")
        XCTAssertEqual(LevelState(kind: .volume, value: 0).symbol, "speaker.slash.fill")
        XCTAssertEqual(LevelState(kind: .volume, value: 0.2).symbol, "speaker.wave.1.fill")
        XCTAssertEqual(LevelState(kind: .volume, value: 0.9).symbol, "speaker.wave.3.fill")
    }
}

final class PeekQueueTests: XCTestCase {
    private func entry(_ id: String, level: Bool = false) -> PeekQueue.Entry {
        .init(activity: Activity(id: id, priority: .hud, title: id, symbol: "x", updatedAt: Date(timeIntervalSince1970: 0)), duration: .seconds(1), isLevel: level)
    }

    func testAlertsQueue() {
        var q = PeekQueue()
        XCTAssertEqual(q.enqueue(entry("a")), .show(entry("a")))
        XCTAssertEqual(q.enqueue(entry("b")), .none)
        XCTAssertEqual(q.finish(), entry("b"))
        XCTAssertNil(q.finish())
    }

    func testSameIDUpdatesInPlace() {
        var q = PeekQueue()
        _ = q.enqueue(entry("hud", level: true))
        XCTAssertEqual(q.enqueue(entry("hud", level: true)), .update(entry("hud", level: true)))
        XCTAssertTrue(q.queue.isEmpty)
    }

    func testLevelPreemptsAlertAndAlertResumes() {
        var q = PeekQueue()
        _ = q.enqueue(entry("battery"))
        XCTAssertEqual(q.enqueue(entry("hud", level: true)), .show(entry("hud", level: true)))
        XCTAssertEqual(q.queue.first?.activity.id, "battery")
        XCTAssertEqual(q.finish()?.activity.id, "battery")
    }

    func testLevelOverLevelUpdates() {
        var q = PeekQueue()
        _ = q.enqueue(entry("volume", level: true))
        XCTAssertEqual(q.enqueue(entry("brightness", level: true)), .update(entry("brightness", level: true)))
        XCTAssertTrue(q.queue.isEmpty)
    }

    func testRequeuedAlertReplacesOlderCopy() {
        var q = PeekQueue()
        _ = q.enqueue(entry("a"))
        _ = q.enqueue(entry("b"))
        _ = q.enqueue(entry("b"))
        XCTAssertEqual(q.queue.count, 1)
    }

    func testClear() {
        var q = PeekQueue()
        _ = q.enqueue(entry("a"))
        _ = q.enqueue(entry("b"))
        q.clear()
        XCTAssertNil(q.current)
        XCTAssertTrue(q.queue.isEmpty)
    }
}

final class BatteryRuleTests: XCTestCase {
    private func s(_ p: Int, plugged: Bool = false, charging: Bool = false, charged: Bool = false, lpm: Bool = false) -> BatterySnapshot {
        BatterySnapshot(percent: p, isPluggedIn: plugged, isCharging: charging, isCharged: charged, lowPowerMode: lpm)
    }

    func testFirstReadingIsQuietUnlessCritical() {
        XCTAssertEqual(BatteryEvent.events(from: nil, to: s(50)), [])
        XCTAssertEqual(BatteryEvent.events(from: nil, to: s(4)), [.critical(s(4))])
        XCTAssertEqual(BatteryEvent.events(from: nil, to: s(4, plugged: true)), [])
    }

    func testPlugAndUnplug() {
        XCTAssertEqual(BatteryEvent.events(from: s(50), to: s(50, plugged: true, charging: true)), [.pluggedIn(s(50, plugged: true, charging: true))])
        XCTAssertEqual(BatteryEvent.events(from: s(50, plugged: true), to: s(50)), [.unplugged(s(50))])
    }

    func testLowBatteryThresholdIsConfigurable() {
        XCTAssertEqual(BatteryEvent.events(from: s(31), to: s(30), lowThreshold: 30), [.low(s(30))])
        XCTAssertEqual(BatteryEvent.events(from: s(21), to: s(20), lowThreshold: 30), [])
        XCTAssertEqual(BatteryEvent.events(from: s(11), to: s(10), lowThreshold: 30), [.low(s(10))]) // 10% always warns
        XCTAssertEqual(BatteryEvent.events(from: s(11), to: s(10), lowThreshold: 10), [.low(s(10))])
    }

    func testLowThresholdsFireOnceEach() {
        XCTAssertEqual(BatteryEvent.events(from: s(21), to: s(20)), [.low(s(20))])
        XCTAssertEqual(BatteryEvent.events(from: s(20), to: s(19)), [])
        XCTAssertEqual(BatteryEvent.events(from: s(11), to: s(10)), [.low(s(10))])
        XCTAssertEqual(BatteryEvent.events(from: s(6), to: s(5)), [.critical(s(5))])
    }

    func testPluggingInResolvesCritical() {
        XCTAssertEqual(BatteryEvent.events(from: s(4), to: s(4, plugged: true, charging: true)),
                       [.pluggedIn(s(4, plugged: true, charging: true)), .criticalResolved])
    }

    func testFullyCharged() {
        XCTAssertEqual(BatteryEvent.events(from: s(99, plugged: true, charging: true), to: s(100, plugged: true, charged: true)),
                       [.fullyCharged(s(100, plugged: true, charged: true))])
    }

    func testLowPowerMode() {
        XCTAssertEqual(BatteryEvent.events(from: s(50), to: s(50, lpm: true)), [.lowPowerMode(true)])
    }

    func testBudsText() {
        XCTAssertEqual(BatteryText.make(left: 80, right: 78, case: 40, single: nil).text, "78% · Case 40%")
        XCTAssertEqual(BatteryText.make(left: 80, right: 50, case: nil, single: nil).text, "L 80% · R 50%")
        XCTAssertEqual(BatteryText.make(left: 80, right: 50, case: nil, single: nil).lowest, 50)
        XCTAssertEqual(BatteryText.make(left: nil, right: nil, case: nil, single: 64).text, "64%")
        XCTAssertNil(BatteryText.make(left: nil, right: nil, case: nil, single: nil).text)
    }
}

final class NowPlayingTests: XCTestCase {
    func testParsesState() throws {
        let line = #"{"type":"state","playing":true,"title":"Song","artist":"Band","album":null,"duration":215,"elapsed":12.5,"elapsedAt":1000,"rate":1,"bundle":"com.apple.Music","artworkId":"a1"}"#
        guard case .state(let s) = NowPlayingMessage(line: Data(line.utf8)) else { return XCTFail() }
        XCTAssertTrue(s.isPlaying)
        XCTAssertEqual(s.title, "Song")
        XCTAssertNil(s.album)
        XCTAssertEqual(s.duration, 215)
        XCTAssertEqual(s.elapsedAt, Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(s.artworkID, "a1")
    }

    func testParsesArtworkNoneAndJunk() {
        let art = #"{"type":"artwork","id":"x","data":"AQID"}"#
        XCTAssertEqual(NowPlayingMessage(line: Data(art.utf8)), .artwork(id: "x", data: Data([1, 2, 3])))
        XCTAssertEqual(NowPlayingMessage(line: Data(#"{"type":"none"}"#.utf8)), NowPlayingMessage.none)
        XCTAssertNil(NowPlayingMessage(line: Data("not json".utf8)))
        XCTAssertNil(NowPlayingMessage(line: Data(#"{"type":"mystery"}"#.utf8)))
    }

    func testPositionExtrapolatesOnlyWhilePlaying() {
        let t0 = Date(timeIntervalSince1970: 0)
        let playing = MediaState(isPlaying: true, duration: 100, elapsed: 10, elapsedAt: t0)
        XCTAssertEqual(playing.position(at: t0.addingTimeInterval(5)), 15)
        XCTAssertEqual(playing.position(at: t0.addingTimeInterval(500)), 100) // clamped
        let paused = MediaState(isPlaying: false, duration: 100, elapsed: 10, elapsedAt: t0)
        XCTAssertEqual(paused.position(at: t0.addingTimeInterval(5)), 10)
    }

    func testRedundantPositionReportsAreSkipped() {
        let t0 = Date(timeIntervalSince1970: 0)
        let a = NowPlayingState(isPlaying: true, title: "Song", duration: 200, elapsed: 10, elapsedAt: t0, rate: 1)
        var b = a
        b.elapsed = 15; b.elapsedAt = t0.addingTimeInterval(5)   // consistent with playing on
        XCTAssertTrue(NowPlayingProvider.isRedundant(b, after: a))
        b.elapsed = 60                                             // a seek
        XCTAssertFalse(NowPlayingProvider.isRedundant(b, after: a))
        var c = a
        c.isPlaying = false                                        // paused
        XCTAssertFalse(NowPlayingProvider.isRedundant(c, after: a))
        var d = a
        d.title = "Next"                                           // new track
        XCTAssertFalse(NowPlayingProvider.isRedundant(d, after: a))
        XCTAssertFalse(NowPlayingProvider.isRedundant(a, after: nil))
    }

    func testLineSplitter() {
        final class Box: @unchecked Sendable { var lines: [String] = [] }
        let box = Box()
        let s = LineSplitter { d in box.lines.append(String(decoding: d, as: UTF8.self)) }
        s.feed(Data("a\nb".utf8))
        s.feed(Data("c\n\nd\n".utf8))
        XCTAssertEqual(box.lines, ["a", "bc", "d"])
    }

    func testAccentLiftsDarkColourAndSkipsGrey() {
        let darkRed = Array(repeating: (0.4, 0.05, 0.05), count: 50)
        let tint = Artwork.accent(samples: darkRed)
        XCTAssertNotNil(tint)
        XCTAssertGreaterThanOrEqual(max(tint!.red, tint!.green, tint!.blue), 0.85 - 1e-9)
        XCTAssertGreaterThan(tint!.red, tint!.green)
        XCTAssertNil(Artwork.accent(samples: Array(repeating: (0.5, 0.5, 0.5), count: 50)))
    }

    func testAccentAlwaysReadsOnBlack() {
        for rgb in [(0.0, 0.0, 1.0), (1.0, 0.0, 0.0), (0.5, 0.0, 0.6), (0.1, 0.2, 0.5), (0.0, 0.5, 0.0)] {
            let tint = Artwork.accent(samples: Array(repeating: rgb, count: 40))
            XCTAssertNotNil(tint, "\(rgb)")
            XCTAssertGreaterThanOrEqual(Artwork.contrastOnBlack(tint!), 4.5, "\(rgb)")
        }
        // The hue survives the lift: blue art still gives a blue accent.
        let blue = Artwork.accent(samples: Array(repeating: (0.0, 0.0, 1.0), count: 40))!
        XCTAssertGreaterThan(blue.blue, blue.red)
        XCTAssertGreaterThan(blue.blue, blue.green)
    }

    func testBluetoothSymbols() {
        XCTAssertEqual(BluetoothDeviceProvider.symbol(for: "Debz's AirPods Pro"), "airpodspro")
        XCTAssertEqual(BluetoothDeviceProvider.symbol(for: "AirPods Max"), "airpodsmax")
        XCTAssertEqual(BluetoothDeviceProvider.symbol(for: "Sony WH-1000XM5"), "headphones")
    }
}
