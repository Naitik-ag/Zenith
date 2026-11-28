import Foundation

/// Closed-form damped-spring maths, matching `CASpringAnimation`'s physical model (unit mass).
///
/// The render server runs the actual animation; this lets the app know *exactly* where an in-flight
/// spring is and how fast it's moving without reading the presentation layer, so a retarget can
/// start from the true on-screen value **and** carry its momentum.
public struct SpringSolver: Sendable, Equatable {
    public let stiffness: Double
    public let damping: Double
    /// Initial velocity in CA's convention: fractions of the full distance per second, positive = toward the target.
    public let initialVelocity: Double

    public init(token: SpringToken, initialVelocity: Double = 0) {
        stiffness = token.stiffness
        damping = token.damping
        self.initialVelocity = initialVelocity
    }

    private var omega0: Double { sqrt(stiffness) }
    private var zeta: Double { damping / (2 * omega0) }

    /// Remaining displacement `x(t)`: 1 at t = 0, settling to 0 at the target.
    public func displacement(at t: Double) -> Double { evaluate(t).x }

    /// Progress toward the target, 0 → 1 (may overshoot past 1 for bouncy springs).
    public func progress(at t: Double) -> Double { 1 - evaluate(t).x }

    /// d(progress)/dt in fractions of the full distance per second.
    public func progressVelocity(at t: Double) -> Double { -evaluate(t).v }

    private func evaluate(_ t: Double) -> (x: Double, v: Double) {
        let w0 = omega0, z = zeta
        let x0 = 1.0, v0 = -initialVelocity
        guard t > 0 else { return (x0, v0) }
        if z < 1 {
            let wd = w0 * sqrt(1 - z * z)
            let a = x0
            let b = (z * w0 * a + v0) / wd
            let e = exp(-z * w0 * t)
            let c = cos(wd * t), s = sin(wd * t)
            let x = e * (a * c + b * s)
            let v = e * ((-z * w0 * a + wd * b) * c + (-z * w0 * b - wd * a) * s)
            return (x, v)
        } else {
            // Critically damped (over-damped tokens are treated as critical; none are defined).
            let a = x0
            let b = v0 + w0 * a
            let e = exp(-w0 * t)
            return ((a + b * t) * e, (b - w0 * (a + b * t)) * e)
        }
    }
}

/// Apple-style rubber-banding: free movement near zero, rising resistance, never past `dimension`.
/// `coefficient` 0.55 is the iOS scroll-view value (PLAN.md §8 `drag.magnet`).
public func rubberBand(_ offset: Double, dimension: Double, coefficient: Double = 0.55) -> Double {
    guard dimension > 0 else { return 0 }
    let sign: Double = offset < 0 ? -1 : 1
    let x = abs(offset)
    return sign * (1 - 1 / (x * coefficient / dimension + 1)) * dimension
}

extension IslandShapeSpec {
    /// Component-wise difference, used to turn scalar spring progress into shape velocity.
    public static func - (a: IslandShapeSpec, b: IslandShapeSpec) -> IslandShapeSpec {
        IslandShapeSpec(bodyWidth: a.bodyWidth - b.bodyWidth, height: a.height - b.height,
                        cornerRadius: a.cornerRadius - b.cornerRadius, shoulderRadius: a.shoulderRadius - b.shoulderRadius)
    }

    public func scaled(_ k: CGFloat) -> IslandShapeSpec {
        IslandShapeSpec(bodyWidth: bodyWidth * k, height: height * k, cornerRadius: cornerRadius * k, shoulderRadius: shoulderRadius * k)
    }

    /// Dot product over the two dimensions the eye tracks (width and height).
    public func dot(_ o: IslandShapeSpec) -> CGFloat { bodyWidth * o.bodyWidth + height * o.height }
}
