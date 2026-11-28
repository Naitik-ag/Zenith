import AppKit
import IslandCore
import QuartzCore

/// Motion for content inside the island (PLAN.md §8): enter 220 ms ease-out-strong, 40 ms after the
/// shape starts; exit 120 ms ease-out, all at once. Opacity and scale only, both composited by the
/// render server. (The 3pt → 0 blur from §8 is left out: a layer blur filter would make the app
/// render content every frame.)
@MainActor
enum ContentMotion {
    static let enterDuration: CFTimeInterval = 0.22
    static let enterDelay: CFTimeInterval = 0.04
    static let exitDuration: CFTimeInterval = 0.12
    static let easeOutStrong = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
    static let easeOut = CAMediaTimingFunction(name: .easeOut)

    /// Fades a layer in (and scales 0.96 → 1) or out. Model values are set; the animation is visual.
    @MainActor
    static func set(_ layer: CALayer, visible: Bool, scale: Bool = true) {
        let target: Float = visible ? 1 : 0
        guard layer.opacity != target || layer.animation(forKey: "content.opacity") != nil else { return }
        let from = layer.presentation()?.opacity ?? layer.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = target
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = from
        a.toValue = target
        if visible {
            a.beginTime = CACurrentMediaTime() + enterDelay
            a.fillMode = .backwards
            a.duration = enterDuration
            a.timingFunction = easeOutStrong
        } else {
            a.duration = exitDuration
            a.timingFunction = easeOut
        }
        layer.add(a, forKey: "content.opacity")
        if visible, scale {
            let s = CABasicAnimation(keyPath: "transform.scale")
            s.fromValue = 0.96
            s.toValue = 1
            s.beginTime = a.beginTime
            s.fillMode = .backwards
            s.duration = enterDuration
            s.timingFunction = easeOutStrong
            s.isAdditive = false
            layer.add(s, forKey: "content.scale")
        }
        CATransaction.commit()
    }
}

/// Renders an SF Symbol to a white template image for a CALayer (no SwiftUI on the compact path).
@MainActor
enum SymbolImage {
    private static var cache: [String: CGImage] = [:]

    /// The default accent (§5.3); activities override it with their own tint (album art, battery…).
    static var accent: NSColor { .controlAccentColor }

    static func color(_ t: ActivityTint) -> NSColor { NSColor(srgbRed: t.red, green: t.green, blue: t.blue, alpha: 1) }

    static func make(_ name: String, pointSize: CGFloat, weight: NSFont.Weight = .semibold, scale: CGFloat, color: NSColor = .white) -> CGImage? {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let key = "\(name)|\(pointSize)|\(weight.rawValue)|\(scale)|\(rgb.redComponent),\(rgb.greenComponent),\(rgb.blueComponent)"
        if let c = cache[key] { return c }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(.init(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
        var rect = CGRect(origin: .zero, size: img.size)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(rect.width * scale)), pixelsHigh: Int(ceil(rect.height * scale)),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep else { return nil }
        rep.size = rect.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
        rect = .zero
        let cg = rep.cgImage
        if cache.count > 64 { cache.removeAll() }
        cache[key] = cg
        return cg
    }
}

/// The compact "ears": the primary activity's glyph left of the camera and its status (text or
/// symbol) to the right. On a pill (no camera) both sit inside the pill.
final class CompactContentLayer: CALayer {
    private let leading = CALayer()
    private let trailingIcon = CALayer()
    private let trailingText = CATextLayer()
    private let bars = BarsLayer()
    private var size = CGSize.zero
    private var earWidth: CGFloat?

