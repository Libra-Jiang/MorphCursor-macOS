import Foundation
import simd
import MorphCursorCore

func testFinderRecognition() throws {
    for fps in [30, 60, 90, 120, 144, 165, 240] {
        for dpi in [1.0, 1.25, 1.5, 2.0, 2.5] {
            for vertical in [false, true] {
                let frames = sampleFinder(fps: fps, dpi: dpi, duration: 0.6) { time in
                    vertical ? SIMD2<Double>(0, shake(time).x) : shake(time)
                }
                let first = frames.firstIndex(where: \.active) ?? -1
                try check(
                    first > Int(0.35 * Double(fps)) && first < Int(0.56 * Double(fps)),
                    "gesture at \(fps) Hz/\(dpi)x frame \(first)"
                )
                let maximum = frames.map(\.scale).max() ?? 0
                try check(maximum > 2.6, "missing elastic enlargement")
            }
        }
    }
}

func testFinderCircleAndCorrection() throws {
    for fps in [30, 60, 120, 144, 240] {
        for direction in [1.0, -1.0] {
            for ratio in [1.0, 0.65, 0.45] {
                for rate in [9.0, 16.0, 28.0, 36.0] {
                    let frames = sampleFinder(fps: fps, dpi: 1.5, duration: 1.2) { time in
                        SIMD2<Double>(
                            cos(rate * time),
                            direction * sin(rate * time) * ratio
                        ) * 110
                    }
                    try check(
                        !frames.contains(where: \.active),
                        "loop caused false trigger \(fps) Hz / \(ratio) / \(rate)"
                    )
                }
            }
        }
    }
    let diagonal = sampleFinder { time in
        SIMD2<Double>(0.707, 0.707) * shake(time).x
    }
    try check(diagonal.contains(where: \.active), "diagonal shake missed")
    let correction = sampleFinder { time in
        shake(min(time, 0.37))
    }
    try check(!correction.contains(where: \.active), "incomplete gesture fired")
}

func testFinderMomentum() throws {
    for fps in [60, 120, 144, 240] {
        func run(_ amplitude: Double) -> [FinderFrame] {
            sampleFinder(fps: fps) { time in
                shake(min(time, 2.0 / 3.0)) * amplitude
            }
        }
        let slow = run(0.81)
        let fast = run(2.4)
        try check(slow.contains(where: \.active), "lighter shake works")
        try check(
            (fast.map(\.scale).max() ?? 0) > (slow.map(\.scale).max() ?? 0) + 0.1,
            "same size regardless of speed"
        )
        try check(
            (fast.map { simd_length($0.jelly.lag) }.max() ?? 0)
                > (slow.map { simd_length($0.jelly.lag) }.max() ?? 0) + 0.07,
            "no extra stretch"
        )
        let slowLast = slow.lastIndex(where: \.active) ?? -1
        let fastLast = fast.lastIndex(where: \.active) ?? -1
        try check(slowLast > fastLast, "fast motion did not spring back quicker")
        try checkEqual(fast.last, FinderFrame.rest, "fast returns to rest")
        try checkEqual(slow.last, FinderFrame.rest, "slow returns to rest")
    }
}

func testFinderNoFalseTriggers() throws {
    let paths: [(Double) -> SIMD2<Double>] = [
        { SIMD2<Double>(timeValue($0) * 4950, 0) },
        { SIMD2<Double>(450 * sin(6 * $0), 0) },
        { SIMD2<Double>(11 * sin(81 * $0), 9 * cos(63 * $0)) },
        { shake($0 * 0.24) },
        { _ in SIMD2<Double>(86, 99) },
        { SIMD2<Double>($0 < 0.4 ? 300 : -1600, 123) }
    ]
    for path in paths {
        try check(!sampleFinder(path: path).contains(where: \.active), "fired on normal movement")
    }
    try check(
        !sampleFinder(blocked: true, path: shake).contains(where: \.active),
        "fired during drag or fullscreen"
    )
    var disabled = CursorSettings()
    disabled.finderEnabled = false
    try check(
        !sampleFinder(settings: disabled, path: shake).contains(where: \.active),
        "disabled finder fired"
    )
}

private func timeValue(_ value: Double) -> Double {
    value
}

