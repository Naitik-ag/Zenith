import Foundation
import IslandCore
import XCTest

final class BuildRulesTests: XCTestCase {
    func testElapsedCountsUp() {
        XCTAssertEqual(BuildRules.elapsed(0), "0:00")
        XCTAssertEqual(BuildRules.elapsed(7.9), "0:07")
        XCTAssertEqual(BuildRules.elapsed(65), "1:05")
        XCTAssertEqual(BuildRules.elapsed(3723), "1:02:03")
        XCTAssertEqual(BuildRules.elapsed(-3), "0:00")
    }

    func testSpokenDurations() {
        XCTAssertEqual(BuildRules.spoken(42.7), "42 s")
        XCTAssertEqual(BuildRules.spoken(65), "1 min 5 s")
        XCTAssertEqual(BuildRules.spoken(120), "2 min")
        XCTAssertEqual(BuildRules.spoken(3720), "1 h 2 min")
        XCTAssertEqual(BuildRules.spoken(7200), "2 h")
    }

    func testWhichBuildsAnnounce() {
        XCTAssertTrue(BuildRules.announces(.failed, duration: 1, sync: false))
        XCTAssertTrue(BuildRules.announces(.failed, duration: nil, sync: true))
        XCTAssertFalse(BuildRules.announces(.succeeded, duration: 2, sync: false))
        XCTAssertTrue(BuildRules.announces(.succeeded, duration: 42, sync: false))
        XCTAssertFalse(BuildRules.announces(.succeeded, duration: 42, sync: true))
        XCTAssertFalse(BuildRules.announces(.stopped, duration: 600, sync: false))
    }

    func testDerivedDataNames() {
        XCTAssertEqual(BuildRules.projectName(derivedDataFolder: "ArtiumApplication-afopdvxizxtuoxbwkvuevgiolewm"), "ArtiumApplication")
        XCTAssertEqual(BuildRules.projectName(derivedDataFolder: "My-App-bgqcaufhuyijiufabehjwepttvva"), "My-App")
        XCTAssertEqual(BuildRules.projectName(derivedDataFolder: "My-App"), "My-App")
    }

    func testSchemeFromTitle() {
        XCTAssertEqual(BuildRules.scheme(fromTitle: "Building project Zenith with scheme Zenith and configuration Debug"), "Zenith")
        XCTAssertEqual(BuildRules.scheme(fromTitle: "Building workspace App with scheme App Dev"), "App Dev")
        XCTAssertNil(BuildRules.scheme(fromTitle: "Clean"))
    }

    func testXcodeManifest() {
        func entry(_ status: String, _ start: Double, _ stop: Double) -> [String: Any] {
            ["title": "Building project Zenith with scheme Zenith", "timeStartedRecording": start, "timeStoppedRecording": stop,
             "primaryObservable": ["highLevelStatus": status]]
        }
        let manifest: [String: Any] = ["logs": ["a": entry("S", 100, 120), "b": entry("E", 200, 242.5)]]
        let r = BuildRules.xcodeResult(manifest: manifest, since: 190)
        XCTAssertEqual(r?.outcome, .failed)
        XCTAssertEqual(r?.duration ?? 0, 42.5, accuracy: 0.001)
        XCTAssertNil(BuildRules.xcodeResult(manifest: manifest, since: 300), "an older build isn't this one's result")
        XCTAssertEqual(BuildRules.xcodeResult(manifest: ["logs": ["w": entry("W", 1, 2)]], since: 0)?.outcome, .succeeded)
        XCTAssertEqual(BuildRules.xcodeResult(manifest: ["logs": ["c": entry("C", 1, 2)]], since: 0)?.outcome, .stopped)
        XCTAssertNil(BuildRules.xcodeResult(manifest: [:], since: 0))
    }
}
