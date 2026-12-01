import Foundation

/// The open island's surface (island styles). Black matches the camera housing and is
/// the default. The others show the desktop through a dark blur while the panel is open; the
/// band beside the camera always stays solid black so the island still reads as the notch.
///
/// Glass and Blur both start black under the camera band, so they're told apart by how they
/// fade: Glass clears quickly to a see-through panel with a lit edge, while Blur fades evenly
/// all the way down and stays dark through the middle.
public enum IslandMaterial: String, CaseIterable, Sendable, Codable {
    case black, glass, blur

    /// The saved preference. Frosted (removed in 1.1.0) becomes Glass, its closest style.
    public init(stored: String?) {
        self = stored == "frosted" ? .glass : IslandMaterial(rawValue: stored ?? "") ?? .black
    }

    public var title: String {
        switch self {
        case .black: "Black"
        case .glass: "Glass"
        case .blur: "Blur"
        }
    }

    public var detail: String {
        switch self {
        case .black: "Solid, like the notch"
        case .glass: "Clears fast to glass, lit edge"
        case .blur: "Fades slowly from black to blur"
        }
    }

    public var usesBlur: Bool { self != .black }

    /// How many points `tintStops` has (the same for every style, so the fade can animate
    /// between styles and to and from solid black).
    public static let stopCount = 4

    /// Black's opacity down the panel, below the camera band: `position` 0 is just under the band,
    /// 1 the bottom of the panel. Text stays white on top, so even Glass keeps a dark veil.
    public var tintStops: [(position: Double, alpha: Double)] {
        switch self {
        case .black:
            [(0, 1), (1.0 / 3, 1), (2.0 / 3, 1), (1, 1)]
        case .glass:
            // A short eased fade (about the first third), then clear glass the rest of the way.
            [(0, 1), (0.14, 0.6), (0.36, 0.3), (1, 0.3)]
        case .blur:
            // A straight line from 0.95 to 0.22 (the stops just sample it).
            [(0, 0.95), (1.0 / 3, 0.95 - 0.73 / 3), (2.0 / 3, 0.95 - 0.73 * 2 / 3), (1, 0.22)]
        }
    }

    /// Glass gets a lit rim, bright enough to tell it from Blur at a glance.
    public var rimOpacity: Double { self == .glass ? 0.24 : 0 }
}
