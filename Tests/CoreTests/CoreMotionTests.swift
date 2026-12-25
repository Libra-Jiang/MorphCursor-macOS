import Foundation
import simd
import MorphCursorCore

func testSpringMotion() throws {
    for profile in [FollowProfile.soft, .balanced, .responsive] {
        for hz in 30...240 {
            let spring = SpringMotion()
            spring.reset(.zero)
            for frame in 1...(2 * hz) {
                let target: SIMD2<Double>
                if frame < hz / 2 {
                    target = SIMD2<Double>(2000 * Double(frame) / Double(hz), -120)
                } else if frame < hz {
                    target = SIMD2<Double>(-1800, 400)
                } else {
                    target = .zero
                }
                let dt = frame == hz / 2 ? 0.12 : 1 / Double(hz)
                let point = spring.step(
                    target: target,
                    deltaSeconds: dt,
                    frequency: profile.frequency,
                    dampingRatio: profile.damping
                )
                try check(simd_length(point) < 2400, "unstable motion at \(hz) Hz for \(profile)")
            }
            try check(spring.isSettled(.zero), "did not settle at \(hz) Hz for \(profile)")
        }
    }

    let spring = SpringMotion()
    spring.reset(.zero)
    let target = SIMD2<Double>(100, 50)
    for _ in 0..<240 {
        _ = spring.step(
            target: target,
            deltaSeconds: 1.0 / 240.0,
            frequency: 20,
            dampingRatio: 0.92
        )
    }
    try check(simd_distance(spring.position, target) < 0.05, "spring convergence")

    let longFrame = SpringMotion()
    longFrame.reset(.zero)
    let result = longFrame.step(
        target: SIMD2<Double>(100, 100),
        deltaSeconds: 5,
        frequency: 20,
        dampingRatio: 0.92
    )
    try check(result.x.isFinite && result.y.isFinite, "finite long-frame spring")

    let snap = SpringMotion()
    snap.reset(.zero)
    snap.snapToward(SIMD2<Double>(100, 0), positionBlend: 0.72, velocityRetention: 0.35)
    try checkClose(snap.position.x, 72, "spring snap position")
    let uninitialized = SpringMotion()
    uninitialized.snapToward(SIMD2<Double>(320, 240))
    try checkEqual(uninitialized.position, SIMD2<Double>(320, 240), "uninitialized snap")

    let settled = SpringMotion()
    settled.reset(SIMD2<Double>(50, 50))
    try check(settled.isSettled(SIMD2<Double>(50, 50)), "settled at target")
}

