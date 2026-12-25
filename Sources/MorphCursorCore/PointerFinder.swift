import Foundation
import simd

public struct JellyPose: Equatable, Sendable {
    public var lag: SIMD2<Double>
    public var strain: SIMD2<Double>

    public init(
        lag: SIMD2<Double> = .zero,
        strain: SIMD2<Double> = .zero
    ) {
        self.lag = lag
        self.strain = strain
    }

    public var amount: Double {
        min(1, vLength(lag) + 0.55 * vLength(strain))
    }

    public func warpArrow(point: SIMD2<Double>, spine: SIMD2<Double>) -> SIMD2<Double> {
        let length = vLength(spine)
        if length < 0.001 || point == .zero {
            return point
        }
        let axis = spine / length
        let side = SIMD2<Double>(-axis.y, axis.x)
        let along = vDot(point, axis)
        let across = vDot(point, side)
        let pull = vDot(lag, axis)
        let lateral = vDot(lag, side)
        let extensionAmount = 1 + pull * (pull > 0 ? 0.52 : 0.31)
        let u = min(max(along / length, 0), 1)
        let bend = 0.24 + 0.76 * u * u * (3 - 2 * u)
        let stretched = along * extensionAmount
        let bent = across / sqrt(extensionAmount) + lateral * 0.67 * along * bend
        return squash(axis * stretched + side * bent, strength: 0.21)
    }

    public func warpRadial(point: SIMD2<Double>) -> SIMD2<Double> {
        squash(point, strength: 0.42)
    }

    private func squash(_ point: SIMD2<Double>, strength: Double) -> SIMD2<Double> {
        let q = strain * strength
        let shape = SIMD2<Double>(
            (1 + q.x) * point.x + q.y * point.y,
            q.y * point.x + (1 - q.x) * point.y
        )
        return shape / sqrt(max(0.01, 1 - vLengthSquared(q)))
    }
}

public final class JellyMotion {
    private var lag = SIMD2<Double>.zero
    private var lagVelocity = SIMD2<Double>.zero
    private var strain = SIMD2<Double>.zero
    private var strainVelocity = SIMD2<Double>.zero

    public init() {}

    public func reset() {
        lag = .zero
        lagVelocity = .zero
        strain = .zero
        strainVelocity = .zero
    }

    public func step(
        velocity: SIMD2<Double>,
        elapsed: Double,
        effort: Double,
        strength: Int
    ) -> JellyPose {
        let drive = -velocity / sqrt(vLengthSquared(velocity) + 1450 * 1450)
        let intensity: Double
        let damping: Double
        switch strength {
        case 1:
            intensity = 0.58
            damping = 0.64
        case 3:
            intensity = 1.18
            damping = 0.39
        default:
            intensity = 0.92
            damping = 0.48
        }
        let braking = vLengthSquared(velocity) < 145 * 145
        let frequency = braking ? 29 + 10 * effort : 45 + 12 * effort

        let before = lag
        var nextLag = lag
        var nextLagVelocity = lagVelocity
        JellyMotion.integrate(
            &nextLag,
            &nextLagVelocity,
            goal: drive,
            omega: frequency,
            damping: braking ? damping * 0.75 : damping,
            dt: elapsed
        )
        lag = nextLag
        lagVelocity = nextLagVelocity

        let mass = (before + lag) * 0.5
        let target = SIMD2<Double>(
            drive.x * mass.x - drive.y * mass.y,
            drive.x * mass.y + drive.y * mass.x
        )
        var nextStrain = strain
        var nextStrainVelocity = strainVelocity
        JellyMotion.integrate(
            &nextStrain,
            &nextStrainVelocity,
            goal: target,
            omega: frequency * 1.48,
            damping: damping,
            dt: elapsed
        )
        strain = nextStrain
        strainVelocity = nextStrainVelocity
        return JellyPose(
            lag: JellyMotion.limit(lag * intensity),
            strain: JellyMotion.limit(strain * intensity)
        )
    }

    private static func limit(_ value: SIMD2<Double>) -> SIMD2<Double> {
        vLengthSquared(value) > 1 ? vNormalize(value) : value
    }

    private static func integrate(
        _ x: inout SIMD2<Double>,
        _ velocity: inout SIMD2<Double>,
        goal: SIMD2<Double>,
        omega: Double,
        damping: Double,
        dt: Double
    ) {
        let decay = damping * omega
        let w = omega * sqrt(1 - damping * damping)
        let envelope = exp(-decay * dt)
        let c = cos(w * dt)
        let s = sin(w * dt) / w
        let offset = x - goal
        x = goal + envelope * ((c + decay * s) * offset + s * velocity)
        velocity = envelope * ((c - decay * s) * velocity - omega * omega * s * offset)
    }
}

