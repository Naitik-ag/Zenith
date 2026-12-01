import AppKit
import IslandCore
import QuartzCore

/// The island's surface: a layer-hosting view whose `CAShapeLayer` path (and the body clip layer's
/// bounds/position) spring in the **render server** with `CASpringAnimation` (ADR 0001).
///
/// Retargeting is analytic: the view keeps the parameters of the spring in flight and solves the
/// same equations Core Animation runs (`SpringSolver`), so a new target starts from the exact
/// on-screen shape *with its velocity*, and never reads the presentation layer. Retargets are
/// committed on the next display-link tick so the new animation reaches the render server early
/// in a frame instead of mid-frame (M0's retarget hitches).
@MainActor
public final class IslandSurfaceView: NSView {
    private let root = CALayer()
    private let shape = CAShapeLayer()
    /// Second shape for Reduce Motion crossfades (§8): fades in the target while `shape` fades out.
    private let fadeShape = CAShapeLayer()
    private var outline: CAShapeLayer?
    /// Shapes that follow every morph of `shape`: the material's mask and Glass's rim.
    public let materialMask = CAShapeLayer()
    private let rim = CAShapeLayer()
    /// Per-height black for the material styles (the shape's mask; all opaque for Black).
    private let tintMask = CAGradientLayer()
    private var material: IslandMaterial = .black
    private var materialOpen = false
    /// The rectangle panel content is clipped to (masksToBounds). Springs in lock-step with the path.
    public let body = CALayer()
    private let compact = CompactContentLayer()
    private var bubbles: [String: BubbleLayer] = [:]

    private var layout: IslandLayout
    private var specs: [IslandState: IslandShapeSpec] = [:]
    private var paths: [IslandState: CGPath] = [:]
    private var centerX: CGFloat

    /// The morph in flight, if any (from, to, spring, start time).
    private struct Flight {
        var from: IslandShapeSpec
        var to: IslandShapeSpec
        var solver: SpringSolver
        var begin: CFTimeInterval
        var duration: CFTimeInterval
    }
    private var flight: Flight?
    /// Target when nothing is moving (or the tracked gesture value).
    private var restingSpec: IslandShapeSpec
    private var pendingRetarget: (spec: IslandShapeSpec, path: CGPath, token: SpringToken)?
    private var link: CADisplayLink?
    public var backingScale: CGFloat = 2 { didSet { applyScale() } }

