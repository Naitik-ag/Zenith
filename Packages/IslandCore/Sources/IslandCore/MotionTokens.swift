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

    /// Time until the spring is within `epsilon` of its target (the envelope e^(-ζωt) decays).
    /// Used as the CA animation duration so nothing is cut off and nothing runs longer than needed.
    public func settlingDuration(epsilon: Double = 0.001) -> Double {
        let omega = 2 * .pi / response
        let zeta = min(max(dampingRatio, 0.01), 1)
        return -log(epsilon) / (zeta * omega)
    }

    /// Peak overshoot fraction for an under-damped spring released from rest (0 when ζ ≥ 1).
    public var overshoot: Double {
        guard dampingRatio < 1 else { return 0 }
        return exp(-.pi * dampingRatio / sqrt(1 - dampingRatio * dampingRatio))
    }
}

/// Motion tokens from PLAN.md §8.
public enum MotionTokens {
    public static let islandExpand = SpringToken(response: 0.42, dampingRatio: 0.86)
    public static let islandCollapse = SpringToken(response: 0.34, dampingRatio: 1.0)
    public static let islandPeek = SpringToken(response: 0.30, dampingRatio: 0.92)
    public static let islandKeyboard = SpringToken(response: 0.25, dampingRatio: 1.0)
    public static let islandFling = SpringToken(response: 0.42, dampingRatio: 0.8)

    /// Which spring drives a change between two states. Growing into Expanded is the "alive"
    /// spring; any shrink is the no-bounce collapse (no force applied → no bounce); smaller
    /// growth (Dormant → Compact/Peek) uses the quick peek spring.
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
