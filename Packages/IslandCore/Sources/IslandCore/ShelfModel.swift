import CoreGraphics
import Foundation

/// One file kept in the tray (PLAN.md §3.3). Stored as a bookmark, never a copy, so moving or
/// renaming the file in Finder doesn't break it, and the tray costs no disk space.
public struct ShelfFile: Identifiable, Equatable, Sendable, Codable {
    public let id: UUID
    public var url: URL
    public var bookmark: Data?
    public var addedAt: Date

    public init(id: UUID = UUID(), url: URL, bookmark: Data? = nil, addedAt: Date = Date()) {
        self.id = id
        self.url = url
        self.bookmark = bookmark
        self.addedAt = addedAt
    }

    public var name: String { url.lastPathComponent }
}

/// Pure tray rules, kept apart from AppKit so they're unit-tested.
public enum ShelfRules {
    /// Enough for a working set; older files fall off the end.
    public static let capacity = 30

    /// Newly dropped files go first, in the order dropped. A file already in the tray moves to the
    /// front instead of appearing twice (paths compared after resolving symlinks).
    public static func adding(_ urls: [URL], to files: [ShelfFile], now: Date = Date(),
                              bookmark: (URL) -> Data? = { _ in nil }) -> [ShelfFile] {
        var seen = Set<String>()
        var fresh: [ShelfFile] = []
        for url in urls where url.isFileURL {
            let key = canonical(url)
            guard seen.insert(key).inserted else { continue }
            if let existing = files.first(where: { canonical($0.url) == key }) {
                fresh.append(ShelfFile(id: existing.id, url: url, bookmark: existing.bookmark ?? bookmark(url), addedAt: now))
            } else {
                fresh.append(ShelfFile(url: url, bookmark: bookmark(url), addedAt: now))
            }
        }
        let rest = files.filter { !seen.contains(canonical($0.url)) }
        return Array((fresh + rest).prefix(capacity))
    }

    public static func canonical(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// The pointer is close enough to the notch for a file drag to open the tray: within `reach`
    /// of the top edge and horizontally within `halfWidth` of the notch centre. Coordinates are
    /// AppKit screen coordinates (y up), `top` is the screen's top edge.
    public static func isNearNotch(_ p: CGPoint, notchMidX: CGFloat, top: CGFloat,
                                   reach: CGFloat = 80, halfWidth: CGFloat = 320) -> Bool {
        p.y >= top - reach && p.y <= top + 1 && abs(p.x - notchMidX) <= halfWidth
    }

    /// "3 files", "1 folder", "2 items" for the tray footer and VoiceOver.
    public static func summary(files: Int, folders: Int) -> String {
        switch (files, folders) {
        case (0, 0): return "Empty"
        case (_, 0): return files == 1 ? "1 file" : "\(files) files"
        case (0, _): return folders == 1 ? "1 folder" : "\(folders) folders"
        default: return "\(files + folders) items"
        }
    }
}
