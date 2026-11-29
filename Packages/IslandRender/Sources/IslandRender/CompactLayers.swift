import AppKit
import IslandCore
import IslandUI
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
    static func set(_ layer: CALayer, visible: Bool, scale: Bool = true, delay: CFTimeInterval = 0) {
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
            a.beginTime = CACurrentMediaTime() + enterDelay + delay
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
    static var accent: NSColor { ZenithPreferences.shared.accentTint.map(color) ?? .controlAccentColor }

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
    private var earWidth: CGFloat = IslandLayout.compactEarWidth
    private var onNotch = true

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
            trailingText.foregroundColor = activity?.tint.map { SymbolImage.color($0).cgColor } ?? CGColor(gray: 1, alpha: 1)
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
            trailingIcon.contents = activity?.trailingSymbol.flatMap { SymbolImage.make($0, pointSize: 13, scale: scale, color: activity?.tint.map(SymbolImage.color) ?? .white) }
        }
        CATransaction.commit()
        if size != .zero { layout(width: size.width, height: size.height, earWidth: earWidth, onNotch: onNotch) }
    }

    /// `earWidth`: each ear's width; `onNotch`: the ears flank a camera (else they split a pill).
    /// `spring`: move the glyph, text and bars to their new places with the shape's own spring
    /// (an ear resize), instead of snapping while the outline is still on its way.
    func layout(width: CGFloat, height: CGFloat, earWidth: CGFloat, onNotch: Bool, spring: ((CGPoint, CGPoint) -> CAAnimation)? = nil) {
        let moving: [CALayer] = [leading, trailingIcon, trailingText, bars]
        let before = spring == nil ? [] : moving.map { ($0.presentation() ?? $0).position }
        // This layer is centred on the island, so a wider bounds shifts its local x by half the change.
        let shift = (width - size.width) / 2
        defer {
            if let spring {
                for (l, old) in zip(moving, before) {
                    let from = CGPoint(x: old.x + shift, y: old.y)
                    if abs(from.x - l.position.x) > 0.25 { l.add(spring(from, l.position), forKey: "earMove") }
                }
            }
        }
        size = CGSize(width: width, height: height)
        self.earWidth = earWidth
        self.onNotch = onNotch
        let icon: CGFloat = 18
        let ear = earWidth
        // Glyphs centre in their ear. On a pill the ears sit just inside its rounded ends.
        let inset: CGFloat = onNotch ? 0 : 6
        leading.frame = CGRect(x: inset + (ear - icon) / 2, y: (height - icon) / 2, width: icon, height: icon)
        trailingIcon.frame = CGRect(x: width - inset - ear + (ear - icon) / 2, y: (height - icon) / 2, width: icon, height: icon)
        let art: CGFloat = 20
        if leading.masksToBounds {
            leading.frame = CGRect(x: inset + (ear - art) / 2, y: (height - art) / 2, width: art, height: art)
        }
        bars.frame = CGRect(x: width - inset - ear + (ear - 19) / 2, y: (height - 16) / 2, width: 19, height: 16)
        bars.layoutBars()
        // Text keeps clear of the camera on the inside and the rounded corner on the outside
        // (the ear was sized for it, so it's centred in what's left).
        let textHeight = ceil(Self.font.ascender - Self.font.descender) + 1
        let inner = onNotch ? IslandLayout.earInnerPad : 0
        let outer = onNotch ? IslandLayout.earOuterPad : 0
        let x = width - inset - ear + inner
        trailingText.frame = CGRect(x: x, y: (height - textHeight) / 2, width: max(0, width - inset - outer - x), height: textHeight)
    }

    /// The width the compact ear text needs. Digits are measured as zeros (they're monospaced) and
    /// countdowns at least as "00:00", so the island doesn't change width every tick or at 9:59.
    static func textWidth(_ text: String) -> CGFloat {
        var t = String(text.map { $0.isNumber ? "0" : $0 })
        if t.contains(":"), t.count < 5 { t = "00:00" }
        if t.hasSuffix("%"), t.count < 3 { t = "00%" }
        return ceil((t as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Hidden ears stop the bars, so nothing animates (or makes the window server redraw) at rest.
    @MainActor
    func setVisible(_ visible: Bool, delay: CFTimeInterval = 0) {
        wantsVisible = visible
        if let c = bars.sublayers?.first?.backgroundColor { bars.set(color: c, playing: barsPlaying && visible) }
        ContentMotion.set(self, visible: visible, delay: delay)
    }
    private var wantsVisible = false
    private var shownArtworkID: String?
    private var barsPlaying = false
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
    func enter(delay: CFTimeInterval = 0) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let begin = CACurrentMediaTime() + delay
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let o = CABasicAnimation(keyPath: "opacity")
            o.fromValue = 0; o.toValue = 1; o.duration = 0.15
            o.beginTime = begin; o.fillMode = .backwards
            add(o, forKey: "enter.opacity")
            return
        }
        let a = CASpringAnimation(keyPath: "transform.scale")
        let t = MotionTokens.islandPeek
        a.mass = t.mass; a.stiffness = t.stiffness; a.damping = t.damping
        a.fromValue = 0.6; a.toValue = 1
        a.duration = a.settlingDuration
        a.beginTime = begin; a.fillMode = .backwards
        add(a, forKey: "enter.scale")
        let o = CABasicAnimation(keyPath: "opacity")
        o.fromValue = 0; o.toValue = 1
        o.beginTime = begin; o.fillMode = .backwards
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
