import AppKit
import IslandCore
import QuartzCore

/// Engine (a): the island is a `CAShapeLayer` whose `path` springs with `CASpringAnimation`, plus a
/// `body` layer (future content clip) whose `bounds`/`position` spring in lock-step. Core Animation
/// hands the animation to the render server, so after the one commit that starts a morph, the app
/// process does no work per frame, even at 120Hz.
@MainActor
final class CAMorphEngine: MorphEngine {
    let kind = MorphEngineKind.coreAnimation
    let view: NSView

    private let root = CALayer()
    private let shape = CAShapeLayer()
    private let outline = CAShapeLayer()
    /// The rectangle content will be clipped to in M1 (masksToBounds). Animating its bounds is part
    /// of the spike so we measure the realistic two-property commit, not just the path.
    private let body = CALayer()
    private let centerX: CGFloat
    private var current: IslandShapeSpec?

    private static let morphKeys = ["path", "bounds", "position"]

    init(size: CGSize, scale: CGFloat) {
        centerX = size.width / 2
        view = LayerHostingView(frame: CGRect(origin: .zero, size: size))
        root.frame = CGRect(origin: .zero, size: size)
        root.isGeometryFlipped = true // y-down, matching IslandPathBuilder
        root.actions = Self.noActions

        for layer in [shape, outline] {
            layer.frame = root.bounds
            layer.actions = Self.noActions
            layer.contentsScale = scale
        }
        shape.fillColor = CGColor(gray: 0, alpha: 1)
        outline.fillColor = nil
        outline.strokeColor = CGColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)
        outline.lineWidth = 1
        outline.isHidden = true

        body.actions = Self.noActions
        body.masksToBounds = true
        body.anchorPoint = CGPoint(x: 0.5, y: 0)

        root.addSublayer(shape)
        root.addSublayer(body)
        root.addSublayer(outline)
        view.layer = root
        view.wantsLayer = true
    }

    var showsOutline: Bool {
        get { !outline.isHidden }
        set { outline.isHidden = !newValue }
    }

    func morph(to spec: IslandShapeSpec, motion: MorphMotion) {
        let targetPath = IslandPathBuilder.path(for: spec, centerX: centerX)
        let targetBounds = CGRect(x: 0, y: 0, width: spec.bodyWidth, height: spec.height)
        let targetPosition = CGPoint(x: centerX, y: 0)
        defer { current = spec }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard current != nil, motion != .none else {
            for l in [shape, outline] { l.removeAllAnimations(); l.path = targetPath }
            body.removeAllAnimations()
            body.bounds = targetBounds
            body.position = targetPosition
            return
        }

        // Retarget: start from what is on screen *now* (the presentation layer), not from the old
        // model value, so reversing mid-flight never jumps. `CASpringAnimation` can't take a vector
        // velocity for a path, so the new spring starts at rest; see docs/decisions/0001.
        let fromPath = shape.presentation()?.path ?? shape.path
        let fromBounds = body.presentation()?.bounds ?? body.bounds
        let fromPosition = body.presentation()?.position ?? body.position

        for l in [shape, outline] {
            l.path = targetPath
            l.add(animation("path", from: fromPath, to: targetPath, motion: motion), forKey: "morph.path")
        }
        body.bounds = targetBounds
        body.position = targetPosition
        body.add(animation("bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: targetBounds), motion: motion), forKey: "morph.bounds")
        body.add(animation("position", from: NSValue(point: fromPosition), to: NSValue(point: targetPosition), motion: motion), forKey: "morph.position")
    }

    private func animation(_ keyPath: String, from: Any?, to: Any?, motion: MorphMotion) -> CAAnimation {
        switch motion {
        case .spring(let token):
            let a = CASpringAnimation(keyPath: keyPath)
            a.mass = token.mass
            a.stiffness = token.stiffness
            a.damping = token.damping
            a.initialVelocity = 0
            a.fromValue = from
            a.toValue = to
            a.duration = token.settlingDuration()
            return a
        case .reduced, .none:
            let a = CABasicAnimation(keyPath: keyPath)
            a.fromValue = from
            a.toValue = to
            a.duration = 0.15
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            return a
        }
    }

    private static let noActions: [String: CAAction] = [
        "path": NSNull(), "bounds": NSNull(), "position": NSNull(), "contents": NSNull(),
        "hidden": NSNull(), "sublayers": NSNull(),
    ]
}

/// A layer-hosting view (we own the layer tree; AppKit never redraws it).
private final class LayerHostingView: NSView {
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // the stage view handles input
}
