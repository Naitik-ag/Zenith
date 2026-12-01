@testable import ActivityAPI
import Foundation
import IslandCore
@testable import Providers
import XCTest

@MainActor
final class BuildProviderTests: XCTestCase {
    func testGradleMessages() throws {
        guard case .build(let e) = try ActivityMessage.parse(Data(#"{"op":"build","event":"start","tool":"gradle","dir":"/p/app","project":"demo","tasks":"assembleDebug","ide":true,"sync":false}"#.utf8))
        else { return XCTFail() }
        XCTAssertEqual(e, GradleBuildEvent(ended: false, dir: "/p/app", project: "demo", tasks: "assembleDebug", fromIDE: true))
        guard case .build(let end) = try ActivityMessage.parse(Data(#"{"op":"build","event":"end","failed":true,"dir":"/p/app"}"#.utf8))
        else { return XCTFail() }
        XCTAssertTrue(end.ended && end.failed)
        XCTAssertEqual(end.project, "app", "falls back to the folder name")
        XCTAssertThrowsError(try ActivityMessage.parse(Data(#"{"op":"build","event":"start"}"#.utf8)))
    }

    func testRunCountsUpThenAnnounces() {
        let sink = RecordingSink()
        let b = BuildProvider(sink: sink)
        var t = Date(timeIntervalSince1970: 1000)
        b.now = { t }
        b.started(key: "k", tool: .gradle, project: "demo", detail: "assembleDebug", app: BuildProvider.androidStudio)
        b.started(key: "k", tool: .gradle, project: "demo") // Gradle reports the start twice: ignored
        let id = BuildProvider.activityID("k")
        XCTAssertNil(sink.live[id], "not shown until it has run a second")
        t += 1
        b.started(key: "other", tool: .gradle, project: "x") // any publish re-checks
        XCTAssertEqual(sink.live[id]?.trailingText, "0:01")
        XCTAssertEqual(sink.live[id]?.subtitle, "Building · assembleDebug")
        XCTAssertEqual(sink.live[id]?.appBundleID, BuildProvider.androidStudio)
        t += 64
        b.ended(key: "k", outcome: .succeeded, tool: .gradle)
        XCTAssertNil(sink.live[id])
        XCTAssertEqual(sink.peeks.last?.subtitle, "Built in 1 min 5 s")
        XCTAssertEqual(sink.peeks.last?.trailingText, "1:05")
        XCTAssertEqual(sink.peeks.last?.appBundleID, BuildProvider.androidStudio)
        XCTAssertEqual(b.keys(for: .gradle), ["other"])
        b.stop()
    }

    func testQuickSuccessAndSyncsStayQuiet() {
        let sink = RecordingSink()
        let b = BuildProvider(sink: sink)
        var t = Date(timeIntervalSince1970: 1000)
        b.now = { t }
        b.started(key: "a", tool: .xcode, project: "App")
        t += 2
        b.ended(key: "a", outcome: .succeeded, tool: .xcode)
        b.started(key: "s", tool: .gradle, project: "demo", sync: true)
        t += 1
        b.started(key: "poke", tool: .gradle, project: "x")
        XCTAssertEqual(sink.live[BuildProvider.activityID("s")]?.subtitle, "Syncing")
        t += 30
        b.ended(key: "s", outcome: .succeeded, tool: .gradle)
        XCTAssertTrue(sink.peeks.isEmpty)
        // A failure Zenith never saw start is still worth saying.
        b.ended(key: "never", outcome: .failed, tool: .gradle, project: "demo")
        XCTAssertEqual(sink.peeks.last?.subtitle, "Build failed")
        b.stop()
    }
}