    public init(layout: IslandLayout, scale: CGFloat) {
        self.layout = layout
        centerX = layout.stageSize.width / 2
        restingSpec = layout.spec(for: .dormant)
        backingScale = scale
        super.init(frame: CGRect(origin: .zero, size: layout.stageSize))
        root.frame = bounds
        root.isGeometryFlipped = true // y-down, matching IslandPathBuilder
        root.actions = Self.noActions
        for l in [shape, fadeShape, rim] {
            l.frame = root.bounds
            l.actions = Self.noActions
            l.fillColor = CGColor(gray: 0, alpha: 1)
        }
        fadeShape.opacity = 0
        materialMask.actions = Self.noActions
        materialMask.fillColor = CGColor(gray: 0, alpha: 1)
        rim.actions = Self.noActions
        rim.fillColor = nil
        rim.lineWidth = 1
        rim.strokeColor = CGColor(gray: 1, alpha: 1)
        rim.opacity = 0
        tintMask.actions = Self.noActions
        tintMask.colors = Array(repeating: CGColor(gray: 0, alpha: 1), count: 2 + IslandMaterial.stopCount)
        body.actions = Self.noActions
        body.masksToBounds = true
        body.anchorPoint = CGPoint(x: 0.5, y: 0)
        root.addSublayer(shape)
        root.addSublayer(fadeShape)
        root.addSublayer(rim)
        root.addSublayer(body)
        body.addSublayer(compact)
        layer = root
        wantsLayer = true
        rebuildCache()
        layoutMaterial()
        apply(restingSpec, path: paths[.dormant]!)
        layoutCompact()
        applyScale()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }
    public override var wantsUpdateLayer: Bool { true }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil } // the stage view owns input

    // MARK: - Layout

    public func update(layout newLayout: IslandLayout, state: IslandState) {
        layout = newLayout
        centerX = layout.stageSize.width / 2
        frame = CGRect(origin: .zero, size: layout.stageSize)
        root.frame = bounds
        for l in [shape, fadeShape, rim] { l.frame = root.bounds }
        layoutMaterial()
        rebuildCache()
        cancelFlight()
        restingSpec = specs[state]!
        apply(restingSpec, path: paths[state]!)
        layoutCompact()
        layoutBubbles(animated: false)
    }

    /// Only the panel's size or the peek style changed: rebuild those cached paths, leave whatever
    /// is on screen alone.
    public func setPanel(layout newLayout: IslandLayout) {
        layout = newLayout
        for state in [IslandState.expanded, .peek] {
            let spec = layout.spec(for: state)
            specs[state] = spec
            paths[state] = IslandPathBuilder.path(for: spec, centerX: centerX)
        }
        layoutMaterial()
    }

    /// The ears changed width for new compact content: rebuild every grown state (they all start
    /// from the compact width) and re-lay the ears. The caller morphs and re-places the bubbles.
    /// `token`: spring the ear contents to their new places with the shape (nil snaps: Reduce Motion,
    /// or the ears aren't showing).
    public func setCompactEar(layout newLayout: IslandLayout, token: SpringToken?) {
        layout = newLayout
        for state in [IslandState.compact, .peek, .expanded] {
            let spec = layout.spec(for: state)
            specs[state] = spec
            paths[state] = IslandPathBuilder.path(for: spec, centerX: centerX)
        }
        let begin = CACurrentMediaTime()
        layoutCompact(spring: token.map { t in { [unowned self] from, to in
            self.springAnimation("position", from: NSValue(point: from), to: NSValue(point: to), token: t, velocity: 0, begin: begin)
        } })
    }

    /// Ear text width for an activity (nil: a glyph or the bars, which fit the minimum ear).
    static func compactTextWidth(for activity: Activity?) -> CGFloat? {
        guard let a = activity, a.media == nil, let t = a.trailingText else { return nil }
        return CompactContentLayer.textWidth(t)
    }

    /// Paths are built once per layout; a morph never builds a path for a state target.
    private func rebuildCache() {
        for s in IslandState.allCases {
            let spec = layout.spec(for: s)
            specs[s] = spec
            paths[s] = IslandPathBuilder.path(for: spec, centerX: centerX)
        }
    }

    public func spec(for state: IslandState) -> IslandShapeSpec { specs[state]! }

    // MARK: - Morph

    /// The shape on screen right now, solved analytically (no presentation-layer read).
    public var currentSpec: IslandShapeSpec {
        guard let f = flight else { return restingSpec }
        let t = CACurrentMediaTime() - f.begin
        if t >= f.duration { return f.to }
        return f.from.interpolated(to: f.to, fraction: f.solver.progress(at: t))
    }

    /// Current shape velocity in points per second along each component.
    private var currentVelocity: IslandShapeSpec {
        guard let f = flight else { return .zero }
        let t = CACurrentMediaTime() - f.begin
        if t >= f.duration { return .zero }
        return (f.to - f.from).scaled(f.solver.progressVelocity(at: t))
    }

    public var isMoving: Bool {
        guard let f = flight else { return false }
        return CACurrentMediaTime() - f.begin < f.duration
    }

    /// Spring to `state`. `velocity` (CA convention) seeds the spring, e.g. from a gesture release;
    /// otherwise an in-flight morph's momentum is carried over.
    public func morph(to state: IslandState, token: SpringToken, velocity: Double? = nil, reduceMotion: Bool = false) {
        let spec = specs[state]!
        let path = paths[state]!
        if reduceMotion {
            crossfade(to: spec, path: path)
            return
        }
        if isMoving, velocity == nil {
            // Retarget: defer the commit to the next frame boundary; momentum is carried over then.
            pendingRetarget = (spec, path, token)
            startLink()
        } else {
            pendingRetarget = nil
            startSpring(to: spec, path: path, token: token, velocity: velocity)
        }
    }

    /// Direct manipulation: show `spec` immediately, no animation (1:1 tracking).
    public func track(_ spec: IslandShapeSpec) {
        cancelFlight()
        restingSpec = spec
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(spec, path: IslandPathBuilder.path(for: spec, centerX: centerX))
        CATransaction.commit()
    }

    /// `velocity == nil` carries the in-flight momentum over (projected onto the new direction).
    private func startSpring(to target: IslandShapeSpec, path targetPath: CGPath, token: SpringToken, velocity seed: Double?) {
        let now = CACurrentMediaTime()
        let from = currentSpec
        let v0: Double
        if let seed {
            v0 = seed
        } else {
            let d = target - from
            let dd = d.dot(d)
            let projected = dd > 0.25 ? Double(currentVelocity.dot(d) / dd) : 0
            v0 = projected.isFinite ? max(-20, min(20, projected)) : 0
        }

        let distance = target - from
        guard distance.dot(distance) > 0.01 || abs(target.cornerRadius - from.cornerRadius) > 0.01 else {
            cancelFlight()
            restingSpec = target
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            apply(target, path: targetPath)
            CATransaction.commit()
            return
        }

        let fromPath = IslandPathBuilder.path(for: from, centerX: centerX)
        let solver = SpringSolver(token: token, initialVelocity: v0)
        let probe = springAnimation("path", from: fromPath, to: targetPath, token: token, velocity: v0, begin: now)
        let duration = probe.settlingDuration
        flight = Flight(from: from, to: target, solver: solver, begin: now, duration: duration)
        restingSpec = target

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = targetPath
        shape.add(probe, forKey: "morph")
        for f in followers {
            f.path = targetPath
            f.add(springAnimation("path", from: fromPath, to: targetPath, token: token, velocity: v0, begin: now), forKey: "morph")
        }
        let (fb, fp) = bodyGeometry(from)
        let (tb, tp) = bodyGeometry(target)
        body.bounds = tb
        body.position = tp
        body.add(springAnimation("bounds", from: NSValue(rect: fb), to: NSValue(rect: tb), token: token, velocity: v0, begin: now), forKey: "morph.bounds")
        body.add(springAnimation("position", from: NSValue(point: fp), to: NSValue(point: tp), token: token, velocity: v0, begin: now), forKey: "morph.position")
        CATransaction.commit()
    }

    // MARK: - Hover lift

    public private(set) var isLifted = false

    /// The pointer arrived: swell the whole island (shape, ears, bubbles) about the top centre, at
    /// once and springy, so the island answers before hover intent decides to open it. Released
    /// with a calmer spring. A `sublayerTransform` animation: composited by the render server.
    public func setLift(_ on: Bool, reduceMotion: Bool) {
        guard on != isLifted else { return }
        isLifted = on
        let s = on ? MotionTokens.hoverLiftScale : 1
        // Scale about (centerX, top). Sublayers are laid out y-down (top = 0), and a layer's
        // (sub)transform is applied about its anchor point, which for this view-backed layer is
        // not its centre. Assuming the centre pushed the island ~26pt right as it lifted
        // (measured frame by frame); use the real anchor.
        let pivot = CGPoint(x: centerX, y: 0)
        let anchor = CGPoint(x: root.anchorPoint.x * root.bounds.width, y: root.anchorPoint.y * root.bounds.height)
        let m = CATransform3DMakeAffineTransform(PivotScale.transform(scale: s, about: pivot, anchor: anchor))
        let target = on ? m : CATransform3DIdentity
        let from = root.presentation()?.sublayerTransform ?? root.sublayerTransform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.sublayerTransform = target
        if !reduceMotion {
            let a = springAnimation("sublayerTransform", from: NSValue(caTransform3D: from), to: NSValue(caTransform3D: target),
                                    token: on ? MotionTokens.hoverLift : MotionTokens.hoverRest, velocity: 0, begin: CACurrentMediaTime())
            root.add(a, forKey: "lift")
        } else {
            root.removeAnimation(forKey: "lift")
        }
        CATransaction.commit()
    }

    private func springAnimation(_ key: String, from: Any, to: Any, token: SpringToken, velocity: Double, begin: CFTimeInterval) -> CASpringAnimation {
        let a = CASpringAnimation(keyPath: key)
        a.mass = token.mass
        a.stiffness = token.stiffness
        a.damping = token.damping
        a.initialVelocity = velocity
        a.fromValue = from
        a.toValue = to
        // Explicit begin time keeps the render server and our analytic model on the same clock.
        a.beginTime = begin
        a.fillMode = .backwards
        a.duration = max(a.settlingDuration, token.settlingDuration())
        return a
    }

    /// Reduce Motion (§8): a 150 ms crossfade instead of a morph. The larger of the two shapes
    /// always stays fully opaque and only the difference fades, so the island never looks grey.
    /// Growing: the new shape fades in on top. Shrinking: the old shape fades out on top of the new.
    private func crossfade(to spec: IslandShapeSpec, path: CGPath) {
        let old = currentSpec
        let oldPath = IslandPathBuilder.path(for: old, centerX: centerX)
        cancelFlight()
        restingSpec = spec
        let growing = spec.height * spec.bodyWidth >= old.height * old.bodyWidth
        let startOpacity = fadeShape.presentation()?.opacity ?? fadeShape.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.duration = 0.15
        fade.timingFunction = ContentMotion.easeOut
        if growing {
            shape.path = oldPath
            fadeShape.path = path
            fade.fromValue = startOpacity > 0 && startOpacity < 1 ? startOpacity : 0
            fade.toValue = 1
            fadeShape.opacity = 1
            // Body (content clip) grows at once; content itself fades in after the shape.
            let (b, p) = bodyGeometry(spec)
            body.bounds = b
            body.position = p
        } else {
            shape.path = path
            fadeShape.path = oldPath
            fade.fromValue = 1
            fade.toValue = 0
            fadeShape.opacity = 0
        }
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.restingSpec == spec else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.shape.path = path
                self.fadeShape.opacity = 0
                // Shrinking: the clip follows only after the content has faded out.
                let (b, p) = self.bodyGeometry(spec)
                self.body.bounds = b
                self.body.position = p
                CATransaction.commit()
            }
        }
        fadeShape.add(fade, forKey: "fade")
        for f in followers { f.path = path }
        CATransaction.commit()
    }

    private func cancelFlight() {
        flight = nil
        pendingRetarget = nil
        link?.isPaused = true
        shape.removeAllAnimations()
        for f in followers { f.removeAnimation(forKey: "morph") }
        body.removeAnimation(forKey: "morph.bounds")
        body.removeAnimation(forKey: "morph.position")
    }

    private func apply(_ spec: IslandShapeSpec, path: CGPath) {
        shape.path = path
        for f in followers { f.path = path }
        let (b, p) = bodyGeometry(spec)
        body.bounds = b
        body.position = p
    }

    private func bodyGeometry(_ s: IslandShapeSpec) -> (CGRect, CGPoint) {
        // Bounds are centred on x = 0 so content placed relative to the island's centre stays
        // centred while the width springs.
        let w = max(0, s.bodyWidth)
        return (CGRect(x: -w / 2, y: 0, width: w, height: max(0, s.height)), CGPoint(x: centerX, y: 0))
    }

    // MARK: - Display link (only runs between a retarget request and the next frame)

    private func startLink() {
        if link == nil {
            let l = displayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        link?.isPaused = false
    }

    @objc private func tick(_ l: CADisplayLink) {
        l.isPaused = true
        guard let r = pendingRetarget else { return }
        pendingRetarget = nil
        startSpring(to: r.spec, path: r.path, token: r.token, velocity: nil)
    }

    // MARK: - Compact content and bubbles

    /// `delay`: hold the ears back (collapsing from the open panel, they appear once the shape
    /// is back at the notch, not while it's still shrinking past them).
    public func setCompactContent(_ activity: Activity?, visible: Bool, delay: CFTimeInterval = 0) {
        compact.set(activity: activity, scale: backingScale)
        layoutCompact()
        compact.setVisible(visible && activity != nil, delay: delay)
    }

    /// Horizontal 1:1 offset while a swipe is tracking (rubber-banded by the caller).
    public func setCompactOffset(_ x: CGFloat, animated: Bool, token: SpringToken = MotionTokens.islandFling, velocity: Double = 0) {
        let from = compact.presentation()?.transform ?? compact.transform
        let to = CATransform3DMakeTranslation(x, 0, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        compact.transform = to
        if animated {
            let a = springAnimation("transform", from: NSValue(caTransform3D: from), to: NSValue(caTransform3D: to), token: token, velocity: velocity, begin: CACurrentMediaTime())
            compact.add(a, forKey: "offset")
        } else {
            compact.removeAnimation(forKey: "offset")
        }
        CATransaction.commit()
    }

    private func layoutCompact(spring: ((CGPoint, CGPoint) -> CAAnimation)? = nil) {
        let w = layout.compactWidth
        let h = layout.notch.height
        compact.anchorPoint = CGPoint(x: 0.5, y: 0)
        compact.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        compact.position = .zero
        compact.layout(width: w, height: h, earWidth: layout.compactEar, onNotch: layout.notch.kind == .notch, spring: spring)
    }

    public func setBubbles(_ activities: [Activity], visible: Bool, delay: CFTimeInterval = 0) {
        let wanted = visible ? Array(activities.prefix(2)) : []
        let ids = Set(wanted.map(\.id))
        for (id, b) in bubbles where !ids.contains(id) {
            bubbles[id] = nil
            b.exit()
        }
        for (i, a) in wanted.enumerated() {
            let b = bubbles[a.id] ?? {
                let n = BubbleLayer(diameter: layout.bubbleDiameter)
                root.addSublayer(n)
                bubbles[a.id] = n
                n.position = layout.bubbleCenter(index: i, centerX: centerX)
                n.enter(delay: delay)
                return n
            }()
            b.set(activity: a, scale: backingScale)
            b.move(to: layout.bubbleCenter(index: i, centerX: centerX))
        }
    }

    private func layoutBubbles(animated: Bool) {
        for b in bubbles.values { b.removeFromSuperlayer() }
        bubbles.removeAll()
    }

    // MARK: - Material (Glass, Blur)

    private var followers: [CAShapeLayer] { [materialMask, rim] + (outline.map { [$0] } ?? []) }

    /// The style, and whether the panel is open (the blur only shows while it is).
    /// Returns whether the blur view behind should be visible.
    @discardableResult
    public func setMaterial(_ m: IslandMaterial, open: Bool, animated: Bool) -> Bool {
        let changed = m != material || open != materialOpen
        material = m
        materialOpen = open
        guard changed else { return m.usesBlur && open }
        let on = m.usesBlur && open
        // The camera band is always solid; below it, the style's fade (all black while closed).
        let fade = (on ? m : .black).tintStops.map { CGColor(gray: 0, alpha: $0.alpha) }
        let colors = [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1)] + fade
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.mask = m.usesBlur ? tintMask : nil
        tintMask.locations = tintLocations()
        if animated {
            let from = tintMask.presentation()?.colors ?? tintMask.colors
            let a = CABasicAnimation(keyPath: "colors")
            a.fromValue = from
            a.toValue = colors
            a.duration = on ? 0.28 : 0.16
            a.timingFunction = ContentMotion.easeOut
            tintMask.add(a, forKey: "tint")
            let r = CABasicAnimation(keyPath: "opacity")
            r.fromValue = rim.presentation()?.opacity ?? rim.opacity
            r.toValue = on ? Float(m.rimOpacity) : 0
            r.duration = a.duration
            rim.add(r, forKey: "rim")
        }
        tintMask.colors = colors
        rim.opacity = on ? Float(m.rimOpacity) : 0
        CATransaction.commit()
        return on
    }

    /// Solid black down to the bottom of the camera band, then the style's stops spread over the
    /// open panel (y-down: 0 is the top of the screen).
    private func tintLocations() -> [NSNumber] {
        let h = max(1, root.bounds.height)
        let band = layout.notch.height / h
        let start = min(1, band + 0.02)
        let bottom = min(1, max(start + 0.01, layout.spec(for: .expanded).height / h))
        return [0, NSNumber(value: band)] + material.tintStops.map { NSNumber(value: start + $0.position * (bottom - start)) }
    }

    private func layoutMaterial() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintMask.frame = root.bounds
        tintMask.startPoint = CGPoint(x: 0.5, y: 0)
        tintMask.endPoint = CGPoint(x: 0.5, y: 1)
        tintMask.locations = tintLocations()
        // The blur view's layer is y-up; paths are y-down, so the mask is flipped about its centre.
        materialMask.bounds = CGRect(origin: .zero, size: root.bounds.size)
        materialMask.position = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
        materialMask.transform = CATransform3DMakeScale(1, -1, 1)
        CATransaction.commit()
    }

    // MARK: - Debug

    public var showsOutline: Bool {
        get { outline != nil }
        set {
            if newValue, outline == nil {
                let o = CAShapeLayer()
                o.frame = root.bounds
                o.actions = Self.noActions
                o.fillColor = nil
                o.strokeColor = CGColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)
                o.lineWidth = 1
                o.path = shape.path
                root.addSublayer(o)
                outline = o
            } else if !newValue {
                outline?.removeFromSuperlayer()
                outline = nil
            }
        }
    }

    private func applyScale() {
        for l in [root, shape, fadeShape, body, rim, materialMask, tintMask] { l.contentsScale = backingScale }
        outline?.contentsScale = backingScale
    }

    static var noActions: [String: CAAction] { layerNoActions() }
}

extension IslandShapeSpec {
    static let zero = IslandShapeSpec(bodyWidth: 0, height: 0, cornerRadius: 0, shoulderRadius: 0)
}
