import Foundation

/// The open island's surface (Alcove's island styles). Black matches the camera housing and is
/// the default. The others show the desktop through a dark blur while the panel is open; the
/// band beside the camera always stays solid black so the island still reads as the notch.
public enum IslandMaterial: String, CaseIterable, Sendable, Codable {
    case black, frosted, glass, blur

    public var title: String {
        switch self {
        case .black: "Black"
        case .frosted: "Frosted"
        case .glass: "Glass"
        case .blur: "Blur"
        }
    }

    public var detail: String {
        switch self {
        case .black: "Solid, like the notch"
        case .frosted: "Dark frosted glass"
        case .glass: "Clear, with a lit edge"
        case .blur: "Fades from black to blur"
        }
    }

    public var usesBlur: Bool { self != .black }

    /// Black's opacity from the bottom of the camera band (`top`) to the bottom of the panel
    /// (`bottom`). Text stays white on top, so even Glass keeps a dark veil over the blur.
    public var tint: (top: Double, bottom: Double) {
        switch self {
        case .black: (1, 1)
        case .frosted: (0.62, 0.62)
        case .glass: (0.38, 0.38)
        case .blur: (0.92, 0.3)
        }
    }

    /// Glass gets a faint lit rim.
    public var rimOpacity: Double { self == .glass ? 0.16 : 0 }
}