func testFinderOptions() throws {
    for zoom in 2...7 {
        var amplitudes: [Double] = []
        for strength in [1, 2, 3] {
            var settings = CursorSettings()
            settings.finderZoom = zoom
            settings.finderElasticity = strength
            let frames = sampleFinder(settings: settings) { time in
                shake(min(time, 2.0 / 3.0))
            }
            try check(
                (frames.map(\.scale).max() ?? 0) <= Double(zoom),
                "zoom cap"
            )
            let mid = frames[108].scale
            try check(
                mid > 1 + 0.35 * Double(zoom - 1)
                    && mid < 1 + 0.6 * Double(zoom - 1),
                "base zoom"
            )
            amplitudes.append(
                frames.filter(\.active).reduce(0) { $0 + simd_length($1.jelly.lag) }
            )
            try checkEqual(frames.last, FinderFrame.rest, "unfinished response")
        }
        try check(
            amplitudes[2] > amplitudes[1] && amplitudes[1] > amplitudes[0],
            "indistinguishable profiles"
        )
    }
}

func testJellyShapeAndRebound() throws {
    let spine = SIMD2<Double>(10, 13)
    for fps in [30, 60, 120, 144, 240] {
        for angle in stride(from: 0, to: 360, by: 15) {
            let radians = Double(angle) * Double.pi / 180
            let axis = SIMD2<Double>(cos(radians), sin(radians))
            var settings = CursorSettings()
            settings.finderElasticity = 3
            let frames = sampleFinder(settings: settings, fps: fps) { time in
                axis * shake(min(time, 1)).x * 2
            }
            for frame in frames {
                let jelly = frame.jelly
                try checkEqual(
                    jelly.warpArrow(point: .zero, spine: spine),
                    .zero,
                    "tip moved"
                )
                try checkEqual(jelly.warpRadial(point: .zero), .zero, "center moved")
                try check(
                    simd_length(jelly.strain) <= 1.0001
                        && simd_length(jelly.lag) <= 1.0001,
                    "unbounded stress"
                )
                let x = jelly.warpRadial(point: SIMD2<Double>(1, 0))
                let y = jelly.warpRadial(point: SIMD2<Double>(0, 1))
                try checkClose(
                    x.x * y.y - x.y * y.x,
                    1,
                    tolerance: 0.001,
                    "lost dot area"
                )
                let a = jelly.warpArrow(point: SIMD2<Double>(4, 17), spine: spine)
                let b = jelly.warpArrow(point: SIMD2<Double>(16, 9), spine: spine)
                try check(
                    b.x * a.y - b.y * a.x > 64
                        && simd_length(a) < 48
                        && simd_length(b) < 48,
                    "inverted or collapsed wing"
                )
            }
        }
    }

    for fps in [30, 60, 120, 144, 240] {
        let frames = sampleFinder(fps: fps) { time in
            shake(min(time, 1))
        }
        try check(
            frames.prefix(fps).contains { $0.jelly.strain.x > 0.20 },
            "missing extension"
        )
        try check(
            frames.prefix(fps).contains { $0.jelly.strain.x < -0.03 },
            "missing compression"
        )
        let after = frames.dropFirst(fps).prefix(fps / 3).map(\.jelly.lag.x)
        try check(
            (after.min() ?? 0) < -0.045 && (after.max() ?? 0) > 0.045,
            "lost inertial rebound"
        )
        try check(
            simd_length(frames[Int(1.57 * Double(fps))].jelly.lag) < 0.04,
            "tail never settled"
        )
        try checkEqual(frames.last, FinderFrame.rest, "failed to return")
    }
}

func testFinderScaleAndTiming() throws {
    let reference = sampleFinder(fps: 120) { time in
        shake(min(time, 1))
    }
    for dpi in [1.25, 1.5, 2.0, 2.5] {
        let run = sampleFinder(fps: 120, dpi: dpi) { time in
            shake(min(time, 1))
        }
        for index in run.indices {
            try check(
                simd_distance(reference[index].jelly.lag, run[index].jelly.lag) < 0.001,
                "DPI drift"
            )
        }
    }

    let finder = PointerFinder()
    let settings = CursorSettings()
    var time = 0.0
    for index in 0..<180 {
        let dt = index % 7 == 0 ? 0.041 : 1.0 / 144.0
        time += dt
        let frame = finder.step(
            position: shake(min(time, 0.98)),
            dt: dt,
            dpi: 1,
            settings: settings
        )
        try check(
            frame.scale >= 0.8 && frame.scale <= 7 && frame.jelly.lag.x.isFinite,
            "frame variation"
        )
    }
    try checkEqual(finder.frame, FinderFrame.rest, "stall recovery")
}

