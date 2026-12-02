import Foundation

/// A line Zenith writes to a client that subscribed (`{"op":"subscribe"}`): one JSON object per line (ADR 0016).
///
///     {"event":"subscribed"}
///     {"event":"action","id":"focus","action":"Pause"}
///
/// Ids are the client's own, without the `api.` prefix. Clients should ignore events and fields they don't know,
/// so new ones can be added without breaking them.
public enum ActivityEvent: Equatable, Sendable {
    /// Sent once, right after `subscribe`. A Zenith without events closes the connection instead, so a client can
    /// tell the two apart.
    case subscribed
    /// The button on an API activity's open card was pressed. `title` is the label it had (`action` in the upsert),
    /// so a client that changes the label (Pause, Resume) knows which one the person saw.
    case action(id: String, title: String?)

    public var line: Data {
        var o = ["event": "subscribed"]
        if case .action(let id, let title) = self {
            o = ["event": "action", "id": id.hasPrefix(ActivityMessage.idPrefix) ? String(id.dropFirst(ActivityMessage.idPrefix.count)) : id]
            o["action"] = title
        }
        var d = (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        d.append(UInt8(ascii: "\n"))
        return d
    }
}
