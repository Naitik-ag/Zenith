import Foundation

/// Decides what Peek shows next (PLAN.md §4.1). Pure, so the HUD rules are unit-tested.
///
/// - Alerts queue and show one at a time.
/// - A level HUD (volume, brightness…) never waits: it replaces whatever peek is showing, and a
///   repeat press of the same HUD updates it in place and restarts its timer. The alert it bumped
///   goes back to the front of the queue with its full time.
public struct PeekQueue: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public var activity: Activity
        public var duration: Duration
        public var isLevel: Bool

        public init(activity: Activity, duration: Duration, isLevel: Bool) {
            self.activity = activity
            self.duration = duration
            self.isLevel = isLevel
        }
    }

    public enum Action: Sendable, Equatable {
        /// Nothing visible changes (queued behind the current peek).
        case none
        /// Show this entry now (from rest, or replacing the current one).
        case show(Entry)
        /// Same peek, new content: update in place and restart the timer.
        case update(Entry)
    }

    public private(set) var current: Entry?
    public private(set) var queue: [Entry] = []

    public init() {}

    public mutating func enqueue(_ e: Entry) -> Action {
        guard let cur = current else {
            current = e
            return .show(e)
        }
        if cur.activity.id == e.activity.id {
            current = e
            return .update(e)
        }
        if e.isLevel {
            // Drop older copies of this HUD; put a bumped alert back at the front.
            queue.removeAll { $0.activity.id == e.activity.id }
            if !cur.isLevel { queue.insert(cur, at: 0) }
            current = e
            return cur.isLevel ? .update(e) : .show(e)
        }
        if let i = queue.firstIndex(where: { $0.activity.id == e.activity.id }) {
            queue[i] = e
        } else {
            queue.append(e)
        }
        return .none
    }

    /// The current peek's time ran out. Returns the next one to show, if any.
    public mutating func finish() -> Entry? {
        current = nil
        guard !queue.isEmpty else { return nil }
        let next = queue.removeFirst()
        current = next
        return next
    }

    /// The user opened the island from a peek, or paused: drop everything.
    public mutating func clear() {
        current = nil
        queue.removeAll()
    }
}
