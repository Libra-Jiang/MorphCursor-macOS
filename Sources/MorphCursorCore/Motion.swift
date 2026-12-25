import Foundation
import simd

internal func vLength(_ value: SIMD2<Double>) -> Double {
    simd_length(value)
}

internal func vLengthSquared(_ value: SIMD2<Double>) -> Double {
    simd_length_squared(value)
}

internal func vNormalize(_ value: SIMD2<Double>) -> SIMD2<Double> {
    simd_normalize(value)
}

internal func vDot(_ lhs: SIMD2<Double>, _ rhs: SIMD2<Double>) -> Double {
    simd_dot(lhs, rhs)
}

internal func vDistance(_ lhs: SIMD2<Double>, _ rhs: SIMD2<Double>) -> Double {
    simd_distance(lhs, rhs)
}

public final class SpringMotion {
    public private(set) var position = SIMD2<Double>.zero
    public private(set) var velocity = SIMD2<Double>.zero
    private var initialized = false

    public init() {}

    public func reset(_ position: SIMD2<Double>) {
        self.position = position
        velocity = .zero
        initialized = true
    }

    public func snapToward(
        _ target: SIMD2<Double>,
        positionBlend: Double = 0.72,
        velocityRetention: Double = 0.35
    ) {
        if !initialized {
            reset(target)
            return
        }
        let blend = min(max(positionBlend, 0), 1)
        let retention = min(max(velocityRetention, 0), 1)
        position += (target - position) * blend
        velocity *= retention
    }

    public func isSettled(
        _ target: SIMD2<Double>,
        positionEpsilon: Double = 0.05,
        velocityEpsilon: Double = 0.2
    ) -> Bool {
        if !initialized {
            return false
        }
        return vLengthSquared(position - target) <= positionEpsilon * positionEpsilon
            && vLengthSquared(velocity) <= velocityEpsilon * velocityEpsilon
    }

    public func step(
        target: SIMD2<Double>,
        deltaSeconds: Double,
        frequency: Double,
        dampingRatio: Double
    ) -> SIMD2<Double> {
        if !initialized || !deltaSeconds.isFinite || deltaSeconds <= 0 {
            reset(target)
            return position
        }

        var remaining = min(deltaSeconds, 0.05)
        let maximumStep = 1.0 / 240.0
        while remaining > 0 {
            let step = min(maximumStep, remaining)
            integrate(
                target: target,
                deltaSeconds: step,
                frequency: frequency,
                dampingRatio: dampingRatio
            )
            remaining -= step
        }
        return position
    }

    private func integrate(
        target: SIMD2<Double>,
        deltaSeconds: Double,
        frequency: Double,
        dampingRatio: Double
    ) {
        let angularFrequency = 2 * Double.pi * max(1, frequency)
        let stiffness = angularFrequency * angularFrequency
        let drag = 2 * max(0.2, dampingRatio) * angularFrequency
        let acceleration = stiffness * (target - position) - drag * velocity
        velocity += acceleration * deltaSeconds
        position += velocity * deltaSeconds
    }
}

public final class VisualInertia {
    public private(set) var amount = SIMD2<Double>.zero
    private var velocity = SIMD2<Double>.zero

    public init() {}

    public func isSettled(epsilon: Double = 0.0015) -> Bool {
        vLengthSquared(amount) < epsilon * epsilon
            && vLengthSquared(velocity) < 0.002
    }

    public func reset() {
        amount = .zero
        velocity = .zero
    }

    public func step(
        pointerVelocity: SIMD2<Double>,
        deltaSeconds: Double,
        responseSpeed: Double
    ) -> SIMD2<Double> {
        let delta = min(max(deltaSeconds, 0), 0.05)
        if delta <= 0 {
            return amount
        }

        let pointerSpeed = vLength(pointerVelocity)
        let target: SIMD2<Double>
        if pointerSpeed < 1 {
            target = .zero
        } else {
            target = -vNormalize(pointerVelocity) * min(max(pointerSpeed / 900, 0), 1)
        }

        let omega = min(max(responseSpeed, 1), 30)
        let damping = 0.68
        let acceleration = (target - amount) * (omega * omega)
            - velocity * (2 * damping * omega)
        velocity += acceleration * delta
        amount += velocity * delta

        let length = vLength(amount)
        if length > 1.35 {
            amount = vNormalize(amount) * 1.35
            velocity *= 0.7
        }
        return amount
    }

