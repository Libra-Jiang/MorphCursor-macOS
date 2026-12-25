import Foundation

public final class ClickFeedback {
    private var leftMotion = ButtonMotion()
    private var rightMotion = ButtonMotion()
    private var middleMotion = ButtonMotion()
    private var arrowStyle: CursorBaseStyle?

    public init() {}

    public var left: Double {
        leftMotion.opacity
    }

    public var right: Double {
        rightMotion.opacity
    }

    public var middle: Double {
        middleMotion.opacity
    }

    public var leftDeformation: Double {
        leftMotion.displacement
    }

    public var rightDeformation: Double {
        rightMotion.displacement
    }

    public var arrowDeflection: Double {
        if arrowStyle == .cutArrow {
            return min(max(rightDeformation - leftDeformation, -1.5), 1.5)
        }
        return rightDeformation
    }

    public var arrowCompression: Double {
        if arrowStyle == .cutArrow || arrowStyle == .windowsArrow {
            return 0
        }
        return leftDeformation
    }

    public var windowsWingFold: Double {
        arrowStyle == .windowsArrow ? 0.5 * leftDeformation : 0
    }

    public var cutCornerOffsets: (left: Double, right: Double) {
        arrowStyle == .cutArrow
            ? (1.4 * leftDeformation, 1.4 * rightDeformation)
            : (0, 0)
    }

    public var middleScale: Double {
        1 - 0.18 * middleMotion.displacement
    }

    public var isAnimating: Bool {
        leftMotion.moving || rightMotion.moving || middleMotion.moving
    }

    public func reset() {
        leftMotion = ButtonMotion()
        rightMotion = ButtonMotion()
        middleMotion = ButtonMotion()
        arrowStyle = nil
    }

    public func onShapeChanged() {
        leftMotion.cancelRelease()
        rightMotion.cancelRelease()
        middleMotion.cancelRelease()
    }

    public func step(
        left: Bool,
        right: Bool,
        middle: Bool,
        delta: Double,
        settings: CursorSettings,
        state: CursorState = .arrow
    ) {
        let frequencies: (Double, Double)
        switch state {
        case .link where settings.linkStyle == .hand:
            frequencies = (5.0, 4.5)
        case .link:
            frequencies = (6.5, 6.5)
        case .arrow, .unknown:
            switch settings.baseStyle {
            case .chevron:
                frequencies = (6.25, 6.25)
            case .dot:
                frequencies = (6.75, 6.75)
            case .cutArrow:
                frequencies = (4.5, 4.5)
            case .windowsArrow:
                frequencies = (6.25, 4.5)
            default:
                frequencies = (5.5, 4.5)
            }
        default:
            frequencies = (5.5, 5.5)
        }
        arrowStyle = state == .arrow || state == .unknown ? settings.baseStyle : nil
        let energy = settings.releaseBounceEnergy

        func held(_ animation: ButtonAnimation) -> Bool {
            (left && settings.leftButtonAnimation == animation)
                || (middle && settings.middleButtonAnimation == animation)
                || (right && settings.rightButtonAnimation == animation)
        }

        leftMotion.step(
            held(.primary),
            delta: delta,
            energy: energy,
            hz: frequencies.0,
            attack: arrowStyle == .cutArrow ? 36 : 42
        )
        rightMotion.step(
            held(.secondary),
            delta: delta,
            energy: energy,
            hz: frequencies.1,
            attack: 36
        )
        middleMotion.step(
            held(.squeeze),
            delta: delta,
            energy: energy,
            hz: 5.25,
            attack: 0
        )
    }
}

private struct ButtonMotion {
    private var down = false
    private var initial = 0.0
    private var amplitude = 0.0
    private var elapsed = 0.0
    var opacity = 0.0
    var displacement = 0.0
    var moving = false

    mutating func cancelRelease() {
        if !down {
            self = ButtonMotion()
        }
    }

    mutating func step(
        _ nextDown: Bool,
        delta: Double,
        energy: Double,
        hz: Double,
        attack: Double
    ) {
        if !moving && down == nextDown {
            return
        }
        if nextDown {
            down = true
            opacity = ButtonMotion.press(opacity, delta: delta, attack: attack)
            displacement = ButtonMotion.press(displacement, delta: delta, attack: attack)
            moving = opacity != 1 || displacement != 1
            return
        }
        if down {
            down = false
            elapsed = 0
            initial = displacement
            amplitude = max(0, initial) * sqrt(energy)
        }

        elapsed += delta
        opacity *= exp(-32 * delta)
        if opacity < 0.002 {
            opacity = 0
        }

        let t = min(1, elapsed / 0.035)
        let restore = initial * (1 - t * t * (3 - 2 * t))
        let cycles = hz * elapsed
        var envelope = amplitude * pow(0.5, 2 * cycles)
        if energy <= 0 || envelope < 0.005 {
            envelope = 0
            amplitude = 0
        }
        displacement = restore - envelope * sin(2 * .pi * cycles)
        moving = t < 1 || opacity > 0 || envelope > 0
    }

    private static func press(_ current: Double, delta: Double, attack: Double) -> Double {
        if attack == 0 {
            let remaining = max(0, sqrt(1 - current) - delta / 0.080)
            return 1 - remaining * remaining
        }
        let amount = 1 - (1 - current) * exp(-attack * delta)
        return amount > 0.998 ? 1 : amount
    }
}
