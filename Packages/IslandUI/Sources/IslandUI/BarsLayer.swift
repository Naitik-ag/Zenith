import AppKit
import QuartzCore
import SwiftUI

/// Four "now playing" bars. While playing, each bar runs a repeating scale animation in the render
/// server (different periods, so they never visibly sync), costing the app nothing per frame.
/// Paused or Reduce Motion: the bars rest at fixed heights.
public final class BarsLayer: CALayer {
    private var barLayers: [CALayer] = []
    private var restApplied = false
    private var isPlaying = false

    /// Live levels (0…1 per bar) from the waveform; each update glides there in ~50 ms in the
    /// render server. Ignored while paused.
    @MainActor
    public func setLevels(_ levels: [Float]) {
        guard isPlaying, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, b) in barLayers.enumerated() where i < levels.count {
            b.removeAnimation(forKey: "bounce")
            b.removeAnimation(forKey: "rest")
            let from = (b.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat) ?? Self.rest
            // Quiet never looks lower than paused.
            let to = max(Self.rest, min(1, CGFloat(levels[i])))
            b.transform = CATransform3DMakeScale(1, to, 1)
            let a = CABasicAnimation(keyPath: "transform.scale.y")
            a.fromValue = from; a.toValue = to; a.duration = 0.066
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            b.add(a, forKey: "level")
        }
        restApplied = false
        CATransaction.commit()
    }

    /// The live waveform stopped: go back to the synthetic motion (or rest when paused).
    @MainActor
    func waveformEnded() {
        guard let c = barLayers.first?.backgroundColor else { return }
        restApplied = false
        set(color: c, playing: isPlaying)
    }
    nonisolated static var noActions: [String: CAAction] {
        ["bounds": NSNull(), "position": NSNull(), "transform": NSNull(), "opacity": NSNull(), "backgroundColor": NSNull()]
    }
    // Same tables as IslandUI's `BarMotion`, so the ears and the peek bars move alike.
    private static let keyframes: [[Double]] = [
        [0.35, 0.9, 0.5, 1.0, 0.45, 0.8, 0.3, 0.7, 0.35],
        [0.6, 0.3, 1.0, 0.55, 0.85, 0.4, 0.95, 0.5, 0.6],
        [0.45, 1.0, 0.65, 0.3, 0.9, 0.6, 0.4, 0.85, 0.45],
        [0.3, 0.7, 0.4, 0.95, 0.35, 0.75, 1.0, 0.5, 0.3],
    ]
    private static let durations: [CFTimeInterval] = [1.45, 1.7, 1.3, 1.6]
    private static let rest: CGFloat = 0.3

    public override init() {
        super.init()
        WaveformBus.register(self) // layers are created on the main thread
        actions = BarsLayer.noActions
        for _ in 0..<4 {
            let b = CALayer()
            b.actions = BarsLayer.noActions
            b.cornerRadius = 1.5
            b.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            addSublayer(b)
            barLayers.append(b)
        }
    }

    public override init(layer: Any) { super.init(layer: layer) }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func layoutBars() {
        let w: CGFloat = 3, gap: CGFloat = (bounds.width - 4 * w) / 3
        for (i, b) in barLayers.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
            b.position = CGPoint(x: w / 2 + CGFloat(i) * (w + gap), y: bounds.height / 2)
        }
    }

    @MainActor
    public func set(color: CGColor, playing: Bool) {
        for b in barLayers { b.backgroundColor = color }
        isPlaying = playing
        // Live levels own the bars while playing; a SwiftUI re-render mustn't reset them.
        if playing, WaveformBus.isLive { return }
        // With a live waveform the levels drive the bars; no synthetic keyframes.
        let animate = playing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !WaveformBus.isLive
        let animating = barLayers.first?.animation(forKey: "bounce") != nil
        // Nothing to do if already in the wanted state (the first paused draw still needs its rest pose).
        guard animate != animating || (!animate && !restApplied) else { return }
        restApplied = !animate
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
                s.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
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


/// Fans live waveform levels out to every bars layer on screen, bypassing SwiftUI (30 updates a
/// second through view state would re-render the panel each time).
@MainActor
public enum WaveformBus {
    // Only touched on the main thread (layers are created and updated there).
    nonisolated(unsafe) private static let layers = NSHashTable<BarsLayer>.weakObjects()
    public private(set) static var isLive = false

    nonisolated static func register(_ layer: BarsLayer) { layers.add(layer) }

    /// New levels from the analyser.
    public static func publish(_ levels: [Float]) {
        isLive = true
        for l in layers.allObjects { l.setLevels(levels) }
    }

    /// The analyser stopped (paused, disabled, permission denied).
    public static func end() {
        guard isLive else { return }
        isLive = false
        for l in layers.allObjects { l.waveformEnded() }
    }
}

/// The same bars for SwiftUI views (track peek, media panel): a Core Animation layer behind an
/// NSViewRepresentable, so the motion runs in the render server, not in the app at 120 Hz.
public struct NowPlayingBars: NSViewRepresentable {
    let playing: Bool
    let color: NSColor

    public init(playing: Bool, color: NSColor) {
        self.playing = playing
        self.color = color
    }

    public func makeNSView(context: Context) -> BarsHostView { BarsHostView() }

    public func updateNSView(_ view: BarsHostView, context: Context) {
        view.bars.set(color: color.cgColor, playing: playing)
    }

    public final class BarsHostView: NSView {
        let bars = BarsLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(bars)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        public override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bars.frame = bounds
            bars.contentsScale = window?.backingScaleFactor ?? 2
            bars.layoutBars()
            CATransaction.commit()
        }
    }
}
