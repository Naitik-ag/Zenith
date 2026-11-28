import Foundation

/// Priority classes from PLAN.md §6.2: critical alert > HUD > call > timer-ending > media > ambient.
public enum ActivityPriority: Int, Sendable, Comparable, CaseIterable, Codable {
    case ambient = 0, media, timerEnding, call, hud, critical

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// A live activity as the island sees it. Providers (M2) and the Activity API (M5) produce these.
public struct Activity: Identifiable, Sendable, Equatable {
    public var id: String
    public var priority: ActivityPriority
    public var title: String
    public var subtitle: String?
    /// SF Symbol for the compact leading ear and side bubbles.
    public var symbol: String
    /// Compact trailing ear: short text (e.g. "4:12") or a symbol.
    public var trailingText: String?
    public var trailingSymbol: String?
    /// 0…1, drawn as a ring/bar where relevant.
    public var progress: Double?
    /// Last meaningful change; recency breaks priority ties.
    public var updatedAt: Date

    public init(id: String, priority: ActivityPriority, title: String, subtitle: String? = nil, symbol: String,
                trailingText: String? = nil, trailingSymbol: String? = nil, progress: Double? = nil, updatedAt: Date = .now) {
        self.id = id
        self.priority = priority
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.trailingText = trailingText
        self.trailingSymbol = trailingSymbol
        self.progress = progress
        self.updatedAt = updatedAt
    }
}

public struct ArbiterResult: Sendable, Equatable {
    /// Owns the island (compact ears).
    public var primary: Activity?
    /// Up to `maxBubbles` secondary activities shown as side bubbles.
    public var bubbles: [Activity]
    /// Everything else, in order; they move up as others end.
    public var waiting: [Activity]

    public static let empty = ArbiterResult(primary: nil, bubbles: [], waiting: [])
}

/// Decides which activity is primary, which become side bubbles and which wait (PLAN.md §6.2).
/// Pure, so every rule is unit-tested.
///
/// Order:
/// 1. Critical alerts always win (newest first). Nothing a user does can bury one.
/// 2. The activity the user swiped to (`focused`) comes next.
/// 3. Then pinned activities, newest first.
/// 4. Then by priority class, then recency.
/// Activities the user dismissed are hidden until they update again (`updatedAt` > dismissal time).
public enum ActivityArbiter {
    public static let maxBubbles = 2

    public static func arbitrate(
        _ activities: [Activity],
        pinned: Set<String> = [],
        focused: String? = nil,
        dismissed: [String: Date] = [:],
        maxBubbles: Int = maxBubbles
    ) -> ArbiterResult {
        let visible = activities.filter { a in
            guard let at = dismissed[a.id] else { return true }
            return a.updatedAt > at || a.priority == .critical
        }
        let ordered = order(visible, pinned: pinned, focused: focused)
        guard let first = ordered.first else { return .empty }
        let rest = Array(ordered.dropFirst())
        return ArbiterResult(primary: first, bubbles: Array(rest.prefix(maxBubbles)), waiting: Array(rest.dropFirst(maxBubbles)))
    }

    public static func order(_ activities: [Activity], pinned: Set<String>, focused: String?) -> [Activity] {
        func tier(_ a: Activity) -> Int {
            if a.priority == .critical { return 3 }
            if a.id == focused { return 2 }
            if pinned.contains(a.id) { return 1 }
            return 0
        }
        return activities.sorted { a, b in
            let ta = tier(a), tb = tier(b)
            if ta != tb { return ta > tb }
            if a.priority != b.priority { return a.priority > b.priority }
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            return a.id < b.id // stable, deterministic
        }
    }

    /// The activity a horizontal swipe should focus, or `nil` at either end (the caller rubber-bands).
    /// Steps through the *unfocused* order, so repeated swipes walk the whole list instead of
    /// ping-ponging between two activities. Critical alerts can't be swiped away.
    public static func cycle(
        _ activities: [Activity],
        pinned: Set<String> = [],
        dismissed: [String: Date] = [:],
        current: String?,
        forward: Bool
    ) -> String? {
        let visible = activities.filter { a in
            guard let at = dismissed[a.id] else { return true }
            return a.updatedAt > at || a.priority == .critical
        }
        let base = order(visible, pinned: pinned, focused: nil)
        guard base.first?.priority != .critical,
              let i = base.firstIndex(where: { $0.id == current }) else { return nil }
        let j = forward ? i + 1 : i - 1
        return base.indices.contains(j) ? base[j].id : nil
    }
}
