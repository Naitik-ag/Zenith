@testable import ActivityAPI
import Foundation
import IslandCore
import XCTest

@MainActor
final class RecordingSink: ActivitySink {
    var live: [String: Activity] = [:]
    var peeks: [Activity] = []
    func upsert(_ a: Activity) { live[a.id] = a }
    func end(_ id: String) { live[id] = nil }
    func peek(_ a: Activity, duration: Duration) { peeks.append(a) }
    func showLevel(_ a: Activity) {}
    var canShowHUD: Bool { true }
}

@MainActor
final class ActivityAPITests: XCTestCase {
    func parse(_ s: String) throws -> ActivityMessage { try ActivityMessage.parse(Data(s.utf8)) }

    func testUpsertIsNamespacedAndClamped() throws {
        guard case .upsert(let a, let ttl) = try parse(##"{"op":"show","id":"build","title":"Building","progress":3,"tint":"#000000","ttl":999999}"##) else { return XCTFail() }
        XCTAssertEqual(a.id, "api.build")
        XCTAssertEqual(a.progress, 1)
        XCTAssertGreaterThanOrEqual(a.tint?.contrastOnBlack ?? 0, 4.5)
        XCTAssertEqual(ttl, ActivityMessage.maxTTL)
        XCTAssertEqual(a.symbol, "app.badge")
    }

    func testRejectsBadMessages() {
        XCTAssertThrowsError(try parse("nope"))
        XCTAssertThrowsError(try parse(#"{"op":"upsert","title":"x"}"#))
        XCTAssertThrowsError(try parse(#"{"op":"dance","id":"x"}"#))
        XCTAssertEqual(try parse(#"{"op":"end","id":"x"}"#), .end(id: "api.x"))
    }

    func testClaudeLifecycle() throws {
        let sink = RecordingSink()
        let c = ClaudeSessions(sink: sink)
        var t = Date(timeIntervalSince1970: 0)
        c.now = { t }
        let id = ClaudeSessions.activityID("s1")
        c.handle(.init(name: "UserPromptSubmit", sessionID: "s1", cwd: "/p/Zenith"))
        XCTAssertEqual(sink.live[id]?.title, "Zenith")
        XCTAssertEqual(sink.live[id]?.trailingText, "<1m")
        t += 125
        c.handle(.init(name: "PreToolUse", sessionID: "s1", toolName: "Edit", toolFile: "/a/b/View.swift"))
        XCTAssertEqual(sink.live[id]?.subtitle, "Editing View.swift")
        XCTAssertEqual(sink.live[id]?.trailingText, "2m")
        c.handle(.init(name: "Notification", sessionID: "s1", message: "Claude needs your permission to use Bash"))
        XCTAssertEqual(sink.live[id]?.trailingText, "Needs you")
        XCTAssertEqual(sink.live[id]?.priority, .call)
        XCTAssertEqual(sink.peeks.last?.subtitle, "Allow Bash")
        c.handle(.init(name: "PostToolUse", sessionID: "s1"))
        XCTAssertEqual(sink.live[id]?.priority, .ambient)
        c.handle(.init(name: "Stop", sessionID: "s1"))
        XCTAssertNil(sink.live[id])
        XCTAssertEqual(sink.peeks.last?.trailingText, "Done")
        // The idle reminder after a finished turn is ignored.
        let n = sink.peeks.count
        c.handle(.init(name: "Notification", sessionID: "s1", message: "Claude is waiting for your input"))
        XCTAssertEqual(sink.peeks.count, n)
        XCTAssertNil(sink.live[id])
    }

    func testClaudeSessionOpensItsHostApp() throws {
        guard case .claude(let e) = try parse(##"{"op":"claude","app":"com.apple.Terminal","event":{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/tmp/zen"}}"##)
        else { return XCTFail() }
        XCTAssertEqual(e.hostApp, "com.apple.Terminal")
        let sink = RecordingSink()
        let c = ClaudeSessions(sink: sink)
        c.handle(e)
        XCTAssertEqual(sink.live[ClaudeSessions.activityID("s1")]?.appBundleID, "com.apple.Terminal")
        c.stop()

        // Older hook scripts send no app, and junk is dropped: the Claude app is the fallback.
        guard case .claude(let old) = try parse(##"{"op":"claude","app":"a b;rm","event":{"hook_event_name":"UserPromptSubmit","session_id":"s2"}}"##)
        else { return XCTFail() }
        XCTAssertNil(old.hostApp)
        c.handle(old)
        XCTAssertEqual(sink.live[ClaudeSessions.activityID("s2")]?.appBundleID, ClaudeSessions.desktopApp)
        c.stop()
    }

    func testElapsedLabels() {
        XCTAssertEqual(ClaudeSessions.elapsed(30), "<1m")
        XCTAssertEqual(ClaudeSessions.elapsed(59 * 60), "59m")
        XCTAssertEqual(ClaudeSessions.elapsed(65 * 60), "1h 05m")
    }
}
