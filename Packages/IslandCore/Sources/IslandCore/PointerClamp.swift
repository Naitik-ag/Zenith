import CoreGraphics

/// When the pointer is pushed against the top of a screen, `NSEvent.mouseLocation.y` equals the
/// screen's `maxY` exactly, and `CGRect.contains` excludes the max edge. Every "is the pointer on
/// the island?" test then failed, so hover never opened when you threw the pointer at the notch.
/// This nudges such points half a point inside the screen they're on.
public enum PointerClamp {
    public static func clamped(_ p: CGPoint, screens: [CGRect]) -> CGPoint {
        if screens.contains(where: { $0.contains(p) }) { return p } // e.g. the bottom row of a screen above
        guard let s = screens.first(where: { p.x >= $0.minX && p.x < $0.maxX && p.y >= $0.minY && p.y <= $0.maxY }) else { return p }
        return CGPoint(x: p.x, y: min(p.y, s.maxY - 0.5))
    }
}