    public static func resolveAnchoredDrag(
        lagAmount: SIMD2<Double>,
        strength: Double,
        maximumDragPixels: Double = 12
    ) -> SIMD2<Double> {
        let amount = vLength(lagAmount)
        let normalizedStrength = min(max(strength / 1.5, 0), 5.0 / 1.5)
        if amount < 0.000001 || normalizedStrength < 0.000001 {
            return .zero
        }
        let dragPixels = min(max(amount, 0), 1)
            * sqrt(normalizedStrength)
            * min(max(maximumDragPixels, 0), 16)
        return vNormalize(lagAmount) * dragPixels
    }

    public static func resolveAnchoredDrag(
        _ lagAmount: SIMD2<Double>,
        strength: Double,
        maximumDragPixels: Double = 12
    ) -> SIMD2<Double> {
        resolveAnchoredDrag(
            lagAmount: lagAmount,
            strength: strength,
            maximumDragPixels: maximumDragPixels
        )
    }

    public static func applyAnchoredDrag(
        point: SIMD2<Double>,
        anchor: SIMD2<Double>,
        dragOffset: SIMD2<Double>,
        leverLength: Double = 22
    ) -> SIMD2<Double> {
        let local = point - anchor
        let distance = vLength(local)
        if distance < 0.0001 || vLengthSquared(dragOffset) < 0.000001 {
            return point
        }

        let normalizedDistance = min(max(distance / max(leverLength, 1), 0), 1.35)
        let leverage = pow(normalizedDistance, 0.9)
        let displaced = local + dragOffset * leverage
        let restDirection = local / distance
        var alongRest = vDot(displaced, restDirection)
        let perpendicular = displaced - alongRest * restDirection
        let minimumAlong = distance * 0.48
        if alongRest < minimumAlong {
            alongRest = minimumAlong
        }
        return anchor + alongRest * restDirection + perpendicular
    }

    public static func applyAnchoredDrag(
        _ point: SIMD2<Double>,
        anchor: SIMD2<Double>,
        dragOffset: SIMD2<Double>,
        leverLength: Double = 22
    ) -> SIMD2<Double> {
        applyAnchoredDrag(
            point: point,
            anchor: anchor,
            dragOffset: dragOffset,
            leverLength: leverLength
        )
    }

    public static func applyRadialStretch(
        point: SIMD2<Double>,
        center: SIMD2<Double>,
        lagAmount: SIMD2<Double>,
        strength: Double
    ) -> SIMD2<Double> {
        let amount = vLength(lagAmount)
        let normalizedStrength = min(max(strength / 1.5, 0), 5.0 / 1.5)
        if amount < 0.0001 || normalizedStrength < 0.000001 {
            return point
        }

        let local = point - center
        if vLengthSquared(local) < 0.0001 {
            return point
        }
        let axis = lagAmount / amount
        let amplitude = min(amount, 1.15) * sqrt(normalizedStrength)
        let parallelScale = 1 + min(max(amplitude * 0.20, 0), 0.28)
        let perpendicularScale = 1 / sqrt(parallelScale)
        let parallel = vDot(local, axis)
        let perpendicular = local - parallel * axis
        return center
            + axis * (parallel * parallelScale)
            + perpendicular * perpendicularScale
    }

    public static func applyRadialStretch(
        _ point: SIMD2<Double>,
        center: SIMD2<Double>,
        lagAmount: SIMD2<Double>,
        strength: Double
    ) -> SIMD2<Double> {
        applyRadialStretch(
            point: point,
            center: center,
            lagAmount: lagAmount,
            strength: strength
        )
    }
}
