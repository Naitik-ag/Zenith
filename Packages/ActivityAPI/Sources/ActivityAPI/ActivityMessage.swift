import Foundation
import IslandCore

/// One message on Zenith's socket: a JSON object per line (PLAN §12, ADR 0013).
///
///     {"op":"upsert","id":"build","title":"Building","subtitle":"Zenith","symbol":"hammer",
///      "trailing":"42%","progress":0.42,"tint":"#FF9F0A","priority":"ambient","ttl":600}
///     {"op":"peek","id":"deploy","title":"Deployed","trailing":"Done","seconds":2}
///     {"op":"end","id":"build"}
///     {"op":"claude","event":{…the hook's own JSON from Claude Code…}}
///
/// Ids are namespaced ("api.build") so a script can't replace a built-in activity.
public enum ActivityMessage: Equatable, Sendable {
    case upsert(Activity, ttl: TimeInterval?)
    case peek(Activity, seconds: Double)
    case end(id: String)
    case claude(ClaudeHookEvent)

    public static let idPrefix = "api."
    public static let maxTTL: TimeInterval = 24 * 3600

    public enum ParseError: Error, Equatable { case notJSON, unknownOp, missing(String) }

    public static func parse(_ data: Data) throws(ParseError) -> ActivityMessage {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw .notJSON }
        switch o["op"] as? String {
        case "upsert", "show":
            let a = try activity(o, defaultPriority: .ambient)
            let ttl = (o["ttl"] as? NSNumber).map { min(maxTTL, max(1, $0.doubleValue)) }
            return .upsert(a, ttl: ttl)
        case "peek":
            let a = try activity(o, defaultPriority: .hud)
            let s = (o["seconds"] as? NSNumber)?.doubleValue ?? 2
            return .peek(a, seconds: min(10, max(0.8, s)))
        case "end":
            guard let id = string(o["id"]) else { throw .missing("id") }
            return .end(id: idPrefix + id)
        case "claude":
            guard let e = o["event"] as? [String: Any] else { throw .missing("event") }
            return .claude(ClaudeHookEvent(e))
        default:
            throw .unknownOp
        }
    }

    private static func string(_ v: Any?, max: Int = 80) -> String? {
        guard let s = v as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(max))
    }

    private static func activity(_ o: [String: Any], defaultPriority: ActivityPriority) throws(ParseError) -> Activity {
        guard let id = string(o["id"], max: 64) else { throw .missing("id") }
        guard let title = string(o["title"]) else { throw .missing("title") }
        let priority: ActivityPriority = switch o["priority"] as? String {
        case "timer": .timerEnding
        case "critical": .critical
        case "hud", "alert": .hud
        case "ambient": .ambient
        default: defaultPriority
        }
        let progress = (o["progress"] as? NSNumber).map { min(1, max(0, $0.doubleValue)) }
        return Activity(id: idPrefix + id, priority: priority, title: title, subtitle: string(o["subtitle"]),
                        symbol: string(o["symbol"], max: 60) ?? "app.badge", trailingText: string(o["trailing"], max: 12),
                        progress: progress, tint: string(o["tint"]).flatMap(ActivityTint.init(hex:))?.readableOnBlack)
    }
}

/// The parts of a Claude Code hook event Zenith uses (https://docs.claude.com/en/docs/claude-code/hooks).
public struct ClaudeHookEvent: Equatable, Sendable {
    public var name: String
    public var sessionID: String
    public var cwd: String?
    public var message: String?
    public var toolName: String?
    /// The file a tool works on (Edit, Write, Read), if any.
    public var toolFile: String?

    public init(name: String, sessionID: String, cwd: String? = nil, message: String? = nil, toolName: String? = nil, toolFile: String? = nil) {
        self.name = name
        self.sessionID = sessionID
        self.cwd = cwd
        self.message = message
        self.toolName = toolName
        self.toolFile = toolFile
    }

    init(_ o: [String: Any]) {
        name = o["hook_event_name"] as? String ?? ""
        sessionID = o["session_id"] as? String ?? "default"
        cwd = o["cwd"] as? String
        message = o["message"] as? String
        toolName = o["tool_name"] as? String
        let input = o["tool_input"] as? [String: Any]
        toolFile = (input?["file_path"] as? String ?? input?["notebook_path"] as? String)
    }
}