public struct FinderFrame: Equatable, Sendable {
    public var scale: Double
    public var jelly: JellyPose
    public var active: Bool
    public var emitStars: Bool
    public var retracting: Bool
    public var starOpacity: Double
    public var travel: SIMD2<Double>

    public init(
        scale: Double,
        jelly: JellyPose,
        active: Bool,
        emitStars: Bool = false,
        retracting: Bool = false,
        starOpacity: Double = 0,
        travel: SIMD2<Double> = .zero
    ) {
        self.scale = scale
        self.jelly = jelly
        self.active = active
        self.emitStars = emitStars
        self.retracting = retracting
        self.starOpacity = starOpacity
        self.travel = travel
    }

    public static let rest = FinderFrame(scale: 1, jelly: JellyPose(), active: false)

    fileprivate static let zero = FinderFrame(scale: 0, jelly: JellyPose(), active: false)
}

public final class PointerFinder {
    private struct PathSample {
        var point: SIMD2<Double>
        var time: Double
    }

    private struct Stroke {
        private var extreme: Double
        private(set) var direction = 0
        private(set) var reversals = 0

        init(_ start: Double) {
            extreme = start
        }

        mutating func add(_ projection: Double) {
            let delta = projection - extreme
            if Double(direction) * delta > 0 {
                extreme = projection
            } else if abs(delta) >= 54 {
                if direction != 0 {
                    reversals += 1
                }
                direction = delta > 0 ? 1 : -1
                extreme = projection
            }
        }
    }

    private static let window = 0.56

    public static let clickDuration = 0.150
    public static let fullZoomSpeed = 3000.0

    private var path: [PathSample] = []
    private let jelly = JellyMotion()
    private var previous = SIMD2<Double>.zero
    private var sample = SIMD2<Double>.zero
    private var time = 0.0
    private var lastMotion = 0.0
    private var dpi = 0.0
    private var speed = 0.0
    private var age = 0.0
    private var stopAge = 0.0
    private var initialScale = 0.0
    private var drive = 0.0
    private var releaseDrive = 0.0
    private var tracking = false
    private var running = false
    private var stopped = false
    private var speedMean = 0.0
    private var zoomSpeed = 0.0
    private var movingSpeed = 0.0
    private var lastShake = 0.0
    private var shakeSince = 0.0
    private var beforePress = FinderFrame.zero
    private var retractTime = 0.0

    public private(set) var frame = FinderFrame.rest

    public init() {}

    public static func zoomAtSpeed(_ speed: Double, maxZoom: Int) -> Double {
        1 + Double(min(max(maxZoom, 2), 7) - 1) * min(max(speed / fullZoomSpeed, 0), 1)
    }

    public func reset() {
        path.removeAll(keepingCapacity: true)
        tracking = false
        running = false
        stopped = false
        jelly.reset()
        time = 0
        speed = 0
        age = 0
        stopAge = 0
        drive = 0
        releaseDrive = 0
        speedMean = 0
        zoomSpeed = 0
        movingSpeed = 0
        lastShake = 0
        shakeSince = 0
        retractTime = 0
        beforePress = FinderFrame.zero
        frame = FinderFrame.rest
    }