func testFinderInterruptions() throws {
    let finder = PointerFinder()
    let settings = CursorSettings()
    for index in 0..<80 {
        _ = finder.step(
            position: shake(Double(index) / 120),
            dt: 1.0 / 120.0,
            dpi: 1,
            settings: settings
        )
    }
    try check(finder.frame.active, "missing shake")
    for _ in 0..<15 {
        _ = finder.step(position: .zero, dt: 1.0 / 120.0, dpi: 1, settings: settings)
    }
    try checkEqual(
        finder.step(position: .zero, dt: 1.0 / 120.0, dpi: 1, settings: settings, blocked: true),
        FinderFrame.rest,
        "blocked by system"
    )
    for index in 0..<65 {
        _ = finder.step(
            position: shake(Double(index) / 120),
            dt: 1.0 / 120.0,
            dpi: 1,
            settings: settings
        )
    }
    try check(finder.frame.active, "resumed shake inactive")
    try checkEqual(
        finder.step(position: .zero, dt: 0.8, dpi: 1, settings: settings),
        FinderFrame.rest,
        "resume after stall"
    )
    for index in 0..<65 {
        _ = finder.step(
            position: shake(Double(index) / 120),
            dt: 1.0 / 120.0,
            dpi: 1,
            settings: settings
        )
    }
    var disabled = settings
    disabled.finderEnabled = false
    try check(finder.frame.active, "active before disable")
    try checkEqual(
        finder.step(position: .zero, dt: 0.01, dpi: 1, settings: disabled),
        FinderFrame.rest,
        "interrupt by main switch"
    )
}

func testFinderLinearZoom() throws {
    for maximum in 2...7 {
        for index in 0...12 {
            let expected = 1 + Double(maximum - 1) * min(1, Double(index) / 10.0)
            try checkClose(
                PointerFinder.zoomAtSpeed(Double(index * 300), maxZoom: maximum),
                expected,
                tolerance: 0.00001,
                "nonlinear scale"
            )
        }
    }
    for fps in [30, 60, 120, 144, 240] {
        let finder = PointerFinder()
        var settings = CursorSettings()
        settings.finderZoom = 7
        let dt = 1.0 / Double(fps)
        for index in 0..<fps {
            _ = finder.step(
                position: shake(Double(index) * dt),
                dt: dt,
                dpi: 1,
                settings: settings
            )
        }
        var point = SIMD2<Double>.zero
        for speed in [750.0, 1500.0, 2250.0, 3000.0, 5000.0, 1500.0] {
            for _ in 0..<fps {
                point.x += speed * dt
                _ = finder.step(position: point, dt: dt, dpi: 1, settings: settings)
            }
            let expected = PointerFinder.zoomAtSpeed(speed, maxZoom: 7)
            try checkClose(
                finder.frame.scale,
                expected,
                tolerance: 0.015,
                "wrong scale at \(speed) DIP/s"
            )
        }
    }
}

func testFinderClickEase() throws {
    for fps in [30, 60, 120, 144, 240] {
        for held in [true, false] {
            let finder = PointerFinder()
            let settings = CursorSettings()
            let dt = 1.0 / Double(fps)
            for index in 0..<(2 * fps) {
                _ = finder.step(
                    position: shake(Double(index) * dt) * 3,
                    dt: dt,
                    dpi: 1,
                    settings: settings
                )
            }
            let start = finder.frame
            try check(start.scale > 6.7, "full-size test cursor")
            var frame = finder.step(
                position: .zero,
                dt: dt,
                dpi: 1,
                settings: settings,
                pressed: true
            )
            try check(
                frame.retracting
                    && !frame.emitStars
                    && frame.scale == start.scale
                    && frame.jelly == start.jelly,
                "first click frame snapped"
            )
            var count = 0
            while frame.active && count < fps {
                let next = finder.step(
                    position: SIMD2<Double>(Double(count) * 20, 0),
                    dt: dt,
                    dpi: 1,
                    settings: settings,
                    pressed: held
                )
                try check(
                    next.scale <= frame.scale + 0.00001
                        && next.scale >= 1
                        && !next.emitStars,
                    "retraction reversed"
                )
                count += 1
                if Double(count) * dt < 0.10 {
                    try check(next.scale > 1.25, "transition ended too early")
                }
                frame = next
            }
            let elapsed = Double(count) * dt
            try check(
                !frame.active && elapsed >= 0.149 && elapsed <= 0.151 + dt,
                "duration or held button restart"
            )
        }
    }
}

