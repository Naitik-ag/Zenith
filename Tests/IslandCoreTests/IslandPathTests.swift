import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

@Suite("Island path builder")
struct IslandPathTests {
    let layout = IslandLayout(notch: NotchGeometry.compute(for: Fixtures.mbp14))
    let center: CGFloat = 400

    /// Element kinds in order; identical sequences are what lets Core Animation interpolate.
    func kinds(_ path: CGPath) -> [CGPathElementType] {
        var out: [CGPathElementType] = []
        path.applyWithBlock { out.append($0.pointee.type) }
        return out
    }

    @Test func everyStateHasTheSameElementSequence() {
        let reference = kinds(IslandPathBuilder.path(for: layout.spec(for: .dormant), centerX: center))
        #expect(reference.count == IslandPathBuilder.elementCount)
        for state in IslandState.allCases {
            let path = IslandPathBuilder.path(for: layout.spec(for: state), centerX: center)
            #expect(kinds(path) == reference, "state \(state) changed path topology")
        }
    }

    @Test(arguments: [
        IslandShapeSpec(bodyWidth: 0, height: 0, cornerRadius: 0, shoulderRadius: 0),
        IslandShapeSpec(bodyWidth: 10, height: 4, cornerRadius: 50, shoulderRadius: 50),
        IslandShapeSpec(bodyWidth: -5, height: -5, cornerRadius: -1, shoulderRadius: -1),
        IslandShapeSpec(bodyWidth: 2000, height: 600, cornerRadius: 28, shoulderRadius: 6),
    ])
    func degenerateSpecsKeepTopology(spec: IslandShapeSpec) {
        let path = IslandPathBuilder.path(for: spec, centerX: center)
        #expect(IslandPathBuilder.countElements(path) == IslandPathBuilder.elementCount)
        let b = path.boundingBoxOfPath
        #expect(b.minY >= 0 && b.maxY <= max(spec.height, 0) + 0.001)
    }

    @Test func dormantSitsInsideTheNotch() {
        // Pixel-match rule: at rest nothing may be drawn outside the camera housing.
        let spec = layout.spec(for: .dormant)
        let path = IslandPathBuilder.path(for: spec, centerX: center)
        let b = path.boundingBoxOfPath
        #expect(abs(b.width - 185) < 0.001)
        #expect(abs(b.height - 32) < 0.001)
        #expect(abs(b.midX - center) < 0.001)
        #expect(spec.shoulderRadius == 0)
    }

    @Test func shouldersFlareOutsideTheBody() {
        let spec = layout.spec(for: .compact)
        let path = IslandPathBuilder.path(for: spec, centerX: center)
        let b = path.boundingBoxOfPath
        #expect(abs(b.width - (spec.bodyWidth + 12)) < 0.001) // 6pt shoulders each side
        // Just below the top edge, the shape is wider than the body (concave flare)...
        #expect(path.contains(CGPoint(x: center - spec.bodyWidth / 2 - 4, y: 0.3)))
        // ...but at the shoulder's depth the flare is gone.
        #expect(!path.contains(CGPoint(x: center - spec.bodyWidth / 2 - 0.5, y: 5.9)))
    }

    @Test func pathIsMirrorSymmetric() {
        let path = IslandPathBuilder.path(for: layout.spec(for: .expanded), centerX: center)
        for y in stride(from: 1.0, to: 189.0, by: 7.0) {
            for dx in stride(from: 0.0, to: 340.0, by: 11.0) {
                let l = path.contains(CGPoint(x: center - dx, y: y))
                let r = path.contains(CGPoint(x: center + dx, y: y))
                #expect(l == r, "asymmetric at dx=\(dx) y=\(y)")
            }
        }
    }

    @Test func continuousCornerIsInsideTheCircularCorner() {
        // Corner with r=28: the squircle's 45° point sits ~0.29r in from the vertex, like a circle.
        let spec = layout.spec(for: .expanded)
        let path = IslandPathBuilder.path(for: spec, centerX: center)
        let left = center - spec.bodyWidth / 2
        let r = spec.cornerRadius
        #expect(!path.contains(CGPoint(x: left + 0.5, y: spec.height - 0.5)))   // vertex is cut
        #expect(path.contains(CGPoint(x: left + 0.35 * r, y: spec.height - 0.35 * r)))
        #expect(!path.contains(CGPoint(x: left + 0.25 * r, y: spec.height - 0.25 * r)))
    }

    @Test func stageFitsEveryStateWithOvershootHeadroom() {
        let stage = layout.stageSize
        for state in IslandState.allCases {
            let s = layout.spec(for: state)
            let o = 1 + MotionTokens.islandExpand.overshoot
            #expect(s.topWidth * o <= stage.width)
            #expect(s.height * o <= stage.height)
        }
    }

    @Test func interpolationEndpoints() {
        let a = layout.spec(for: .dormant), b = layout.spec(for: .expanded)
        #expect(a.interpolated(to: b, fraction: 0) == a)
        #expect(a.interpolated(to: b, fraction: 1) == b)
    }
}

@Suite("Motion tokens")
struct MotionTokenTests {
    @Test func springPhysicsMatchesResponseAndDamping() {
        let t = SpringToken(response: 0.42, dampingRatio: 0.86)
        #expect(abs(t.stiffness - 223.8) < 0.1)          // (2π / 0.42)²
        #expect(abs(t.damping - 25.73) < 0.01)           // 4π·0.86 / 0.42
        #expect(t.overshoot > 0.004 && t.overshoot < 0.01)
        #expect(SpringToken(response: 0.34, dampingRatio: 1).overshoot == 0)
        #expect(t.settlingDuration() > 0.4 && t.settlingDuration() < 1.0)
        // Fluidity pass: every island spring settles visibly but never wobbles (≤ 5% overshoot).
        for token in [MotionTokens.islandExpand, MotionTokens.islandCollapse, MotionTokens.islandPeek, MotionTokens.islandFling] {
            #expect(token.overshoot > 0.005 && token.overshoot <= 0.05)
            #expect(token.settlingDuration() < 1.3)
        }
    }

    @Test func settlingCoversTheCriticallyDampedTail() {
        // Regression: e^(-ωt) alone ends island.collapse while it is still ~0.8% short (a visible snap).
        let c = SpringToken(response: 0.34, dampingRatio: 1)
        let omega = 2 * Double.pi / c.response
        let t = c.settlingDuration()
        #expect((1 + omega * t) * exp(-omega * t) <= 0.001)
        #expect(t > 0.45 && t < 0.6)
        let e = MotionTokens.islandExpand
        let te = e.settlingDuration()
        #expect(exp(-e.dampingRatio * (2 * Double.pi / e.response) * te) / sqrt(1 - e.dampingRatio * e.dampingRatio) <= 0.001)
    }

    @Test func tokenSelection() {
        #expect(MotionTokens.spring(from: .dormant, to: .expanded) == MotionTokens.islandExpand)
        #expect(MotionTokens.spring(from: .compact, to: .expanded) == MotionTokens.islandExpand)
        #expect(MotionTokens.spring(from: .expanded, to: .compact) == MotionTokens.islandCollapse)
        #expect(MotionTokens.spring(from: .compact, to: .dormant) == MotionTokens.islandCollapse)
        #expect(MotionTokens.spring(from: .dormant, to: .compact) == MotionTokens.islandPeek)
    }
}