func testVisualInertia() throws {
    let inertia = VisualInertia()
    var inputVelocity = SIMD2<Double>(1800, 0)
    for _ in 0..<24 {
        _ = inertia.step(
            pointerVelocity: inputVelocity,
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    try check(inertia.amount.x < -0.35, "visual mass trails pointer")
    try checkEqual(inputVelocity, SIMD2<Double>(1800, 0), "input velocity unchanged")
    inputVelocity.x = 0
    try check(inertia.amount.x < -0.35, "inertia amount stays observable")

    let typical = VisualInertia()
    for _ in 0..<90 {
        _ = typical.step(
            pointerVelocity: SIMD2<Double>(600, 0),
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    let drag = VisualInertia.resolveAnchoredDrag(
        lagAmount: typical.amount,
        strength: 0.22
    )
    let tail = SIMD2<Double>(14, 10)
    let transformedTail = VisualInertia.applyAnchoredDrag(
        point: tail,
        anchor: .zero,
        dragOffset: drag
    )
    try check(simd_length(drag) > 2.5, "typical drag visible")
    try check(transformedTail.x < tail.x - 1.5, "tail trails rightward travel")

    let diagonal = VisualInertia()
    for _ in 0..<48 {
        _ = diagonal.step(
            pointerVelocity: SIMD2<Double>(900, -600),
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    try check(diagonal.amount.x < 0 && diagonal.amount.y > 0, "diagonal lag opposes travel")

    let rest = VisualInertia()
    for _ in 0..<24 {
        _ = rest.step(
            pointerVelocity: SIMD2<Double>(1800, 0),
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    for _ in 0..<240 {
        _ = rest.step(
            pointerVelocity: .zero,
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    try check(simd_length(rest.amount) < 0.001, "inertia returns to rest")

    let directions: [SIMD2<Double>] = [
        SIMD2(1, 0),
        SIMD2(-1, 0),
        SIMD2(0, 1),
        SIMD2(0, -1),
        SIMD2(4, -9)
    ]
    for direction in directions {
        let bounded = VisualInertia.resolveAnchoredDrag(
            lagAmount: direction * 5,
            strength: 1.5,
            maximumDragPixels: 12
        )
        try check(simd_length(bounded) <= 12.001, "anchored drag bounded")
    }
    let anchor = SIMD2<Double>(240, 180)
    try checkEqual(
        VisualInertia.applyAnchoredDrag(
            point: anchor,
            anchor: anchor,
            dragOffset: SIMD2<Double>(-5, 3)
        ),
        anchor,
        "hotspot invariant"
    )

    let rebound = VisualInertia()
    for _ in 0..<72 {
        _ = rebound.step(
            pointerVelocity: SIMD2<Double>(1800, 0),
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    var crossedAnchor = false
    for _ in 0..<120 {
        let amount = rebound.step(
            pointerVelocity: .zero,
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
        crossedAnchor = crossedAnchor || amount.x > 0.002
    }
    try check(crossedAnchor, "visual mass crosses anchor during rebound")

    let legacy = VisualInertia.resolveAnchoredDrag(
        lagAmount: SIMD2<Double>(-1, 0),
        strength: 1.5
    )
    let expanded = VisualInertia.resolveAnchoredDrag(
        lagAmount: SIMD2<Double>(-1, 0),
        strength: 5
    )
    try check(simd_length(expanded) > simd_length(legacy) * 1.8, "5x drag exceeds legacy maximum")
    try check(simd_length(expanded) < 22.1, "5x drag remains bounded")

    let longFrame = VisualInertia()
    let bounded = longFrame.step(
        pointerVelocity: SIMD2<Double>(100_000, -100_000),
        deltaSeconds: 5,
        responseSpeed: 30
    )
    try check(bounded.x.isFinite && bounded.y.isFinite, "finite inertia")
    try check(simd_length(bounded) <= 1.351, "bounded inertia")

    let fresh = VisualInertia()
    try check(fresh.isSettled(), "fresh inertia settled")
    _ = fresh.step(
        pointerVelocity: SIMD2<Double>(1200, 0),
        deltaSeconds: 1.0 / 144.0,
        responseSpeed: 12
    )
    try check(!fresh.isSettled(), "moving inertia not settled")

    let settling = VisualInertia()
    for _ in 0..<60 {
        _ = settling.step(
            pointerVelocity: SIMD2<Double>(1200, -400),
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    for _ in 0..<360 {
        _ = settling.step(
            pointerVelocity: .zero,
            deltaSeconds: 1.0 / 144.0,
            responseSpeed: 12
        )
    }
    try check(settling.isSettled(), "inertia settles after rebound")

    let tailPoint = SIMD2<Double>(17, 13)
    let fiveX = VisualInertia.resolveAnchoredDrag(
        lagAmount: simd_normalize(SIMD2<Double>(-1, -1)),
        strength: 5
    )
    let collapsed = VisualInertia.applyAnchoredDrag(
        point: tailPoint,
        anchor: .zero,
        dragOffset: fiveX
    )
    let projection = simd_dot(collapsed, simd_normalize(tailPoint))
    try check(projection >= simd_length(tailPoint) * 0.45, "5x southeast drag does not collapse")

    let center = SIMD2<Double>(128, 128)
    let right = VisualInertia.applyRadialStretch(
        point: center + SIMD2<Double>(8, 0),
        center: center,
        lagAmount: SIMD2<Double>(1, 0),
        strength: 1.5
    )
    let left = VisualInertia.applyRadialStretch(
        point: center + SIMD2<Double>(-8, 0),
        center: center,
        lagAmount: SIMD2<Double>(-1, 0),
        strength: 1.5
    )
    let down = VisualInertia.applyRadialStretch(
        point: center + SIMD2<Double>(0, 8),
        center: center,
        lagAmount: SIMD2<Double>(0, 1),
        strength: 1.5
    )
    let up = VisualInertia.applyRadialStretch(
        point: center + SIMD2<Double>(0, -8),
        center: center,
        lagAmount: SIMD2<Double>(0, -1),
        strength: 1.5
    )
    let distances = [
        simd_distance(center, right),
        simd_distance(center, left),
        simd_distance(center, down),
        simd_distance(center, up)
    ]
    try check(distances[0] > 8.4, "radial stretch elongates")
    try checkClose(distances[0], distances[1], tolerance: 0.001, "horizontal symmetry")
    try checkClose(distances[0], distances[2], tolerance: 0.001, "vertical symmetry")
    try checkClose(distances[2], distances[3], tolerance: 0.001, "quadrant symmetry")
    try checkEqual(
        VisualInertia.applyRadialStretch(
            point: center,
            center: center,
            lagAmount: SIMD2<Double>(1, -1),
            strength: 5
        ),
        center,
        "radial center invariant"
    )
}

func testFramePacer() throws {
    let frequency: Int64 = 1_000_000
    let pacer144 = FramePacer()
    var rendered144 = 0
    for frame in 1...144 {
        let timestamp = Int64((Double(frame) * Double(frequency) / 144).rounded())
        if pacer144.shouldRender(
            nowTicks: timestamp,
            ticksPerSecond: frequency,
            targetRefreshRate: 144
        ) {
            rendered144 += 1
        }
    }
    try check(rendered144 >= 143, "144 Hz pacing rendered \(rendered144)")

    let pacer120 = FramePacer()
    var rendered120 = 0
    for frame in 1...144 {
        let timestamp = Int64((Double(frame) * Double(frequency) / 144).rounded())
        if pacer120.shouldRender(
            nowTicks: timestamp,
            ticksPerSecond: frequency,
            targetRefreshRate: 120
        ) {
            rendered120 += 1
        }
    }
    try check(rendered120 >= 119 && rendered120 <= 121, "120 of 144 pacing rendered \(rendered120)")
}

func testClickFeedback() throws {
    for preset in CursorPreset.allCases {
        let defaults = PresetCatalog.create(preset)
        for left in ButtonAnimation.allCases {
            for middle in ButtonAnimation.allCases {
                for right in ButtonAnimation.allCases {
                    var settings = defaults
                    settings.leftButtonAnimation = left
                    settings.middleButtonAnimation = middle
                    settings.rightButtonAnimation = right
                    let expected = ClickFeedback()
                    let actual = ClickFeedback()
                    for mask in [1, 3, 2, 6, 7, 5, 4, 0] {
                        var held = Set<ButtonAnimation>()
                        if mask & 1 != 0 { held.insert(left) }
                        if mask & 2 != 0 { held.insert(middle) }
                        if mask & 4 != 0 { held.insert(right) }
                        let frames = mask == 0 ? 120 : 15
                        for _ in 0..<frames {
                            actual.step(
                                left: mask & 1 != 0,
                                right: mask & 4 != 0,
                                middle: mask & 2 != 0,
                                delta: 0.01,
                                settings: settings
                            )
                            expected.step(
                                left: held.contains(.primary),
                                right: held.contains(.secondary),
                                middle: held.contains(.squeeze),
                                delta: 0.01,
                                settings: defaults
                            )
                            try check(
                                actual.left == expected.left
                                    && actual.right == expected.right
                                    && actual.middle == expected.middle
                                    && actual.leftDeformation == expected.leftDeformation
                                    && actual.rightDeformation == expected.rightDeformation
                                    && actual.middleScale == expected.middleScale
                                    && actual.isAnimating == expected.isAnimating,
                                "remapped hold, tint and rebound"
                            )
                        }
                    }
                    try check(!actual.isAnimating, "all combinations settle")
                }
            }
        }
    }

    var shared = PresetCatalog.create(.windowsClassic)
    shared.leftButtonAnimation = .none
    shared.middleButtonAnimation = .primary
    shared.rightButtonAnimation = .primary
    let feedback = ClickFeedback()
    feedback.step(left: true, right: false, middle: false, delta: 0.05, settings: shared)
    try check(
        !feedback.isAnimating && feedback.left == 0 && feedback.right == 0 && feedback.middle == 0,
        "disabled key stays idle"
    )
    for _ in 0..<10 {
        feedback.step(left: false, right: true, middle: false, delta: 0.02, settings: shared)
    }
    feedback.step(left: false, right: true, middle: true, delta: 0.04, settings: shared)
    feedback.step(left: false, right: false, middle: true, delta: 0.04, settings: shared)
    try checkClose(feedback.windowsWingFold, 0.5, "second button keeps wings folded")
    try check(feedback.left == 1 && !feedback.isAnimating, "held primary tint")
    feedback.step(left: true, right: false, middle: false, delta: 0.04, settings: shared)
    try check(
        feedback.windowsWingFold < 0 && feedback.arrowDeflection == 0 && feedback.middleScale == 1,
        "only folded wings rebound on last release"
    )

    let energyOriginal = try CursorThemeCodec.deserialize(#"{"settings":{}}"#).settings
    for (raw, expected) in [(-1.0, 0.0), (6.0, 4.0), (Double.nan, 1.0), (2.35, 2.35)] {
        var energy = energyOriginal
        energy.releaseBounceEnergy = raw
        let normalized = energy.normalize()
        try checkClose(normalized.releaseBounceEnergy, expected, "energy clamp \(raw)")
        let imported = try CursorThemeCodec.deserialize(CursorThemeCodec.serialize(normalized))
        try checkClose(imported.settings.releaseBounceEnergy, expected, "energy round trip \(raw)")
    }
    let energyProfiles = PresetProfiles(activeSettings: energyOriginal)
    var zeroEnergy = energyOriginal
    zeroEnergy.releaseBounceEnergy = 0
    energyProfiles.remember(zeroEnergy)
    let dot = energyProfiles.get(.softDot, globalSource: energyOriginal)
    try checkClose(dot.releaseBounceEnergy, 1, "other presets keep energy")
    var dotEnergy = dot
    dotEnergy.releaseBounceEnergy = 3
    energyProfiles.remember(dotEnergy)
    let restoredProfiles = PresetProfiles(
        activeSettings: zeroEnergy,
        savedProfiles: energyProfiles.snapshot()
    )
    try checkClose(
        restoredProfiles.get(.softDot, globalSource: energyOriginal).releaseBounceEnergy,
        3,
        "restore saved energy"
    )
    try checkClose(
        restoredProfiles.reset(.softDot, globalSource: energyOriginal).releaseBounceEnergy,
        1,
        "reset energy"
    )

    for preset in CursorPreset.allCases {
        for hz in [30, 60, 144, 240] {
            for button in 0..<3 {
                let settings = PresetCatalog.create(preset)
                let click = ClickFeedback()
                let dt = 1.0 / Double(hz)
                for _ in 0..<hz {
                    click.step(
                        left: button == 0,
                        right: button == 2,
                        middle: button == 1,
                        delta: dt,
                        settings: settings
                    )
                }
                try check(!click.isAnimating, "stationary hold can sleep")
                var sign = -1.0
                var reversals = 0
                var peak = 0.0
                var lastPeak = 1.0
                var opacity = 1.0
                for _ in 0..<hz {
                    click.step(left: false, right: false, middle: false, delta: dt, settings: settings)
                    let displacement: Double
                    if button == 0 {
                        displacement = click.leftDeformation
                    } else if button == 1 {
                        displacement = (1 - click.middleScale) / 0.18
                    } else {
                        displacement = click.rightDeformation
                    }
                    let paint = click.left + click.middle + click.right
                    try check(paint >= 0 && paint <= opacity, "release color never flashes")
                    opacity = paint
                    if button != 1 {
                        try check(click.middleScale == 1, "no global pulse for side buttons")
                    }
                    if displacement < 0 || peak > 0 {
                        if displacement * sign < 0 {
                            try check(
                                peak > 0 && peak < lastPeak,
                                "damped half cycles \(preset) \(hz) button \(button)"
                            )
                            lastPeak = peak
                            peak = 0
                            sign = -sign
                            reversals += 1
                        }
                        peak = max(peak, abs(displacement))
                    }
                    if !click.isAnimating {
                        break
                    }
                }
                try check(reversals >= 5, "repeated oscillations")
                try check(
                    !click.isAnimating
                        && click.middleScale == 1
                        && click.leftDeformation == 0
                        && click.rightDeformation == 0,
                    "click returns to rest"
                )
            }
        }
    }

    func energySample(_ energy: Double, steps: Int) -> Double {
        var settings = PresetCatalog.create(.vibeMinimal)
        settings.releaseBounceEnergy = energy
        let click = ClickFeedback()
        for _ in 0..<20 {
            click.step(left: true, right: false, middle: false, delta: 0.01, settings: settings)
        }
        for _ in 0..<steps {
            click.step(
                left: false,
                right: false,
                middle: false,
                delta: 0.04 / Double(steps),
                settings: settings
            )
        }
        return -click.leftDeformation
    }
    let normal = energySample(1, steps: 1)
    try check(normal > 0.70 && normal < 0.71, "opposite excursion")
    try checkEqual(energySample(0, steps: 4), 0, "disabled spring")
    try checkClose(energySample(1, steps: 10), normal, tolerance: 1e-12, "frame-independent energy")
    try checkClose(energySample(4, steps: 6), 2 * normal, tolerance: 1e-12, "sqrt energy amplitude")
    try checkClose(energySample(0.25, steps: 2), normal / 2, tolerance: 1e-12, "low energy")

    var noBounce = CursorSettings()
    noBounce.releaseBounceEnergy = 0
    let middle = ClickFeedback()
    middle.step(left: false, right: false, middle: true, delta: 0.01, settings: noBounce)
    let startScale = middle.middleScale
    for _ in 0..<99 {
        middle.step(left: false, right: false, middle: true, delta: 0.01, settings: noBounce)
    }
    try checkClose(middle.middleScale, 0.82, tolerance: 1e-10, "middle contracts")
    try check(middle.middleScale < startScale && !middle.isAnimating && middle.middle == 1, "stable hold")
    middle.step(left: false, right: false, middle: false, delta: 0.01, settings: noBounce)
    try check(middle.middleScale > 0.82 && middle.middleScale < 1, "smooth release")
    middle.step(left: false, right: false, middle: false, delta: 0.03, settings: noBounce)
    for _ in 0..<20 {
        middle.step(left: false, right: false, middle: false, delta: 0.01, settings: noBounce)
        try check(middle.middleScale == 1, "no middle oscillation")
    }
    try check(middle.middle == 0 && !middle.isAnimating, "middle settles")

    var highEnergy = CursorSettings()
    highEnergy.releaseBounceEnergy = 4
    let stack = ClickFeedback()
    stack.step(left: true, right: false, middle: true, delta: 0.02, settings: highEnergy)
    stack.step(left: true, right: false, middle: false, delta: 0.04, settings: highEnergy)
    try check(stack.leftDeformation > 0 && stack.middleScale > 1, "independent release during chord")
    stack.step(left: false, right: false, middle: false, delta: 0.04, settings: highEnergy)
    try check(stack.leftDeformation < 0, "left release")
    for index in 0..<250 {
        stack.step(
            left: false,
            right: index % 7 == 0,
            middle: index % 11 == 0,
            delta: 0.009,
            settings: highEnergy
        )
        try check(
            abs(stack.rightDeformation) < 2
                && stack.middleScale >= 0.82
                && stack.middleScale <= 1.36,
            "bounded repeated taps"
        )
    }
    stack.step(left: false, right: false, middle: true, delta: 0.02, settings: highEnergy)
    stack.reset()
    stack.step(left: false, right: false, middle: false, delta: 0.02, settings: highEnergy)
    try check(stack.middleScale == 1 && !stack.isAnimating, "no ghost release")

    let minSettings = PresetCatalog.create(.vibeMinimal)
    let tap = ClickFeedback()
    let hold = ClickFeedback()
    for _ in 0..<30 {
        hold.step(left: true, right: false, middle: false, delta: 0.01, settings: minSettings)
    }
    tap.step(left: true, right: false, middle: false, delta: 0.01, settings: minSettings)
    let depth = tap.leftDeformation
    tap.step(left: false, right: false, middle: false, delta: 0.04, settings: minSettings)
    hold.step(left: false, right: false, middle: false, delta: 0.04, settings: minSettings)
    try check(tap.leftDeformation < 0 && depth < 0.5, "short tap deformation")
    try checkClose(
        tap.leftDeformation,
        hold.leftDeformation * depth,
        tolerance: 1e-9,
        "actual depth drives amplitude"
    )
    try check(tap.rightDeformation == 0 && hold.rightDeformation == 0, "unpressed wing fixed")

    let arrowSettings = PresetCatalog.create(.neonTrail)
    let twist = ClickFeedback()
    for _ in 0..<30 {
        twist.step(left: false, right: true, middle: false, delta: 0.01, settings: arrowSettings)
    }
    for _ in 0..<2 {
        twist.step(left: false, right: false, middle: false, delta: 0.05, settings: arrowSettings)
    }
    hold.step(left: false, right: false, middle: false, delta: 0.03, settings: minSettings)
    hold.step(left: false, right: false, middle: false, delta: 0.03, settings: minSettings)
    try check(
        twist.leftDeformation == 0 && twist.rightDeformation < 0 && hold.leftDeformation > 0,
        "twist settles more slowly than wing"
    )

    for hz in [30, 60, 144, 240] {
        for energy in [0.0, 1.0, 4.0] {
            var settings = PresetCatalog.create(.neonTrail)
            settings.releaseBounceEnergy = energy
            let left = ClickFeedback()
            let right = ClickFeedback()
            let middleClick = ClickFeedback()
            let both = ClickFeedback()
            var swungBack = false
            for index in 0..<(2 * hz) {
                let down = index < hz / 2
                let dt = 1.0 / Double(hz)
                left.step(left: down, right: false, middle: false, delta: dt, settings: settings)
                right.step(left: false, right: down, middle: false, delta: dt, settings: settings)
                middleClick.step(left: false, right: false, middle: down, delta: dt, settings: settings)
                both.step(left: down, right: down, middle: false, delta: dt, settings: settings)
                try checkClose(left.arrowDeflection, -right.arrowDeflection, "mirrored cut arrow")
                try check(
                    left.cutCornerOffsets.right == 0 && right.cutCornerOffsets.left == 0,
                    "one corner per button"
                )
                try check(
                    left.cutCornerOffsets.left == right.cutCornerOffsets.right
                        && left.cutCornerOffsets.left == -1.4 * left.arrowDeflection,
                    "equal mirrored insets"
                )
                try check(
                    both.cutCornerOffsets == (
                        left.cutCornerOffsets.left,
                        right.cutCornerOffsets.right
                    ),
                    "both corners fold when tilt cancels"
                )
                try check(
                    middleClick.cutCornerOffsets == (0, 0),
                    "middle does not pull corners"
                )
                try check(
                    left.arrowCompression == 0 && left.middleScale == 1,
                    "left does not shrink cut arrow"
                )
                try check(
                    both.arrowDeflection == 0 && middleClick.arrowDeflection == 0,
                    "no twist on chord or middle"
                )
                if down {
                    try check(left.arrowDeflection < 0 && middleClick.middleScale < 1, "distinct press")
                } else {
                    swungBack = swungBack || left.arrowDeflection > 0
                }
            }
            try check(swungBack == (energy > 0), "opposite recoil follows energy")
            try check(
                !left.isAnimating && !right.isAnimating && !both.isAnimating,
                "cut arrow returns neutral"
            )
            left.step(left: true, right: false, middle: false, delta: 0.04, settings: settings, state: .link)
            try check(left.arrowCompression > 0 && left.arrowDeflection == 0, "link behavior separate")
        }
    }

    for hz in [30, 60, 144, 240] {
        for energy in [0.0, 1.0, 4.0] {
            var settings = PresetCatalog.create(.windowsClassic)
            settings.releaseBounceEnergy = energy
            let left = ClickFeedback()
            let right = ClickFeedback()
            let middleClick = ClickFeedback()
            let both = ClickFeedback()
            var opened = false
            for index in 0..<(hz * 2) {
                let down = index < hz / 2
                let dt = 1.0 / Double(hz)
                left.step(left: down, right: false, middle: false, delta: dt, settings: settings)
                right.step(left: false, right: down, middle: false, delta: dt, settings: settings)
                middleClick.step(left: false, right: false, middle: down, delta: dt, settings: settings)
                both.step(left: down, right: down, middle: false, delta: dt, settings: settings)
                try check(
                    left.arrowCompression == 0
                        && left.arrowDeflection == 0
                        && left.middleScale == 1,
                    "Windows left has no rotation or squeeze"
                )
                try check(
                    middleClick.windowsWingFold == 0 && middleClick.arrowDeflection == 0,
                    "Windows middle only scales"
                )
                try checkClose(
                    left.windowsWingFold,
                    left.leftDeformation * 0.5,
                    "Windows wing fold is half travel"
                )
                try check(
                    right.windowsWingFold == 0 && right.arrowDeflection == right.rightDeformation,
                    "Windows right still rotates"
                )
                try check(
                    both.windowsWingFold == left.windowsWingFold
                        && both.arrowDeflection == right.arrowDeflection,
                    "independent Windows springs"
                )
                if down {
                    try check(left.windowsWingFold > 0 && left.windowsWingFold <= 0.5, "small inward fold")
                } else {
                    opened = opened || left.windowsWingFold < 0
                }
            }
            try check(opened == (energy > 0), "only overshoot with energy")
            try check(
                !both.isAnimating && both.windowsWingFold == 0 && both.arrowDeflection == 0,
                "Windows arrow restores"
            )
            left.step(left: true, right: false, middle: false, delta: 0.04, settings: settings, state: .link)
            try check(left.windowsWingFold == 0 && left.arrowCompression > 0, "no wing effect on link")
        }
    }

    let shapeSettings = CursorSettings()
    let shape = ClickFeedback()
    shape.step(left: true, right: true, middle: false, delta: 0.04, settings: shapeSettings)
    shape.step(left: true, right: false, middle: false, delta: 0.04, settings: shapeSettings)
    shape.onShapeChanged()
    try check(
        shape.rightDeformation == 0 && shape.right == 0 && shape.leftDeformation > 0,
        "cancel only unheld motion"
    )
    shape.step(left: true, right: false, middle: false, delta: 0.01, settings: shapeSettings, state: .link)
    try check(shape.rightDeformation == 0, "no ghost twist")
}