    nonisolated(unsafe) static let font: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let digits = rounded.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: digits, size: 13) ?? base
    }()

    override init() {
        super.init()
        actions = layerNoActions()
        opacity = 0
        for l in [leading, trailingIcon] {
            l.actions = layerNoActions()
            l.contentsGravity = .resizeAspect
        }
        trailingText.actions = layerNoActions()
        trailingText.font = Self.font
        trailingText.fontSize = 13
        trailingText.foregroundColor = CGColor(gray: 1, alpha: 1)
        trailingText.alignmentMode = .center
        trailingText.truncationMode = .end
        leading.cornerCurve = .continuous
        addSublayer(leading)
        addSublayer(trailingIcon)
        addSublayer(trailingText)
        addSublayer(bars)
    }

    override init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @MainActor
    func set(activity: Activity?, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [leading, trailingIcon, trailingText] as [CALayer] { l.contentsScale = scale }
        let tint = activity?.tint.map(SymbolImage.color) ?? SymbolImage.accent
        if let art = activity?.artwork {
            if art.id != shownArtworkID, shownArtworkID != nil {
                // New track: a 200 ms crossfade instead of a hard cut.
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.2
                leading.add(fade, forKey: "artwork")
            }
            shownArtworkID = art.id
            leading.contents = art.image
            leading.contentsGravity = .resizeAspectFill
            leading.cornerRadius = 5
            leading.masksToBounds = true
        } else {
            shownArtworkID = nil
            leading.contents = activity.flatMap { SymbolImage.make($0.symbol, pointSize: 13, scale: scale, color: tint) }
            leading.contentsGravity = .resizeAspect
            leading.cornerRadius = 0
            leading.masksToBounds = false
        }
        if let media = activity?.media {
            bars.isHidden = false
            barsPlaying = media.isPlaying
            bars.set(color: tint.cgColor, playing: media.isPlaying && wantsVisible)
            trailingText.isHidden = true
            trailingIcon.isHidden = true
        } else if let text = activity?.trailingText {
            bars.isHidden = true
            barsPlaying = false
            bars.set(color: tint.cgColor, playing: false)
            trailingText.string = text
            trailingText.isHidden = false
            trailingIcon.isHidden = true
        } else {
            bars.isHidden = true
            barsPlaying = false
            bars.set(color: tint.cgColor, playing: false)
            trailingText.isHidden = true
            trailingIcon.isHidden = activity?.trailingSymbol == nil
            trailingIcon.contents = activity?.trailingSymbol.flatMap { SymbolImage.make($0, pointSize: 13, scale: scale) }
        }
        CATransaction.commit()
        if size != .zero { layout(width: size.width, height: size.height, earWidth: earWidth) }
    }

    func layout(width: CGFloat, height: CGFloat, earWidth: CGFloat?) {
        size = CGSize(width: width, height: height)
        self.earWidth = earWidth
        let icon: CGFloat = 18
        let ear = earWidth ?? min(44, width / 3)
        // Ears: centre the glyphs in the 40pt strips either side of the camera (or inside the pill).
        let inset: CGFloat = earWidth == nil ? 10 : 2
        leading.frame = CGRect(x: inset + (ear - icon) / 2, y: (height - icon) / 2, width: icon, height: icon)
        trailingIcon.frame = CGRect(x: width - inset - ear + (ear - icon) / 2, y: (height - icon) / 2, width: icon, height: icon)
        let art: CGFloat = 20
        if leading.masksToBounds {
            leading.frame = CGRect(x: inset + (ear - art) / 2, y: (height - art) / 2, width: art, height: art)
        }
        bars.frame = CGRect(x: width - inset - ear + (ear - 19) / 2, y: (height - 16) / 2, width: 19, height: 16)
        bars.layoutBars()
        let textHeight = ceil(Self.font.ascender - Self.font.descender) + 1
        trailingText.frame = CGRect(x: width - inset - ear - 2, y: (height - textHeight) / 2, width: ear + 4, height: textHeight)
    }

    /// Hidden ears stop the bars, so nothing animates (or makes the window server redraw) at rest.
    @MainActor
    func setVisible(_ visible: Bool) {
        wantsVisible = visible
        if let c = bars.sublayers?.first?.backgroundColor { bars.set(color: c, playing: barsPlaying && visible) }
        ContentMotion.set(self, visible: visible)
    }
    private var wantsVisible = false
    private var shownArtworkID: String?
    private var barsPlaying = false
}

/// Four "now playing" bars. While playing, each bar runs a repeating scale animation in the render
/// server (different periods, so they never visibly sync), costing the app nothing per frame.
/// Paused or Reduce Motion: the bars rest at fixed heights.
final class BarsLayer: CALayer {
    private var barLayers: [CALayer] = []
    // Same tables as IslandUI's `BarMotion`, so the ears and the peek bars move alike.
    private static let keyframes: [[Double]] = [
        [0.35, 0.9, 0.5, 1.0, 0.45, 0.8, 0.3, 0.7, 0.35],
        [0.6, 0.3, 1.0, 0.55, 0.85, 0.4, 0.95, 0.5, 0.6],
        [0.45, 1.0, 0.65, 0.3, 0.9, 0.6, 0.4, 0.85, 0.45],
        [0.3, 0.7, 0.4, 0.95, 0.35, 0.75, 1.0, 0.5, 0.3],
    ]
    private static let durations: [CFTimeInterval] = [1.45, 1.7, 1.3, 1.6]
    private static let rest: CGFloat = 0.3

    override init() {
        super.init()
        actions = layerNoActions()
        for _ in 0..<4 {
            let b = CALayer()
            b.actions = layerNoActions()
            b.cornerRadius = 1.5
            b.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            addSublayer(b)
            barLayers.append(b)
        }
    }

