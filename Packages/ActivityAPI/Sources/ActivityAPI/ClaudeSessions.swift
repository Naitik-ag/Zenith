import AppKit
import Foundation
import IslandCore

/// Claude Code sessions as live activities: working (with time elapsed), waiting for you
/// (a permission prompt), and a "Done" alert when a turn ends. Driven entirely by hook events.
///
/// Cost: one wakeup a minute per working session (the elapsed label), nothing otherwise.
@MainActor
public final class ClaudeSessions {
    /// Claude's own orange (#D97757), lifted for contrast on black.
    public static let tint = ActivityTint(hex: "#D97757")!.readableOnBlack
    public static let symbol = "sparkle"
    /// A session nobody hears from for this long is assumed gone (terminal closed mid-turn).
    public static let staleAfter: TimeInterval = 30 * 60
    /// Opened from a session's card when the hook couldn't say which app the session runs in.
    public static let desktopApp = "com.anthropic.claudefordesktop"

    public enum Phase: Equatable, Sendable { case working, waiting }

    struct Session {
        var project: String
        var phase: Phase
        var started: Date
        var lastEvent: Date
        var detail: String?
        /// The app the session runs in (bundle id), opened from its card.
        var app: String?
    }

    private weak var sink: ActivitySink?
    private var sessions: [String: Session] = [:]
    private var tick: Task<Void, Never>?
    /// Sound when a turn finishes (Settings).
    public var playsSound: () -> Bool = { false }
    public var now: () -> Date = { Date() }

    public init(sink: ActivitySink) { self.sink = sink }

    public static func activityID(_ session: String) -> String { "claude." + session.prefix(12) }

    public func handle(_ e: ClaudeHookEvent) {
        let id = e.sessionID
        let project = e.cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? sessions[id]?.project ?? "Claude Code"
        let t = now()
        let app = e.hostApp ?? sessions[id]?.app ?? Self.desktopApp
        switch e.name {
        case "UserPromptSubmit":
            sessions[id] = Session(project: project, phase: .working, started: t, lastEvent: t, detail: nil, app: app)
        case "PreToolUse", "PostToolUse":
            // A tool running means any permission prompt was answered.
            var s = sessions[id] ?? Session(project: project, phase: .working, started: t, lastEvent: t)
            s.app = app
            s.phase = .working
            s.lastEvent = t
            if e.name == "PreToolUse" { s.detail = Self.describe(tool: e.toolName, file: e.toolFile) }
            sessions[id] = s
        case "Notification":
            // "waiting for your input" arrives after a finished turn sits idle: already announced.
            guard var s = sessions[id], !(e.message ?? "").localizedCaseInsensitiveContains("waiting for your input") else { return }
            s.phase = .waiting
            s.lastEvent = t
            s.detail = Self.shorten(e.message) ?? "Needs your OK"
            sessions[id] = s
            var ask = Activity(id: "claude.ask", priority: .hud, title: s.project, subtitle: s.detail,
                               symbol: "hand.raised.fill", trailingText: "Needs you", tint: .orange)
            ask.appBundleID = s.app
            sink?.peek(ask, duration: .milliseconds(3000))
        case "Stop":
            guard let s = sessions.removeValue(forKey: id) else { break }
            sink?.end(Self.activityID(id))
            let took = Self.elapsed(t.timeIntervalSince(s.started))
            var done = Activity(id: "claude.done", priority: .hud, title: s.project, subtitle: "Finished in \(took)",
                                symbol: "checkmark.circle.fill", trailingText: "Done", tint: .green)
            done.appBundleID = s.app
            sink?.peek(done, duration: .milliseconds(2600))
            if playsSound() { Self.chime() }
        case "SessionEnd":
            sessions[id] = nil
            sink?.end(Self.activityID(id))
        default:
            break
        }
        publish()
    }

    /// Re-publish every session (elapsed labels) and drop stale ones.
    func publish() {
        let t = now()
        for (id, s) in sessions where t.timeIntervalSince(s.lastEvent) > Self.staleAfter {
            sessions[id] = nil
            sink?.end(Self.activityID(id))
        }
        for (id, s) in sessions {
            let waiting = s.phase == .waiting
            var a = Activity(id: Self.activityID(id), priority: waiting ? .call : .ambient, title: s.project,
                             subtitle: s.detail ?? (waiting ? "Needs your OK" : "Working"),
                             symbol: waiting ? "hand.raised.fill" : Self.symbol,
                             trailingText: waiting ? "Needs you" : Self.elapsed(t.timeIntervalSince(s.started)),
                             updatedAt: s.lastEvent, tint: waiting ? .orange : Self.tint)
            a.appBundleID = s.app ?? Self.desktopApp
            sink?.upsert(a)
        }
        schedule()
    }

    private func schedule() {
        tick?.cancel()
        guard let oldest = sessions.values.filter({ $0.phase == .working }).map(\.started).min() else { tick = nil; return }
        // Labels change on whole minutes since the session started.
        let age = now().timeIntervalSince(oldest)
        let wait = 60 - age.truncatingRemainder(dividingBy: 60) + 0.05
        tick = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.publish()
        }
    }

    public func stop() {
        tick?.cancel()
        tick = nil
        for id in sessions.keys { sink?.end(Self.activityID(id)) }
        sessions.removeAll()
    }

    /// "<1m", "4m", "1h 05m".
    public static func elapsed(_ t: TimeInterval) -> String {
        let m = Int(max(0, t) / 60)
        if m < 1 { return "<1m" }
        return m < 60 ? "\(m)m" : String(format: "%dh %02dm", m / 60, m % 60)
    }

    static func describe(tool: String?, file: String?) -> String? {
        let name = file.map { URL(fileURLWithPath: $0).lastPathComponent }
        switch tool {
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return name.map { "Editing \($0)" } ?? "Editing"
        case "Read": return name.map { "Reading \($0)" } ?? "Reading"
        case "Bash": return "Running a command"
        case "Grep", "Glob": return "Searching"
        case "WebFetch", "WebSearch": return "Looking it up"
        case "Task", "Agent": return "Running an agent"
        case .some(let t) where t.hasPrefix("mcp__"): return "Using \(t.split(separator: "__").dropFirst().first ?? "a tool")"
        case .some: return "Working"
        case .none: return nil
        }
    }

    static func shorten(_ message: String?) -> String? {
        guard var m = message?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty else { return nil }
        m = m.replacingOccurrences(of: "Claude needs your permission to use ", with: "Allow ")
        return String(m.prefix(60))
    }

    private static func chime() {
        guard let s = NSSound(named: "Glass")?.copy() as? NSSound else { return }
        s.volume = 0.4
        s.play()
    }
}
