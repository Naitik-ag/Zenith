import AppKit
import IslandCore

/// The two M0 morph implementations (PLAN.md §6.4). Both draw the same `IslandPathBuilder` path
/// with the same §8 spring tokens; only *where* the per-frame interpolation runs differs.
public enum MorphEngineKind: String, CaseIterable, Sendable {
    /// `CAShapeLayer` path + bounds animated by `CASpringAnimation`: interpolated in the render server.
    case coreAnimation = "ca"
    /// SwiftUI `Shape` with `animatableData`: the path is rebuilt in-process every frame.
    case swiftUI = "swiftui"

    public var displayName: String {
        switch self {
        case .coreAnimation: "Core Animation (render server)"
        case .swiftUI: "SwiftUI (animatableData)"
        }
    }
}

/// How a morph should move.
public enum MorphMotion: Sendable, Equatable {
    case none
    case spring(SpringToken)
    /// Reduce Motion: a short, non-bouncy ease (PLAN.md §8).
    case reduced
}

@MainActor
public protocol MorphEngine: AnyObject {
    var kind: MorphEngineKind { get }
    /// The view to install in the stage. Sized to the stage, y-down, top of screen at y = 0.
    var view: NSView { get }
    /// Morph to `spec`. Must retarget from the current on-screen value if a morph is in flight.
    func morph(to spec: IslandShapeSpec, motion: MorphMotion)
    /// Debug aid: stroke the outline in red so it can be compared with the physical notch.
    var showsOutline: Bool { get set }
}

@MainActor
public func makeMorphEngine(_ kind: MorphEngineKind, size: CGSize, scale: CGFloat) -> MorphEngine {
    switch kind {
    case .coreAnimation: CAMorphEngine(size: size, scale: scale)
    case .swiftUI: SwiftUIMorphEngine(size: size)
    }
}
