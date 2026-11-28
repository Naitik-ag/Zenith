import CoreGraphics

/// A scale about an arbitrary pivot, expressed relative to a layer's anchor point (Core Animation
/// applies `transform` and `sublayerTransform` about the anchor). Getting the anchor wrong made the
/// hover lift slide the island ~26pt sideways; this is pure so the fixed point is unit-tested.
public enum PivotScale {
    /// Points are in the layer's bounds space; `anchor` is `anchorPoint` × bounds size.
    public static func transform(scale s: CGFloat, about pivot: CGPoint, anchor: CGPoint) -> CGAffineTransform {
        let d = CGPoint(x: pivot.x - anchor.x, y: pivot.y - anchor.y)
        // Translate the pivot to the anchor, scale, translate back (row-vector order).
        return CGAffineTransform(translationX: -d.x, y: -d.y)
            .concatenating(CGAffineTransform(scaleX: s, y: s))
            .concatenating(CGAffineTransform(translationX: d.x, y: d.y))
    }
}
