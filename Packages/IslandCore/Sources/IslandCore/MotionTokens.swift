import Foundation

/// A critically/under-damped spring described the way Apple designers do: `response` (the period
/// of the undamped oscillation, seconds) and `dampingRatio` (1 = no overshoot).
public struct SpringToken: Sendable, Equatable {
    public var response: Double
    public var dampingRatio: Double

    public init(response: Double, dampingRatio: Double) {
        self.response = response
        self.dampingRatio = dampingRatio
    }

    /// Physical parameters for a unit-mass spring (what `CASpringAnimation` wants).
    public var mass: Double { 1 }
    public var stiffness: Double { pow(2 * .pi / response, 2) }
    public var damping: Double { 4 * .pi * dampingRatio / response }

    /// Time until a spring released from rest stays within `epsilon` of its target. Used as the CA
    /// animation duration so the tail is never cut off (a cut-off tail shows as a one-frame snap).
    ///
    /// Under-damped: the envelope is e^(-ζωt) / √(1-ζ²). Critically damped: the displacement is
    /// (1+ωt)e^(-ωt), whose polynomial term the simple envelope misses. Both are solved numerically.
    public func settlingDuration(epsilon: Double = 0.001) -> Double {
        let omega = 2 * .pi / response
        let zeta = max(dampingRatio, 0.01)
        let envelope: (Double) -> Double
        if zeta < 1 {
            let scale = 1 / sqrt(1 - zeta * zeta)
            envelope = { t in scale * exp(-zeta * omega * t) }
        } else {
            envelope = { t in (1 + omega * t) * exp(-omega * t) }
        }
        var t = 0.0
        while envelope(t) > epsilon, t < 10 { t += 0.001 }
        return t
    }

    /// Peak overshoot fraction for an under-damped spring released from rest (0 when ζ ≥ 1).
    public var overshoot: Double {
        guard dampingRatio < 1 else { return 0 }
        return exp(-.pi * dampingRatio / sqrt(1 - dampingRatio * dampingRatio))
    }
}

/// Motion tokens from PLAN.md §8, retuned in the fluidity pass (2026-11-29) toward the feel of
/// Alcove's own demo (softer responses, a visible settle on every change; see ADR 0005).
public enum MotionTokens {
    /// Alcove opens to near-final size in ≈ 0.2 s (frame-stepped, docs/design/alcove-reference.md).
    public static let islandExpand = SpringToken(response: 0.34, dampingRatio: 0.80)
    /// Collapse settles too (≈2% overshoot): a liquid surface coming to rest, not a shutter.
    public static let islandCollapse = SpringToken(response: 0.36, dampingRatio: 0.80)
    public static let islandPeek = SpringToken(response: 0.32, dampingRatio: 0.72)
    public static let islandKeyboard = SpringToken(response: 0.26, dampingRatio: 0.90)
    public static let islandFling = SpringToken(response: 0.45, dampingRatio: 0.75)
    /// Pointer arrives: the island swells at once (scale 1.075) before hover intent opens it.
    public static let hoverLift = SpringToken(response: 0.40, dampingRatio: 0.45)
    public static let hoverRest = SpringToken(response: 0.44, dampingRatio: 0.71)
    /// Content arriving in Peek/Expanded: springs in from scale 0.8, a third of its height away.
    public static let contentEnter = SpringToken(response: 0.36, dampingRatio: 0.70)
    public static let hoverLiftScale: Double = 1.075

    /// Which spring drives a change between two states. Growing into Expanded is the "alive"
    /// spring; any shrink is the settling collapse; smaller growth (Dormant → Compact/Peek) uses
    /// the peek spring.
    public static func spring(from: IslandState, to: IslandState) -> SpringToken {
        if to == .expanded { return islandExpand }
        if rank(to) < rank(from) { return islandCollapse }
        return islandPeek
    }

    private static func rank(_ s: IslandState) -> Int {
        switch s {
        case .dormant: 0
        case .compact: 1
        case .peek: 2
        case .expanded: 3
        }
    }
}

/// Alcove's "Animation speed": how quickly the island moves between states. Smooth is the tuned
/// default; Fast shortens every spring and settles a little firmer; Instant is a near-cut that still
/// moves enough (≈ 0.1 s, no overshoot) for the eye to follow where things went.
public enum MotionSpeed: String, CaseIterable, Sendable {
    case smooth, fast, instant

    public func adjust(_ t: SpringToken) -> SpringToken {
        switch self {
        case .smooth: return t
        case .fast: return SpringToken(response: t.response * 0.72, dampingRatio: min(1, t.dampingRatio + 0.08))
        case .instant: return SpringToken(response: 0.12, dampingRatio: 1)
        }
    }

    public var title: String {
        switch self {
        case .smooth: "Smooth"
        case .fast: "Fast"
        case .instant: "Snappy"
        }
    }
}
