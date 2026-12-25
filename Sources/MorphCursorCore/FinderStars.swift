import Foundation
import simd

public struct FinderStar: Equatable, Sendable {
    public var offset: SIMD2<Double>
    public var radius: Double
    public var angle: Double
    public var opacity: Double
    public var style: Int

    public init(
        offset: SIMD2<Double>,
        radius: Double,
        angle: Double,
        opacity: Double,
        style: Int
    ) {
        self.offset = offset
        self.radius = radius
        self.angle = angle
        self.opacity = opacity
        self.style = style
    }
}

public final class FinderStars {
    private struct Particle {
        var position: SIMD2<Double>
        var velocity: SIMD2<Double>
        var age: Double
        var life: Double
        var radius: Double
        var turn: Double
        var style: Int
    }

    private var pool: [Particle] = []
    private var sequence = 0
    private var next = 0.0

    public private(set) var visible: [FinderStar] = []

    public init() {}

    public func reset() {
        pool.removeAll(keepingCapacity: true)
        visible.removeAll(keepingCapacity: true)
        sequence = 0
        next = 0
    }

    public func step(
        frame: FinderFrame,
        elapsed: Double,
        cursorSize: Double,
        arrow: Bool
    ) {
        if !frame.active || frame.starOpacity <= 0 {
            reset()
            return
        }
        let dt = min(max(elapsed, 0), 0.18)
        next -= dt
        if frame.emitStars && next <= 0 {
            let count = pool.isEmpty ? 3 : 1
            for _ in 0..<count where pool.count < 9 {
                emit(scale: cursorSize * frame.scale, arrow: arrow)
            }
            next = 0.082
        }

        var drag = frame.travel * 0.115
        if vLengthSquared(drag) > 144 {
            drag = vNormalize(drag) * 12
        }
        var index = 0
        while index < pool.count {
            pool[index].age += dt
            if pool[index].age >= pool[index].life {
                let replacement = pool.removeLast()
                if index < pool.count {
                    pool[index] = replacement
                }
                continue
            }
            pool[index].position += pool[index].velocity * dt - drag
            pool[index].velocity.y += 85 * dt
            pool[index].velocity *= exp(-1.8 * dt)
            let distance = vLength(pool[index].position)
            if distance > 134 {
                pool[index].position *= 134 / distance
            }
            let t = pool[index].age / pool[index].life
            let pop = sin(min(1, t / 0.19) * Double.pi / 2)
            let fade = min(max((1 - t) * 2, 0), 1)
            let size = pop * (0.60 + 0.40 * fade) * (1 + 0.14 * sin(10 * t))
            visible[index] = FinderStar(
                offset: pool[index].position,
                radius: pool[index].radius * size,
                angle: pool[index].turn * (t - 0.32),
                opacity: pop * fade * frame.starOpacity,
                style: pool[index].style
            )
            index += 1
        }
        if visible.count > pool.count {
            visible.removeLast(visible.count - pool.count)
        }
    }

    private func emit(scale: Double, arrow: Bool) {
        let n = sequence
        sequence += 1
        let angle = -1.83 + Double(n % 89) * 2.3999632
        let direction = SIMD2<Double>(cos(angle), sin(angle))
        let center = arrow
            ? SIMD2<Double>(6, 8) * min(scale, 5.1)
            : SIMD2<Double>.zero
        let style = n % 3
        let radius: Double
        if style == 0 {
            radius = 9.8
        } else if style == 1 {
            radius = 7.3
        } else {
            radius = 5.2
        }
        pool.append(
            Particle(
                position: center + direction * min(max(7 * scale + 6, 15), 47),
                velocity: direction * Double(111 + (n * 37 % 55)) - SIMD2<Double>(0, 52),
                age: 0,
                life: 0.43 + Double(n % 4) * 0.046,
                radius: radius,
                turn: n % 2 == 0 ? 47 : -53,
                style: style
            )
        )
        visible.append(FinderStar(offset: .zero, radius: 0, angle: 0, opacity: 0, style: style))
    }
}