func testFinderStarTiming() throws {
    for fps in [30, 60, 120, 144, 240] {
        let frames = sampleFinder(fps: fps, duration: 3) { time in
            shake(min(time, 2))
        }
        let start = frames.firstIndex(where: \.emitStars) ?? -1
        try check(
            start >= Int(Double(fps) * 1.10) && start < Int(Double(fps) * 1.45),
            "star delay \(fps) Hz frame \(start)"
        )
        try check(
            !frames.dropFirst(2 * fps + 1).contains(where: \.emitStars),
            "new stars while still"
        )
        var off = CursorSettings()
        off.finderStars = false
        try check(
            !sampleFinder(settings: off, fps: fps, path: shake).contains(where: \.emitStars),
            "switch off"
        )
        let straight = sampleFinder(fps: fps) { time in
            time < 0.7
                ? shake(time)
                : shake(0.7) + SIMD2<Double>((time - 0.7) * 1500, 0)
        }
        try check(!straight.contains(where: \.emitStars), "continued straight movement earned stars")
        let short = sampleFinder(fps: fps) { time in
            shake(min(time, 0.80))
        }
        try check(!short.contains(where: \.emitStars), "short gesture earned stars")
    }
}

func testFinderStarLifetime() throws {
    let stars = FinderStars()
    let frames = sampleFinder(fps: 120, duration: 3) { time in
        shake(min(time, 2))
    }
    var peak = 0
    for frame in frames {
        stars.step(frame: frame, elapsed: 1.0 / 120.0, cursorSize: 0.75, arrow: true)
        peak = max(peak, stars.visible.count)
        for star in stars.visible {
            try check(
                simd_length(star.offset) + star.radius < 150
                    && star.opacity >= 0
                    && star.opacity <= 1,
                "invalid star size or position"
            )
        }
    }
    try check(peak >= 4 && peak <= 9, "star pool peak \(peak)")
    try check(stars.visible.isEmpty, "star pool lifetime")

    let burst = FinderStars()
    burst.step(
        frame: FinderFrame(
            scale: 7,
            jelly: JellyPose(),
            active: true,
            emitStars: true,
            starOpacity: 1
        ),
        elapsed: 0.016,
        cursorSize: 3,
        arrow: true
    )
    try check(!burst.visible.isEmpty, "initial star burst")
    burst.step(frame: .rest, elapsed: 0.016, cursorSize: 3, arrow: true)
    try check(burst.visible.isEmpty, "stale particles")
}

func testFinderPersistence() throws {
    let old = try JSONDecoder().decode(CursorSettings.self, from: Data("{}".utf8))
    try checkEqual(old.finderZoom, 7, "finder zoom default")
    try check(old.finderStars, "finder stars default")
    try check(old.finderEnabled, "finder enabled default")
    try checkEqual(old.finderElasticity, 2, "finder elasticity default")

    var settings = old
    settings.finderZoom = 99
    settings.finderElasticity = 99
    settings.finderStars = false
    let normalized = settings.normalize()
    try checkEqual(normalized.finderZoom, 7, "finder zoom clamp")
    try checkEqual(normalized.finderElasticity, 3, "finder elasticity clamp")
    var negative = normalized
    negative.finderElasticity = -1
    try checkEqual(negative.normalize().finderElasticity, 1, "finder elasticity lower clamp")

    let saved = try JSONDecoder().decode(
        CursorSettings.self,
        from: JSONEncoder().encode(normalized)
    )
    let profiles = PresetProfiles(activeSettings: saved)
    for preset in CursorPreset.allCases {
        let restored = profiles.get(preset, globalSource: saved)
        try check(
            restored.finderZoom == 7
                && !restored.finderStars
                && restored.finderElasticity == 3,
            "preset lost finder preference"
        )
    }
}
