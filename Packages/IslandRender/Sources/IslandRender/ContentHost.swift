import AppKit
import CoreImage
import IslandCore
import IslandUI
import SwiftUI

/// Hosts the SwiftUI Peek/Expanded content in the stage, clipped to the island's body with a mask
/// that springs in lock-step with the shape. The hosting view only exists while content is shown,
/// and is torn down 30 s after the island returns to rest (PLAN.md §6.3), so idle memory stays low.
@MainActor
final class ContentHost {
    let model = IslandContentModel()
    private weak var container: NSView?
    private var host: NSHostingView<IslandContentView>?
    private var mask: CALayer?
    private var metrics: IslandContentMetrics
    private var frameInStage: CGRect
    private var teardown: Task<Void, Never>?
    static let teardownDelay: Duration = .seconds(30)

    init(container: NSView, layout: IslandLayout) {
        self.container = container
        (metrics, frameInStage) = Self.geometry(for: layout)
    }

    func update(layout: IslandLayout) {
        (metrics, frameInStage) = Self.geometry(for: layout)
        destroy()
    }

    /// The panel was resized for new content: new metrics, same hosting view (no teardown).
    func setPanel(layout: IslandLayout) {
        (metrics, frameInStage) = Self.geometry(for: layout)
        host?.rootView = IslandContentView(model: model, metrics: metrics)
    }

    /// Spring the content mask to a resized panel while it's open.
    func resize(to spec: IslandShapeSpec, token: SpringToken, reduceMotion: Bool) {
        animateMask(to: spec, token: token, velocity: 0, reduceMotion: reduceMotion)
    }

    /// Sideways offset while a swipe-to-skip tracks (render-server transform on the content only).
    func nudge(_ x: CGFloat, animated: Bool) {
        guard let layer = host?.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let from = layer.presentation()?.value(forKeyPath: "sublayerTransform.translation.x") as? CGFloat ?? 0
        layer.setValue(x, forKeyPath: "sublayerTransform.translation.x")
        if animated {
            let t = MotionTokens.islandFling
            let a = CASpringAnimation(keyPath: "sublayerTransform.translation.x")
            a.mass = t.mass; a.stiffness = t.stiffness; a.damping = t.damping
            a.fromValue = from; a.toValue = x
            a.duration = a.settlingDuration
            layer.add(a, forKey: "nudge")
        }
        CATransaction.commit()
    }

    private static func geometry(for layout: IslandLayout) -> (IslandContentMetrics, CGRect) {
        let e = layout.spec(for: .expanded)
        let maxSpec = layout.maxExpandedSpec
        let p = layout.spec(for: .peek)
        let m = IslandContentMetrics(
            notchHeight: layout.notch.height, notchWidth: layout.notch.kind == .notch ? layout.notch.width : 0,
            peekSize: CGSize(width: p.bodyWidth, height: p.height),
            expandedSize: CGSize(width: e.bodyWidth, height: e.height)
        )
        let cx = layout.stageSize.width / 2
        // Stage view is flipped (y-down), so y = 0 is the top of the screen. The host spans the largest
        // panel; content is laid out top-centre inside it at the current panel size.
        return (m, CGRect(x: cx - maxSpec.bodyWidth / 2, y: 0, width: maxSpec.bodyWidth, height: maxSpec.height))
    }

    /// Show `mode`, fading content in 40 ms after the shape starts (content.enter, §8).
    func show(_ mode: IslandContentModel.Mode, shape spec: IslandShapeSpec, token: SpringToken, velocity: Double, reduceMotion: Bool) {
        teardown?.cancel()
        teardown = nil
        let h = ensureHost()
        model.mode = mode
        h.isHidden = false
        animateMask(to: spec, token: token, velocity: velocity, reduceMotion: reduceMotion)
        if let layer = h.layer { fade(layer, in: true, reduceMotion: reduceMotion) }
    }

