import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Hover lift pivot")
struct PivotScaleTests {
    /// Apply a transform the way Core Animation does: about the anchor point.
    func apply(_ t: CGAffineTransform, to p: CGPoint, anchor: CGPoint) -> CGPoint {
        let q = CGPoint(x: p.x - anchor.x, y: p.y - anchor.y).applying(t)
        return CGPoint(x: q.x + anchor.x, y: q.y + anchor.y)
    }

    @Test(arguments: [CGPoint.zero, CGPoint(x: 381, y: 113), CGPoint(x: 762, y: 226)])
    func topCentreStaysPutWhateverTheAnchor(anchor: CGPoint) {
        let pivot = CGPoint(x: 381, y: 0) // island top centre in a 762-wide stage
        let t = PivotScale.transform(scale: 1.075, about: pivot, anchor: anchor)
        let p = apply(t, to: pivot, anchor: anchor)
        #expect(abs(p.x - pivot.x) < 1e-9 && abs(p.y - pivot.y) < 1e-9)
        // Symmetric growth: points equally left and right of the pivot move equally outward.
        let l = apply(t, to: CGPoint(x: pivot.x - 100, y: 16), anchor: anchor)
        let r = apply(t, to: CGPoint(x: pivot.x + 100, y: 16), anchor: anchor)
        #expect(abs((pivot.x - l.x) - (r.x - pivot.x)) < 1e-9)
        #expect(abs(r.x - pivot.x - 107.5) < 1e-9)
    }
}