    public func step(
        position: SIMD2<Double>,
        dt: Double,
        dpi: Double,
        settings: CursorSettings,
        blocked: Bool = false,
        pressed: Bool = false
    ) -> FinderFrame {
        if blocked || !settings.finderEnabled || !dt.isFinite || dt <= 0 || dt > 0.18
            || !position.x.isFinite || !position.y.isFinite || !dpi.isFinite || dpi <= 0 {
            reset()
            return frame
        }

        if pressed || frame.retracting {
            return retract(dt)
        }

        time += dt
        let point = position / dpi
        if tracking && (self.dpi != dpi || vLengthSquared(previous - point) > 1200 * 1200) {
            reset()
        }
        if !tracking {
            self.dpi = dpi
            tracking = true
            path.removeAll(keepingCapacity: true)
            path.append(PathSample(point: point, time: time))
            previous = point
            sample = point
        }

        let motion = point - previous
        let speed = vLength(motion) / dt
        previous = point
        let mix = 1 - exp(-dt * 17)
        speedMean += (min(speed, 12000) - speedMean) * mix
        zoomSpeed += (speedMean - zoomSpeed) * mix
        if speed >= 145 {
            movingSpeed = zoomSpeed
        }
        self.speed += (min(speed, 5000) - self.speed) * (1 - exp(-dt * 24))
        var effort = min(max((self.speed - 650) / 2450, 0), 1)
        effort *= 2 - effort
        if speed > 0 {
            drive += (effort - drive) * (1 - exp(-dt * (effort > drive ? 18 : 4)))
        }
        if speed >= 145 && self.speed >= 105 {
            lastMotion = time
        }

        let shaking = detect(point)
        if shaking && (running && !stopped) {
            if time - lastShake > 0.30 {
                shakeSince = time
            }
            lastShake = time
        }
        if (!running || stopped) && shaking {
            lastShake = time
            shakeSince = time
            if !running {
                jelly.reset()
            }
            running = true
            stopped = false
            age = 0
            stopAge = 0
            lastMotion = time
            initialScale = frame.scale
        }
        if !running {
            return frame
        }

        age += dt
        if !stopped && time - lastMotion >= 0.070 {
            stopped = true
            sample = point
            path.removeAll(keepingCapacity: true)
            path.append(PathSample(point: point, time: time))
            releaseDrive = drive
        }
        if stopped {
            stopAge += dt
        }
        let currentDrive = stopped ? releaseDrive : drive
        let shrink = stopped ? max(0, stopAge - 0.30) : 0
        if shrink >= 0.50 - 0.1 * currentDrive {
            running = false
            stopped = false
            jelly.reset()
            frame = FinderFrame.rest
            return frame
        }

        let limit = min(max(settings.finderZoom, 2), 7)
        let size = PointerFinder.zoomAtSpeed(movingSpeed, maxZoom: limit)
        let ramp = min(1, age / 0.115)
        var scale = initialScale + (size - initialScale) * ramp * ramp * (3 - 2 * ramp)
        if shrink > 0 {
            let rebound = (size - 1) * PointerFinder.spring(
                shrink,
                decay: 12 + 5 * currentDrive,
                frequency: 16 + 7 * currentDrive
            )
            scale = 1 + (rebound < 0 ? 0.20 * tanh(rebound / 0.20) : rebound)
        }
        let velocity = stopped ? SIMD2<Double>.zero : motion / max(dt, 0.0001)
        let pose = jelly.step(
            velocity: velocity,
            elapsed: dt,
            effort: currentDrive,
            strength: settings.finderElasticity
        )
        frame = FinderFrame(
            scale: min(max(scale, 0.80), Double(limit)),
            jelly: pose,
            active: true,
            emitStars: settings.finderStars && !stopped && speed >= 145
                && time - shakeSince >= 0.80 && time - lastShake < 0.14 && movingSpeed > 640,
            retracting: false,
            starOpacity: settings.finderStars ? 1 : 0,
            travel: motion
        )
        return frame
    }

    private func retract(_ dt: Double) -> FinderFrame {
        if !frame.retracting {
            if !frame.active {
                reset()
                return frame
            }
            beforePress = frame
            retractTime = 0
            path.removeAll(keepingCapacity: true)
        } else {
            retractTime += dt
        }
        if retractTime >= PointerFinder.clickDuration {
            reset()
            return frame
        }
        let u = retractTime / PointerFinder.clickDuration
        let weight = 1 - u * u * (3 - 2 * u)
        let pose = beforePress.jelly
        let decay = weight * weight
        frame = FinderFrame(
            scale: 1 + (beforePress.scale - 1) * weight,
            jelly: JellyPose(lag: pose.lag * decay, strain: pose.strain * decay),
            active: true,
            retracting: true,
            starOpacity: decay
        )
        return frame
    }

    private static func spring(_ t: Double, decay: Double, frequency: Double) -> Double {
        exp(-decay * t) * (cos(frequency * t) + decay / frequency * sin(frequency * t))
    }

    private func detect(_ point: SIMD2<Double>) -> Bool {
        while let first = path.first, time - first.time > PointerFinder.window {
            path.removeFirst()
        }
        if !path.isEmpty && vLengthSquared(point - sample) < 12 * 12 {
            return false
        }
        path.append(PathSample(point: point, time: time))
        sample = point
        if path.count < 6 {
            return false
        }

        let origin = path[0].point
        var x = 0.0
        var y = 0.0
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for item in path {
            let v = item.point - origin
            x += v.x
            y += v.y
            xx += v.x * v.x
            yy += v.y * v.y
            xy += v.x * v.y
        }
        xx -= x * x / Double(path.count)
        yy -= y * y / Double(path.count)
        xy -= x * y / Double(path.count)
        let spread = sqrt((xx - yy) * (xx - yy) + 4 * xy * xy)
        if spread < 0.73 * (xx + yy) {
            return false
        }
        let angle = 0.5 * atan2(2 * xy, xx - yy)
        let axis = SIMD2<Double>(cos(angle), sin(angle))
        var stroke = Stroke(0)
        var distance = 0.0
        var previousProjection = 0.0
        for item in path {
            let projection = vDot(item.point - origin, axis)
            distance += abs(projection - previousProjection)
            stroke.add(projection)
            previousProjection = projection
        }
        return distance >= 380 && stroke.reversals >= 4
    }
}