    /// Fade out quickly (content.exit) and schedule the hosting view's teardown.
    func hide(shape spec: IslandShapeSpec, token: SpringToken, reduceMotion: Bool) {
        guard let h = host else { return }
        animateMask(to: spec, token: token, velocity: 0, reduceMotion: reduceMotion)
        if let layer = h.layer { fade(layer, in: false, reduceMotion: reduceMotion) }
        teardown?.cancel()
        teardown = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.teardownDelay)
            guard let self, !Task.isCancelled else { return }
            self.destroy()
        }
    }

    var isShowing: Bool { host.map { !$0.isHidden && ($0.layer?.opacity ?? 0) > 0 } ?? false }

    private func ensureHost() -> NSHostingView<IslandContentView> {
        if let host { return host }
        let h = NSHostingView(rootView: IslandContentView(model: model, metrics: metrics))
        h.sizingOptions = []
        h.frame = frameInStage
        h.wantsLayer = true
        h.layerUsesCoreImageFilters = true // the entrance blur
        let m = CALayer()
        m.backgroundColor = CGColor(gray: 0, alpha: 1)
        m.cornerCurve = .continuous
        m.actions = IslandSurfaceView.noActions
        m.anchorPoint = CGPoint(x: 0.5, y: 0)
        m.bounds = .zero
        h.layer?.mask = m
        h.layer?.opacity = 0
        container?.addSubview(h)
        host = h
        mask = m
        return h
    }

    private func destroy() {
        teardown?.cancel()
        teardown = nil
        host?.removeFromSuperview()
        host = nil
        mask = nil
        model.mode = .hidden
    }

    /// The mask is a rounded rect matching the body (content lives below the camera line, where the
    /// silhouette is a plain continuous-corner rectangle).
    private func animateMask(to spec: IslandShapeSpec, token: SpringToken, velocity: Double, reduceMotion: Bool) {
        guard let mask, let host else { return }
        let flipped = host.layer?.contentsAreFlipped() ?? true
        let targetBounds = CGRect(x: 0, y: 0, width: max(0, spec.bodyWidth), height: max(0, spec.height))
        // Mask coordinates are the host layer's own space; the island is centred in it.
        let targetPos = CGPoint(x: frameInStage.width / 2, y: flipped ? 0 : frameInStage.height)
        mask.anchorPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
        let radius = IslandPathBuilder.clamped(spec).cornerRadius
        let fromBounds = mask.presentation()?.bounds ?? mask.bounds
        let fromRadius = mask.presentation()?.cornerRadius ?? mask.cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.bounds = targetBounds
        mask.position = targetPos
        mask.cornerRadius = radius
        if !reduceMotion, fromBounds != .zero {
            for (key, from, to) in [("bounds", NSValue(rect: fromBounds) as Any, NSValue(rect: targetBounds) as Any),
                                    ("cornerRadius", fromRadius as Any, radius as Any)] {
                let a = CASpringAnimation(keyPath: key)
                a.mass = token.mass; a.stiffness = token.stiffness; a.damping = token.damping
                a.initialVelocity = velocity
                a.fromValue = from; a.toValue = to
                a.duration = max(a.settlingDuration, token.settlingDuration())
                mask.add(a, forKey: "morph.\(key)")
            }
        }
        CATransaction.commit()
    }

    /// Content arriving (fluidity pass, ADR 0005): springs in from scale 0.8 about the top centre,
    /// starting a third of its height higher (out of the notch), from a soft blur, 40 ms after
    /// the shape starts. Opacity, transform and blur radius only; the blur filter exists for the
    /// length of the entrance and is removed after it, so nothing renders offscreen at rest.
    private func enter(_ layer: CALayer) {
        let height: CGFloat = {
            if case .peek = model.mode { return max(metrics.notchHeight, metrics.peekSize.height - metrics.notchHeight) }
            return metrics.expandedSize.height - metrics.notchHeight
        }()
        let w = layer.bounds.width, hgt = layer.bounds.height
        let flipped = layer.contentsAreFlipped()
        let top = CGPoint(x: w / 2, y: flipped ? 0 : hgt)
        let anchor = CGPoint(x: layer.anchorPoint.x * w, y: layer.anchorPoint.y * hgt)
        let travel = (flipped ? -1 : 1) * height / 3
        // pivot → anchor, scale, back, then shift up by `travel`.
        var m = CATransform3DMakeTranslation(top.x - anchor.x, top.y - anchor.y + travel, 0)
        m = CATransform3DScale(m, 0.8, 0.8, 1)
        m = CATransform3DTranslate(m, anchor.x - top.x, anchor.y - top.y, 0)

        let begin = CACurrentMediaTime() + ContentMotion.enterDelay
        let token = MotionTokens.contentEnter
        func spring(_ key: String, _ from: Any, _ to: Any) -> CASpringAnimation {
            let a = CASpringAnimation(keyPath: key)
            a.mass = token.mass; a.stiffness = token.stiffness; a.damping = token.damping
            a.fromValue = from; a.toValue = to
            a.beginTime = begin
            a.fillMode = .backwards
            a.duration = max(a.settlingDuration, token.settlingDuration())
            return a
        }
        let radius = min(10, max(4, height / 6))
        let blur = CIFilter(name: "CIGaussianBlur")
        blur?.name = "blur"
        blur?.setValue(0, forKey: kCIInputRadiusKey)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 1
        layer.sublayerTransform = CATransform3DIdentity
        if let blur { layer.filters = [blur] }
        let o = CABasicAnimation(keyPath: "opacity")
        o.fromValue = 0; o.toValue = 1
        o.beginTime = begin; o.fillMode = .backwards
        o.duration = 0.2
        o.timingFunction = ContentMotion.easeOutStrong
        layer.add(o, forKey: "content.opacity")
        layer.add(spring("sublayerTransform", NSValue(caTransform3D: m), NSValue(caTransform3D: CATransform3DIdentity)), forKey: "content.enter")
        if blur != nil {
            let b = CABasicAnimation(keyPath: "filters.blur.inputRadius")
            b.fromValue = radius; b.toValue = 0
            b.beginTime = begin; b.fillMode = .backwards
            b.duration = 0.22
            b.timingFunction = ContentMotion.easeOutStrong
            layer.add(b, forKey: "content.blur")
            // Drop the filter once it's done: a zero-radius filter would still render offscreen.
            Task { @MainActor [weak layer] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let layer, layer.animation(forKey: "content.blur") == nil else { return }
                layer.filters = nil
            }
        }
        CATransaction.commit()
    }

    private func fade(_ layer: CALayer, in visible: Bool, reduceMotion: Bool) {
        let arriving = visible && (layer.presentation()?.opacity ?? layer.opacity) < 0.5
        if arriving, !reduceMotion {
            enter(layer)
            return
        }
        if reduceMotion {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let from = layer.presentation()?.opacity ?? layer.opacity
            layer.opacity = visible ? 1 : 0
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = from; a.toValue = layer.opacity; a.duration = 0.15
            layer.add(a, forKey: "content.opacity")
            CATransaction.commit()
        } else {
            ContentMotion.set(layer, visible: visible, scale: false)
        }
    }
}