    override init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func layoutBars() {
        let w: CGFloat = 3, gap: CGFloat = (bounds.width - 4 * w) / 3
        for (i, b) in barLayers.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
            b.position = CGPoint(x: w / 2 + CGFloat(i) * (w + gap), y: bounds.height / 2)
        }
    }

    @MainActor
    func set(color: CGColor, playing: Bool) {
        for b in barLayers { b.backgroundColor = color }
        let animate = playing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animating = barLayers.first?.animation(forKey: "bounce") != nil
        guard animate != animating else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, b) in barLayers.enumerated() {
            if animate {
                b.removeAnimation(forKey: "rest")
                b.transform = CATransform3DIdentity
                let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
                a.values = Self.keyframes[i]
                a.calculationMode = .cubic
                a.duration = Self.durations[i]
                a.repeatCount = .infinity
                a.beginTime = CACurrentMediaTime() - Double(i) * 0.23
                b.add(a, forKey: "bounce")
            } else {
                // Pause: settle every bar low and even over 200 ms (ease-out-strong), from where it is now.
                let from = (b.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat) ?? Self.rest
                b.removeAnimation(forKey: "bounce")
                b.transform = CATransform3DMakeScale(1, Self.rest, 1)
                let s = CABasicAnimation(keyPath: "transform.scale.y")
                s.fromValue = from; s.toValue = Self.rest
                s.duration = 0.2
                s.timingFunction = ContentMotion.easeOutStrong
                b.add(s, forKey: "rest")
            }
        }
        let targetOpacity: Float = animate || !playing ? (playing ? 1 : 0.5) : 1
        let fromOpacity = presentation()?.opacity ?? opacity
        opacity = targetOpacity
        let o = CABasicAnimation(keyPath: "opacity")
        o.fromValue = fromOpacity; o.toValue = targetOpacity; o.duration = 0.2
        add(o, forKey: "pauseFade")
        CATransaction.commit()
    }
}

/// A side bubble: a small black circle beside the island with the activity's glyph.
final class BubbleLayer: CAShapeLayer {
    private let icon = CALayer()
    private let diameter: CGFloat

    init(diameter: CGFloat) {
        self.diameter = diameter
        super.init()
        actions = layerNoActions()
        bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        path = CGPath(ellipseIn: bounds.insetBy(dx: 0.5, dy: 0.5), transform: nil)
        fillColor = CGColor(gray: 0, alpha: 1)
        // A hairline ring so a bubble reads as part of the island, not as a menu-bar status item.
        strokeColor = CGColor(gray: 1, alpha: 0.12)
        lineWidth = 1
        icon.actions = layerNoActions()
        icon.contentsGravity = .resizeAspect
        let s = diameter * 0.5
        icon.frame = CGRect(x: (diameter - s) / 2, y: (diameter - s) / 2, width: s, height: s)
        addSublayer(icon)
    }

    override init(layer: Any) {
        diameter = (layer as? BubbleLayer)?.diameter ?? 0
        super.init(layer: layer)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @MainActor
    func set(activity: Activity, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentsScale = scale
        icon.contentsScale = scale
        icon.contents = SymbolImage.make(activity.symbol, pointSize: 11, scale: scale, color: activity.tint.map(SymbolImage.color) ?? SymbolImage.accent)
        CATransaction.commit()
    }

    /// Springs in from 0.6 (nothing scales from 0, §8); with Reduce Motion, a 150 ms fade.
    @MainActor
    func enter() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let o = CABasicAnimation(keyPath: "opacity")
            o.fromValue = 0; o.toValue = 1; o.duration = 0.15
            add(o, forKey: "enter.opacity")
            return
        }
        let a = CASpringAnimation(keyPath: "transform.scale")
        let t = MotionTokens.islandPeek
        a.mass = t.mass; a.stiffness = t.stiffness; a.damping = t.damping
        a.fromValue = 0.6; a.toValue = 1
        a.duration = a.settlingDuration
        add(a, forKey: "enter.scale")
        let o = CABasicAnimation(keyPath: "opacity")
        o.fromValue = 0; o.toValue = 1
        o.duration = ContentMotion.enterDuration
        o.timingFunction = ContentMotion.easeOutStrong
        add(o, forKey: "enter.opacity")
    }

    @MainActor
    func exit() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { self?.removeFromSuperlayer() } }
        opacity = 0
        let o = CABasicAnimation(keyPath: "opacity")
        o.fromValue = 1; o.toValue = 0
        o.duration = ContentMotion.exitDuration
        o.timingFunction = ContentMotion.easeOut
        add(o, forKey: "exit")
        CATransaction.commit()
    }

    @MainActor
    func move(to p: CGPoint) {
        guard position != p else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let from = presentation()?.position ?? position
        position = p
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { CATransaction.commit(); return }
        let a = CASpringAnimation(keyPath: "position")
        let t = MotionTokens.islandPeek
        a.mass = t.mass; a.stiffness = t.stiffness; a.damping = t.damping
        a.fromValue = NSValue(point: from); a.toValue = NSValue(point: p)
        a.duration = a.settlingDuration
        add(a, forKey: "move")
        CATransaction.commit()
    }
}

/// Layer actions that disable implicit animations (every animation in the island is explicit).
func layerNoActions() -> [String: CAAction] {
    [
        "path": NSNull(), "bounds": NSNull(), "position": NSNull(), "contents": NSNull(), "hidden": NSNull(),
        "sublayers": NSNull(), "opacity": NSNull(), "transform": NSNull(), "string": NSNull(), "frame": NSNull(),
        "cornerRadius": NSNull(),
    ]
}
