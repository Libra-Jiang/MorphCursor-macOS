import CoreGraphics
import CoreText
import Foundation
import MorphCursorCore

/// Renders the complete MorphCursor visual model into a logical, top-left
/// coordinate space. All positions, offsets and sizes use logical points.
public final class CursorSurface {
    private static let sqrt2Over2: CGFloat = 0.7071067811865476
    private static let handBaseControlPoints: [CGPoint] = [
        CGPoint(x: 0.0, y: 0.0),
        CGPoint(x: -1.6, y: 1.0),
        CGPoint(x: -1.6, y: 11.0),
        CGPoint(x: -5.4, y: 8.6),
        CGPoint(x: -6.9, y: 10.3),
        CGPoint(x: -2.0, y: 18.8),
        CGPoint(x: 0.8, y: 21.8),
        CGPoint(x: 9.4, y: 21.8),
        CGPoint(x: 11.3, y: 17.6),
        CGPoint(x: 11.9, y: 11.2),
        CGPoint(x: 9.8, y: 9.2),
        CGPoint(x: 7.9, y: 9.8),
        CGPoint(x: 7.4, y: 8.4),
        CGPoint(x: 5.2, y: 8.2),
        CGPoint(x: 4.7, y: 7.4),
        CGPoint(x: 2.0, y: 7.3),
        CGPoint(x: 1.6, y: 1.0)
    ]

    private static let starShape = RenderGeometry.starPath()
    private static let glintShape = RenderGeometry.glintPath()
    private static let starGoldGradient: CGGradient? = {
        let space = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        let colors = [
            RenderColor(
                red: 255.0 / 255,
                green: 246.0 / 255,
                blue: 143.0 / 255
            ).cgColor,
            RenderColor(
                red: 255.0 / 255,
                green: 175.0 / 255,
                blue: 54.0 / 255
            ).cgColor
        ] as CFArray
        return CGGradient(
            colorsSpace: space,
            colors: colors,
            locations: [0, 1]
        )
    }()

    private var settings: CursorSettings
    private var position: CGPoint = .zero
    private var state: CursorState = .arrow
    private var priorState: CursorState = .arrow
    private var velocity: SIMD2<Double> = .zero
    private let visualInertia = VisualInertia()
    private var inertiaAmount: SIMD2<Double> = .zero
    private var activeDragOffset: SIMD2<Double> = .zero
    private var stateTransitionProgress: Double = 1
    private let click = ClickFeedback()
    private var forbiddenShakeRemaining: Double = 0
    private var stateFoldAmount: CGFloat = 0
    private var animationSeconds: Double = 0
    private var finder: FinderFrame = .rest
    private let stars = FinderStars()
    private var isVisible: Bool = false
    private var framesPerSecond: Double = 0
    private var updateMilliseconds: Double = 0
    private var renderStartedAt: Date?
    private var renderedFrameCount: Int64 = 0
    private var totalUpdateMilliseconds: Double = 0

    private var accent = RenderColor(red: 0.44, green: 0.96, blue: 0.82)
    private var rightClick = RenderColor(red: 1.0, green: 0.60, blue: 0.48)
    private var outline = RenderColor(hex: "#E10A0F14")!
    private var middlePress = RenderColor(red: 0.72, green: 0.78, blue: 0.65)
    private var leftPressGradient: CGGradient?
    private var rightPressGradient: CGGradient?
    private var glowColor: RenderColor?
    private var glowWidth: CGFloat = 0

    public var currentState: CursorState { state }
    public var previousState: CursorState { priorState }
    public var transitionProgress: Double { stateTransitionProgress }
    public var leftPressAmount: Double { click.left }
    public var rightPressAmount: Double { click.right }
    public var middlePressAmount: Double { click.middle }
    public var visible: Bool { isVisible }
    public var visibleStarCount: Int { stars.visible.count }
    public var onNeedsDisplay: (() -> Void)?

    public var isAnimating: Bool {
        finder.active
            || stateTransitionProgress < 0.999
            || !visualInertia.isSettled()
            || click.isAnimating
            || forbiddenShakeRemaining > 0.001
            || state == .wait
            || state == .appStarting
    }

    public init(settings: CursorSettings = CursorSettings()) {
        self.settings = settings.normalize()
        buildResources()
    }

    public func configure(settings: CursorSettings) {
        applySettings(settings)
    }

    public func configure(_ settings: CursorSettings) {
        applySettings(settings)
    }

    public func applySettings(_ newSettings: CursorSettings) {
        let normalized = newSettings.normalize()
        if settings.leftButtonAnimation != normalized.leftButtonAnimation
            || settings.middleButtonAnimation != normalized.middleButtonAnimation
            || settings.rightButtonAnimation != normalized.rightButtonAnimation {
            click.reset()
        } else if settings.baseStyle != normalized.baseStyle
            || (state == .link && settings.linkStyle != normalized.linkStyle) {
            click.onShapeChanged()
        }
        settings = normalized
        if settings.leftButtonAnimation == .none {
            forbiddenShakeRemaining = 0
        }
        buildResources()
        onNeedsDisplay?()
    }

    public func setVisible(_ visible: Bool) {
        guard isVisible != visible else {
            return
        }
        isVisible = visible
        if !visible {
            setFinder(.rest)
            visualInertia.reset()
            inertiaAmount = .zero
            activeDragOffset = .zero
            forbiddenShakeRemaining = 0
            click.reset()
        }
        onNeedsDisplay?()
    }

    public func setDiagnostics(_ visible: Bool) {
        var updated = settings
        updated.showDiagnostics = visible
        applySettings(updated)
    }

    public func triggerForbiddenFeedback() {
        if settings.leftButtonAnimation != .none {
            forbiddenShakeRemaining = 0.18
        }
        onNeedsDisplay?()
    }

    public func setFinder(_ frame: FinderFrame) {
        if !frame.active {
            stars.reset()
        }
        finder = frame
        onNeedsDisplay?()
    }

    public func cancelFinder() {
        setFinder(.rest)
        visualInertia.reset()
        inertiaAmount = .zero
        activeDragOffset = .zero
    }

    public func resetNativeFrame(state: CursorState) {
        setVisible(false)
        priorState = state
        self.state = state
        stateTransitionProgress = 1
    }

    /// Updates one animation frame. `position` is the pointer hotspot in the
    /// same top-left logical coordinate space used by `render`.
    public func updateCursor(
        at position: CGPoint,
        state: CursorState,
        leftPressed: Bool,
        rightPressed: Bool,
        middlePressed: Bool = false,
        deltaSeconds: Double,
        velocity: SIMD2<Double>,
        framesPerSecond: Double,
        updateMilliseconds: Double
    ) {
        let delta = min(max(deltaSeconds, 0), 0.05)
        self.position = position
        if finder.active {
            stars.step(
                frame: finder,
                elapsed: deltaSeconds,
                cursorSize: settings.cursorSize,
                arrow: state == .arrow && settings.baseStyle != .dot
            )
        }
        self.velocity = velocity
        inertiaAmount = visualInertia.step(
            pointerVelocity: velocity,
            deltaSeconds: delta,
            responseSpeed: settings.inertiaSpeed
        )
        activeDragOffset = settings.velocityStretchStrength > 0.001
            ? VisualInertia.resolveAnchoredDrag(
                lagAmount: inertiaAmount,
                strength: settings.velocityStretchStrength
            )
            : .zero
        self.framesPerSecond = framesPerSecond
        self.updateMilliseconds = updateMilliseconds
        isVisible = true
        animationSeconds += delta

        let shapeChanged = state != self.state
        if shapeChanged {
            if state == priorState && stateTransitionProgress < 1 {
                (priorState, self.state) = (self.state, state)
                stateTransitionProgress = min(max(1 - stateTransitionProgress, 0), 1)
            } else {
                priorState = stateTransitionProgress < 0.5 ? priorState : self.state
                self.state = state
                stateTransitionProgress = 0
            }
        } else {
            stateTransitionProgress = min(
                1,
                stateTransitionProgress + delta * settings.transitionSpeed
            )
        }

        click.step(
            left: leftPressed,
            right: rightPressed,
            middle: middlePressed,
            delta: delta,
            settings: settings,
            state: self.state
        )
        if shapeChanged {
            click.onShapeChanged()
        }

        if forbiddenShakeRemaining > 0 {
            forbiddenShakeRemaining = max(0, forbiddenShakeRemaining - delta)
        }
        onNeedsDisplay?()
    }

    public func updateCursor(
        position: CGPoint,
        state: CursorState,
        leftPressed: Bool,
        rightPressed: Bool,
        middlePressed: Bool = false,
        deltaSeconds: Double,
        velocity: SIMD2<Double>,
        framesPerSecond: Double,
        updateMilliseconds: Double
    ) {
        updateCursor(
            at: position,
            state: state,
            leftPressed: leftPressed,
            rightPressed: rightPressed,
            middlePressed: middlePressed,
            deltaSeconds: deltaSeconds,
            velocity: velocity,
            framesPerSecond: framesPerSecond,
            updateMilliseconds: updateMilliseconds
        )
    }

    public var hasHybridEffects: Bool {
        isVisible && (settings.showDiagnostics || finder.active || click.isAnimating
            || max(click.left, click.right, click.middle) > 0.01
            || (settings.velocityStretchStrength > 0 && hypot(velocity.x, velocity.y) > 1))
    }

    public func renderHybridEffects(in context: CGContext, canvasSize: CGSize) {
        guard isVisible else { return }
        context.withSavedState {
            context.translateBy(x: 0, y: canvasSize.height)
            context.scaleBy(x: 1, y: -1)
            if settings.showDiagnostics {
                drawDiagnostics(in: context, canvasSize: canvasSize)
            }
            let press = CGFloat(max(click.left, click.right, click.middle))
            let color = click.right > click.left ? rightClick : (click.middle > click.left ? middlePress : accent)
            let zoom = finder.active ? CGFloat(finder.scale) : 1
            let size = CGFloat(settings.cursorSize)
            let speed = hypot(velocity.x, velocity.y)
            let stretch = min(1, CGFloat(speed / 1600 * settings.velocityStretchStrength))
            if speed > 1 && stretch > 0.01 && !finder.active {
                let direction = CGPoint(x: velocity.x / speed, y: velocity.y / speed)
                context.setLineCap(.round)
                for index in 1...6 {
                    let fraction = CGFloat(index) / 6
                    let distance = size * (9 + stretch * 40 * fraction)
                    let radius = size * (1 - fraction * 0.7) * 3
                    let center = CGPoint(
                        x: position.x - direction.x * distance,
                        y: position.y - direction.y * distance
                    )
                    context.setFillColor(accent.withAlpha(stretch * (1 - fraction * 0.8)).cgColor)
                    context.fillEllipse(in: CGRect(
                        x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius
                    ))
                }
            }
            if finder.active {
                drawStars(in: context)
            }
            let opacity = min(1, max(press, (zoom - 1) * 0.75))
            if opacity > 0.01 {
                let radius = size * (14 * zoom + 6 * press)
                let ring = CGRect(x: position.x - radius, y: position.y - radius,
                                  width: radius * 2, height: radius * 2)
                context.setLineWidth(4 * size)
                context.setStrokeColor(outline.withAlpha(opacity * 0.65).cgColor)
                context.strokeEllipse(in: ring)
                context.setLineWidth(2 * size)
                context.setStrokeColor(color.withAlpha(opacity).cgColor)
                context.strokeEllipse(in: ring)
            }
        }
    }

    public func render(
        in context: CGContext,
        canvasSize: CGSize,
        includeStars: Bool = true
    ) {
        context.withSavedState {
            context.translateBy(x: 0, y: canvasSize.height)
            context.scaleBy(x: 1, y: -1)
            renderContent(in: context, canvasSize: canvasSize, includeStars: includeStars)
        }
    }

    /// Renders into a context that already uses top-left logical coordinates.
    /// Call `render(in:canvasSize:includeStars:)` for a standard bottom-left
    /// AppKit/CoreGraphics context.
    public func renderContent(
        in context: CGContext,
        canvasSize: CGSize,
        includeStars: Bool = true
    ) {
        if settings.showDiagnostics {
            drawDiagnostics(in: context, canvasSize: canvasSize)
        }
        guard isVisible else {
            return
        }
        if renderStartedAt == nil {
            renderStartedAt = Date()
        }
        renderedFrameCount += 1
        totalUpdateMilliseconds += updateMilliseconds

        var savedStateDepth = 0
        if finder.active {
            if includeStars {
                drawStars(in: context)
            }
            context.saveGState()
            savedStateDepth += 1
            let tip = hasInsetTip ? CGFloat(settings.cursorSize) : 0
            context.translateBy(x: -tip, y: -tip)
            context.scaleAbout(position, x: CGFloat(finder.scale), y: CGFloat(finder.scale))
        }

        let hasShake = forbiddenShakeRemaining > 0.001 && state == .forbidden
        if hasShake {
            context.saveGState()
            savedStateDepth += 1
            let elapsed = 0.18 - forbiddenShakeRemaining
            let decay = forbiddenShakeRemaining / 0.18
            let shakeX = sin(elapsed * .pi * 24) * 2.2 * decay
            context.translateBy(x: CGFloat(shakeX), y: 0)
        }

        let arrowRotation: Double
        if settings.baseStyle == .cutArrow
            || settings.baseStyle == .adaptiveArrow
            || settings.baseStyle == .windowsArrow,
           state == .arrow || state == .unknown {
            arrowRotation = click.arrowDeflection * 6
        } else {
            arrowRotation = 0
        }
        if abs(arrowRotation) > 0.01 {
            context.saveGState()
            savedStateDepth += 1
            let pivot = settings.baseStyle == .cutArrow
                ? lerp(
                    position,
                    deformTipPoint(offset(1, 1)),
                    CGFloat(settings.cursorSize * click.middleScale)
                )
                : position
            context.rotate(radians: CGFloat(arrowRotation) * .pi / 180, about: pivot)
        }

        var pressScale = CGFloat(click.middleScale)
        let shapeHandlesPress: Bool
        switch state {
        case .arrow, .unknown:
            shapeHandlesPress = settings.baseStyle != .dot
        case .link:
            shapeHandlesPress = settings.linkStyle == .hand
        default:
            shapeHandlesPress = false
        }
        if !shapeHandlesPress {
            let leftScale = 1 - CGFloat(click.leftDeformation)
                * (settings.baseStyle == .chevron ? 0.12 : 0.08)
            let rightScale = 1 + CGFloat(click.rightDeformation)
                * (settings.baseStyle == .dot ? 0.05 : 0.04)
            pressScale *= leftScale * rightScale
        }
        let transition = smoothStep(CGFloat(stateTransitionProgress))

        if stateTransitionProgress < 1 {
            if !tryDrawSemanticTransition(
                in: context,
                from: priorState,
                to: state,
                progress: transition,
                scale: pressScale
            ) {
                let firstHalf = transition < 0.5
                drawTransitionState(
                    in: context,
                    state: firstHalf ? priorState : state,
                    scale: pressScale,
                    foldAmount: firstHalf
                        ? smoothStep(transition * 2)
                        : smoothStep((1 - transition) * 2)
                )
            }
        } else {
            drawTransitionState(in: context, state: state, scale: pressScale)
        }

        while savedStateDepth > 0 {
            context.restoreGState()
            savedStateDepth -= 1
        }
    }

    public func renderContent(
        in context: CGContext,
        includeStars: Bool = true
    ) {
        renderContent(
            in: context,
            canvasSize: .zero,
            includeStars: includeStars
        )
    }

    public var metrics: RendererMetrics {
        let elapsed = max(
            Date().timeIntervalSince(renderStartedAt ?? Date()),
            0.001
        )
        let averageUpdate = renderedFrameCount == 0
            ? updateMilliseconds
            : totalUpdateMilliseconds / Double(renderedFrameCount)
        return RendererMetrics(
            renderer: "CoreGraphics layered renderer / adaptive idle-aware loop",
            renderedFrames: renderedFrameCount,
            elapsedSeconds: elapsed,
            effectiveFramesPerSecond: Double(renderedFrameCount) / elapsed,
            averageUpdateMilliseconds: averageUpdate,
            configuredRefreshRate: settings.refreshRate
        )
    }

    private func buildResources() {
        let colors = CursorColors.resolve(settings)
        accent = RenderColor(hex: colors.fill)
            ?? RenderColor(red: 0.44, green: 0.96, blue: 0.82)
        rightClick = RenderColor(hex: settings.rightClickColor)
            ?? RenderColor(red: 1.0, green: 0.60, blue: 0.48)
        outline = RenderColor(hex: colors.outline)
            ?? RenderColor(hex: "#E10A0F14")!
        middlePress = accent.blended(with: rightClick, amount: 0.5)
        leftPressGradient = makePressGradient()
        rightPressGradient = makePressGradient()
        if settings.glowStrength > 0.01 {
            let alpha = min(max(20 + settings.glowStrength * 35, 0), 110) / 255
            glowColor = accent.withAlpha(CGFloat(alpha))
            glowWidth = CGFloat(4 + settings.glowStrength * 4)
        } else {
            glowColor = nil
            glowWidth = 0
        }
    }

    private func makePressGradient() -> CGGradient? {
        let middle = accent.blended(with: rightClick, amount: 0.52)
        let colors = [accent.cgColor, middle.cgColor, rightClick.cgColor] as CFArray
        let locations: [CGFloat] = [0, 0.48, 1]
        let space = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        return CGGradient(colorsSpace: space, colors: colors, locations: locations)
    }

    public func drawStars(
        in context: CGContext,
        before: Double = .infinity,
        after: Double = .infinity
    ) {
        for star in stars.visible {
            let radius = CGFloat(star.radius)
            let margin = radius * 1.5 + 2
            func fit(_ value: Double) -> CGFloat {
                let lower = min(0, margin - CGFloat(before))
                let upper = max(0, CGFloat(after) - margin)
                return min(max(CGFloat(value), lower), upper)
            }
            context.withSavedState {
                context.setAlpha(CGFloat(star.opacity))
                context.translateBy(
                    x: position.x + fit(star.offset.x),
                    y: position.y + fit(star.offset.y)
                )
                context.rotate(by: CGFloat(star.angle) * .pi / 180)
                context.scaleBy(x: radius, y: radius)
                let shape = star.style == 0 ? Self.starShape : Self.glintShape
                context.stroke(
                    shape,
                    color: RenderColor(
                        red: 255.0 / 255,
                        green: 253.0 / 255,
                        blue: 221.0 / 255,
                        alpha: 180.0 / 255
                    ),
                    width: 0.36
                )
                let edge = RenderColor(
                    red: 143.0 / 255,
                    green: 84.0 / 255,
                    blue: 23.0 / 255,
                    alpha: 220.0 / 255
                )
                if star.style == 1 {
                    context.fill(
                        shape,
                        color: RenderColor(
                            red: 255.0 / 255,
                            green: 252.0 / 255,
                            blue: 221.0 / 255
                        )
                    )
                } else if let gold = Self.starGoldGradient {
                    context.fillGradient(
                        shape,
                        gradient: gold,
                        alpha: 1,
                        from: CGPoint(x: 0, y: -1),
                        to: CGPoint(x: 0, y: 1)
                    )
                } else {
                    context.fill(
                        shape,
                        color: RenderColor(red: 1, green: 0.72, blue: 0.25)
                    )
                }
                context.stroke(shape, color: edge, width: 0.135)
            }
        }
    }

    private func drawDiagnostics(in context: CGContext, canvasSize: CGSize) {
        let text = "MorphCursor / \(settings.preset.rawValue)\n\(state.rawValue)  \(Int(framesPerSecond.rounded())) FPS  \(String(format: "%.2f", updateMilliseconds)) ms"
        let font = CTFontCreateWithName("Helvetica Neue" as CFString, 12, nil)
        let textColor = RenderColor(
            red: 245.0 / 255,
            green: 248.0 / 255,
            blue: 250.0 / 255,
            alpha: 235.0 / 255
        )
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor.cgColor
        ]
        let lines = text.components(separatedBy: "\n").map {
            CTLineCreateWithAttributedString(
                NSAttributedString(string: $0, attributes: attributes)
            )
        }
        var widths: [CGFloat] = []
        var ascents: [CGFloat] = []
        var descents: [CGFloat] = []
        var leadings: [CGFloat] = []
        for line in lines {
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(
                line,
                &ascent,
                &descent,
                &leading
            ))
            widths.append(width)
            ascents.append(ascent)
            descents.append(descent)
            leadings.append(leading)
        }
        let lineHeight = max(
            1,
            (ascents.max() ?? 12) + (descents.max() ?? 3) + (leadings.max() ?? 0)
        )
        let contentWidth = widths.max() ?? 0
        let contentHeight = lineHeight * CGFloat(lines.count)
        let backgroundRect = CGRect(
            x: 14,
            y: 14,
            width: contentWidth + 20,
            height: contentHeight + 14
        )
        context.fill(
            RenderGeometry.roundedRect(backgroundRect, radius: 8),
            color: RenderColor(
                red: 15.0 / 255,
                green: 20.0 / 255,
                blue: 26.0 / 255,
                alpha: 205.0 / 255
            )
        )
        context.withSavedState {
            context.translateBy(x: 24, y: 21)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            for (index, line) in lines.enumerated() {
                context.textPosition = CGPoint(
                    x: 0,
                    y: -(ascents[index] + CGFloat(index) * lineHeight)
                )
                CTLineDraw(line, context)
            }
        }
    }

    private func drawTransitionState(
        in context: CGContext,
        state: CursorState,
        scale: CGFloat,
        foldAmount: CGFloat = 0
    ) {
        context.withSavedState {
            context.scaleAbout(
                position,
                x: CGFloat(settings.cursorSize) * scale,
                y: CGFloat(settings.cursorSize) * scale
            )
            stateFoldAmount = foldAmount
            drawState(in: context, state: state)
            stateFoldAmount = 0
        }
    }

    private func tryDrawSemanticTransition(
        in context: CGContext,
        from: CursorState,
        to: CursorState,
        progress: CGFloat,
        scale: CGFloat
    ) -> Bool {
        context.saveGState()
        context.scaleAbout(
            position,
            x: CGFloat(settings.cursorSize) * scale,
            y: CGFloat(settings.cursorSize) * scale
        )
        let handled = drawSemanticTransition(
            in: context,
            from: from,
            to: to,
            progress: progress
        )
        context.restoreGState()
        return handled
    }

    private func drawSemanticTransition(
        in context: CGContext,
        from: CursorState,
        to: CursorState,
        progress: CGFloat
    ) -> Bool {
        if isArrowState(from) && to == .link {
            drawArrowLinkMorph(in: context, linkAmount: progress)
        } else if from == .link && isArrowState(to) {
            drawArrowLinkMorph(in: context, linkAmount: 1 - progress)
        } else if from == .link && to == .text {
            drawLinkTextMorph(in: context, textAmount: progress)
        } else if from == .text && to == .link {
            drawLinkTextMorph(in: context, textAmount: 1 - progress)
        } else if isArrowState(from) && to == .crosshair {
            drawArrowRadialMorph(in: context, radialAmount: progress, radialState: .crosshair)
        } else if from == .crosshair && isArrowState(to) {
            drawArrowRadialMorph(in: context, radialAmount: 1 - progress, radialState: .crosshair)
        } else if isArrowState(from) && to == .forbidden {
            drawArrowRadialMorph(in: context, radialAmount: progress, radialState: .forbidden)
        } else if from == .forbidden && isArrowState(to) {
            drawArrowRadialMorph(in: context, radialAmount: 1 - progress, radialState: .forbidden)
        } else if from == .link && to == .crosshair {
            drawLinkCrosshairMorph(in: context, crosshairAmount: progress)
        } else if from == .crosshair && to == .link {
            drawLinkCrosshairMorph(in: context, crosshairAmount: 1 - progress)
        } else if from == .link && to == .forbidden {
            drawLinkForbiddenMorph(in: context, forbiddenAmount: progress)
        } else if from == .forbidden && to == .link {
            drawLinkForbiddenMorph(in: context, forbiddenAmount: 1 - progress)
        } else if from == .crosshair && to == .forbidden {
            drawCrosshairForbiddenMorph(in: context, forbiddenAmount: progress)
        } else if from == .forbidden && to == .crosshair {
            drawCrosshairForbiddenMorph(in: context, forbiddenAmount: 1 - progress)
        } else if isArrowState(from) && to == .appStarting {
            drawArrowAppStartingMorph(in: context, appStartingAmount: progress)
        } else if from == .appStarting && isArrowState(to) {
            drawArrowAppStartingMorph(in: context, appStartingAmount: 1 - progress)
        } else if isArrowState(from) && to == .help {
            drawArrowHelpMorph(in: context, helpAmount: progress)
        } else if from == .help && isArrowState(to) {
            drawArrowHelpMorph(in: context, helpAmount: 1 - progress)
        } else if from == .wait && to == .appStarting {
            drawWaitAppStartingMorph(in: context, appStartingAmount: progress)
        } else if from == .appStarting && to == .wait {
            drawWaitAppStartingMorph(in: context, appStartingAmount: 1 - progress)
        } else if let fromAngle = resizeAngle(for: from),
                  let toAngle = resizeAngle(for: to) {
            drawResize(in: context, angle: lerpAngle(fromAngle, toAngle, progress))
        } else {
            return false
        }
        return true
    }

    private func drawArrowLinkMorph(in context: CGContext, linkAmount: CGFloat) {
        let amount = smoothStep(linkAmount)
        if settings.linkStyle == .hand {
            drawArrowHandMorph(in: context, handAmount: amount)
            return
        }

        if settings.baseStyle == .dot {
            let radius = lerp(4, 8, amount)
            let path = CGMutablePath()
            appendStretchedEllipseFigure(to: path, radiusX: radius, radiusY: radius)
            drawLayeredStrokeGeometry(in: context, path: path)
            let fillRadius = 4 * (1 - amount)
            if fillRadius > 0.01 {
                let rect = CGRect(
                    x: position.x - fillRadius,
                    y: position.y - fillRadius,
                    width: fillRadius * 2,
                    height: fillRadius * 2
                )
                context.fill(CGPath(ellipseIn: rect, transform: nil), color: accent)
            }
            return
        }

        if settings.baseStyle == .chevron {
            drawChevronLinkMorph(in: context, linkAmount: amount)
            return
        }

        let arrowPoints: [CGPoint] = settings.baseStyle == .windowsArrow
            ? [
                offset(0, 0),
                offset(0.5, 20),
                offset(5, 15),
                offset(8, 22),
                offset(12, 20),
                offset(9, 13),
                offset(17, 13)
            ]
            : [
                offset(1, 1),
                offset(5, 18),
                offset(9, 11),
                offset(17, 10)
            ]
        drawFilledArrowLinkMorph(
            in: context,
            arrowPoints: arrowPoints,
            linkAmount: amount
        )
    }

    private func drawArrowHandMorph(in context: CGContext, handAmount: CGFloat) {
        let handPoints = buildHandContourPoints(leftPress: 0, rightPress: 0)
        let samples = 48
        var morphPoints: [CGPoint] = []
        morphPoints.reserveCapacity(samples)

        if settings.baseStyle == .chevron {
            let chevronSpine = [
                offset(1, 1),
                offset(6, 16),
                offset(10, 13),
                offset(14, 10)
            ]
            for index in 0..<samples {
                let amount = CGFloat(index) / CGFloat(samples)
                let fromPoint = deformTipPoint(
                    RenderGeometry.samplePolygon(chevronSpine, at: Double(amount))
                )
                let toPoint = RenderGeometry.samplePolygon(handPoints, at: Double(amount))
                morphPoints.append(lerp(fromPoint, toPoint, handAmount))
            }

            let geometry = RenderGeometry.polyline(morphPoints, closed: true)
            drawGlow(in: context, path: geometry)
            context.stroke(geometry, color: outline, width: outlineWidth)
            let fillScale = smoothStep(min(max((handAmount - 0.12) / 0.88, 0), 1))
            if fillScale > 0.01 {
                context.fill(geometry, color: accent, alpha: fillScale)
            }
            if handAmount < 0.99 {
                context.stroke(
                    geometry,
                    color: accent,
                    width: accentWidth,
                    alpha: 1 - handAmount
                )
            }
            return
        }

        let basePolygon: [CGPoint]
        if settings.baseStyle == .dot {
            let dotSamples = 24
            basePolygon = (0..<dotSamples).map { index in
                let angle = -Double.pi / 2
                    + Double(index) * (Double.pi * 2 / Double(dotSamples))
                return deformRadialPoint(offset(
                    cos(angle) * 4.2,
                    sin(angle) * 4.2
                ))
            }
        } else if settings.baseStyle == .windowsArrow {
            basePolygon = [
                deformTipPoint(offset(0, 0)),
                deformTipPoint(offset(0.5, 20)),
                deformTipPoint(offset(5, 15)),
                deformTipPoint(offset(8, 22)),
                deformTipPoint(offset(12, 20)),
                deformTipPoint(offset(9, 13)),
                deformTipPoint(offset(17, 13))
            ]
        } else {
            basePolygon = [
                deformTipPoint(offset(1, 1)),
                deformTipPoint(offset(5, 18)),
                deformTipPoint(offset(9, 11)),
                deformTipPoint(offset(17, 10))
            ]
        }

        for index in 0..<samples {
            let amount = CGFloat(index) / CGFloat(samples)
            let fromPoint = RenderGeometry.samplePolygon(basePolygon, at: Double(amount))
            let toPoint = RenderGeometry.samplePolygon(handPoints, at: Double(amount))
            morphPoints.append(lerp(fromPoint, toPoint, handAmount))
        }

        let morphed = RenderGeometry.polyline(morphPoints, closed: true)
        drawGlow(in: context, path: morphed)
        context.stroke(morphed, color: outline, width: outlineWidth)
        context.fill(morphed, color: accent)
    }

    private func drawChevronLinkMorph(in context: CGContext, linkAmount: CGFloat) {
        let samples = 40
        var points: [CGPoint] = []
        points.reserveCapacity(samples + 1)
        let arcAmount = smoothStep(min(max(linkAmount / 0.55, 0), 1))
        let closeAmount = smoothStep(min(max((linkAmount - 0.55) / 0.45, 0), 1))
        let sweep = lerp(242, 360, closeAmount)
        let start = 149 - (sweep - 242) * 0.5

        for index in 0...samples {
            let amount = CGFloat(index) / CGFloat(samples)
            let chevronPoint: CGPoint
            if amount <= 0.5 {
                chevronPoint = lerp(
                    deformTipPoint(offset(6, 16)),
                    deformTipPoint(offset(1, 1)),
                    amount * 2
                )
            } else {
                chevronPoint = lerp(
                    deformTipPoint(offset(1, 1)),
                    deformTipPoint(offset(14, 10)),
                    (amount - 0.5) * 2
                )
            }
            let angle = (start + sweep * amount) * .pi / 180
            let arcPoint = deformRadialPoint(offset(
                cos(angle) * 8,
                sin(angle) * 8
            ))
            points.append(lerp(chevronPoint, arcPoint, arcAmount))
        }

        let geometry = RenderGeometry.polyline(points, closed: false)
        drawLayeredStrokeGeometry(in: context, path: geometry)
    }

    private func drawFilledArrowLinkMorph(
        in context: CGContext,
        arrowPoints: [CGPoint],
        linkAmount: CGFloat
    ) {
        let samples = 48
        var outlinePoints: [CGPoint] = []
        outlinePoints.reserveCapacity(samples)
        let firstOffset = CGPoint(
            x: arrowPoints[0].x - position.x,
            y: arrowPoints[0].y - position.y
        )
        let startAngle = atan2(firstOffset.y, firstOffset.x)
        for index in 0..<samples {
            let amount = CGFloat(index) / CGFloat(samples)
            let arrowPoint = deformTipPoint(
                RenderGeometry.samplePolygon(arrowPoints, at: Double(amount))
            )
            let angle = startAngle + amount * .pi * 2
            let circlePoint = deformRadialPoint(offset(
                cos(angle) * 8,
                sin(angle) * 8
            ))
            outlinePoints.append(lerp(arrowPoint, circlePoint, linkAmount))
        }

        let outlinePath = RenderGeometry.polyline(outlinePoints, closed: true)
        let fillScale = 1 - smoothStep(min(max((linkAmount - 0.08) / 0.92, 0), 1))
        if fillScale > 0.005 {
            let fillPoints = outlinePoints.map { lerp(position, $0, fillScale) }
            context.fill(RenderGeometry.polyline(fillPoints, closed: true), color: accent)
        }

        drawGlow(in: context, path: outlinePath)
        context.stroke(outlinePath, color: outline, width: outlineWidth)
        if linkAmount > 0.001 {
            context.stroke(
                outlinePath,
                color: accent,
                width: accentWidth * linkAmount
            )
        }
    }

    private func drawLinkTextMorph(in context: CGContext, textAmount: CGFloat) {
        let amount = smoothStep(textAmount)
        if settings.linkStyle == .hand {
            let handPoints = buildHandContourPoints(leftPress: 0, rightPress: 0)
            let beamSpine = [offset(0, -11), offset(0, 11)]
            let samples = 36
            var morphPoints: [CGPoint] = []
            morphPoints.reserveCapacity(samples)
            for index in 0..<samples {
                let t = CGFloat(index) / CGFloat(samples)
                let fromPoint = RenderGeometry.samplePolygon(handPoints, at: Double(t))
                let toPoint = t <= 0.5
                    ? lerp(beamSpine[0], beamSpine[1], t * 2)
                    : lerp(beamSpine[1], beamSpine[0], (t - 0.5) * 2)
                morphPoints.append(lerp(fromPoint, toPoint, amount))
            }

            if amount < 0.72 {
                let handGeometry = RenderGeometry.polyline(morphPoints, closed: true)
                drawGlow(in: context, path: handGeometry)
                context.stroke(handGeometry, color: outline, width: outlineWidth)
                let fillOpacity = 1 - smoothStep(min(max(amount / 0.72, 0), 1))
                if fillOpacity > 0.01 {
                    context.fill(handGeometry, color: accent, alpha: fillOpacity)
                }
            }

            let lineOpacity = smoothStep(min(max((amount - 0.35) / 0.65, 0), 1))
            if lineOpacity > 0.01 {
                let serifWidth = 2.4 * smoothStep(min(max((amount - 0.55) / 0.45, 0), 1))
                let topY = lerp(0, -11, amount)
                let bottomY = lerp(20, 11, amount)
                let beamGeometry = createTextGeometry(
                    topY: topY,
                    bottomY: bottomY,
                    serifHalfWidth: serifWidth
                )
                context.saveGState()
                context.setAlpha(lineOpacity)
                drawLayeredStrokeGeometry(in: context, path: beamGeometry)
                context.restoreGState()
            }
            return
        }

        let radiusX = lerp(8, 0, amount)
        let radiusY = lerp(8, 11, amount)
        let serifHalfWidth = 2.4 * smoothStep(min(max((amount - 0.55) / 0.45, 0), 1))
        let geometry = CGMutablePath()
        if radiusX > 0.4 {
            appendStretchedEllipseFigure(
                to: geometry,
                radiusX: radiusX,
                radiusY: radiusY
            )
        } else {
            geometry.move(to: offset(0, -radiusY))
            geometry.addLine(to: offset(0, radiusY))
        }
        if serifHalfWidth > 0.01 {
            geometry.move(to: offset(-serifHalfWidth, -radiusY))
            geometry.addLine(to: offset(serifHalfWidth, -radiusY))
            geometry.move(to: offset(-serifHalfWidth, radiusY))
            geometry.addLine(to: offset(serifHalfWidth, radiusY))
        }
        drawLayeredStrokeGeometry(in: context, path: geometry)
    }

    private func drawArrowRadialMorph(
        in context: CGContext,
        radialAmount: CGFloat,
        radialState: CursorState
    ) {
        if settings.baseStyle == .dot {
            if radialState == .crosshair {
                drawDotCrosshairMorph(in: context, crosshairAmount: radialAmount)
                return
            }
            if radialState == .forbidden {
                drawDotForbiddenMorph(in: context, forbiddenAmount: radialAmount)
                return
            }
        }

        if radialAmount < 0.5 {
            let contraction = smoothStep(radialAmount * 2)
            let scale = lerp(1, 0.12, contraction)
            context.withSavedState {
                context.scaleAbout(position, x: scale, y: scale)
                drawBaseStyle(in: context)
            }
            return
        }

        let expansion = smoothStep((radialAmount - 0.5) * 2)
        let scale = lerp(0.12, 1, expansion)
        context.withSavedState {
            context.scaleAbout(position, x: scale, y: scale)
            switch radialState {
            case .crosshair:
                drawCrosshair(in: context)
            case .forbidden:
                drawForbidden(in: context)
            default:
                drawLink(in: context)
            }
        }
    }

    private func drawDotCrosshairMorph(
        in context: CGContext,
        crosshairAmount: CGFloat
    ) {
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: 4, radiusY: 4)
        appendCrosshairArms(to: geometry, amount: crosshairAmount)
        drawLayeredStrokeGeometry(in: context, path: geometry)

        if crosshairAmount < 0.999 {
            let rect = CGRect(
                x: position.x - 4,
                y: position.y - 4,
                width: 8,
                height: 8
            )
            context.fill(
                CGPath(ellipseIn: rect, transform: nil),
                color: accent,
                alpha: 1 - crosshairAmount
            )
        }
    }

    private func drawDotForbiddenMorph(
        in context: CGContext,
        forbiddenAmount: CGFloat
    ) {
        let radius = lerp(4, 9, forbiddenAmount)
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: radius, radiusY: radius)
        appendForbiddenSlash(
            to: geometry,
            ringRadius: radius,
            amount: forbiddenAmount
        )
        drawLayeredStrokeGeometry(in: context, path: geometry)

        if forbiddenAmount < 0.999 {
            let rect = CGRect(
                x: position.x - radius,
                y: position.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.fill(
                CGPath(ellipseIn: rect, transform: nil),
                color: accent,
                alpha: 1 - forbiddenAmount
            )
        }
    }

    private func drawLinkCrosshairMorph(
        in context: CGContext,
        crosshairAmount: CGFloat
    ) {
        if settings.linkStyle == .hand {
            drawHandRadialMorph(
                in: context,
                radialAmount: crosshairAmount,
                radialState: .crosshair
            )
            return
        }

        let radius = lerp(8, 4, crosshairAmount)
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: radius, radiusY: radius)
        appendCrosshairArms(to: geometry, amount: crosshairAmount)
        drawLayeredStrokeGeometry(in: context, path: geometry)
    }

    private func drawLinkForbiddenMorph(
        in context: CGContext,
        forbiddenAmount: CGFloat
    ) {
        if settings.linkStyle == .hand {
            drawHandRadialMorph(
                in: context,
                radialAmount: forbiddenAmount,
                radialState: .forbidden
            )
            return
        }

        let radius = lerp(8, 9, forbiddenAmount)
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: radius, radiusY: radius)
        appendForbiddenSlash(
            to: geometry,
            ringRadius: radius,
            amount: forbiddenAmount
        )
        drawLayeredStrokeGeometry(in: context, path: geometry)
    }

    private func drawHandRadialMorph(
        in context: CGContext,
        radialAmount: CGFloat,
        radialState: CursorState
    ) {
        if radialAmount < 0.5 {
            let contraction = smoothStep(radialAmount * 2)
            let scale = lerp(1, 0.14, contraction)
            context.withSavedState {
                context.scaleAbout(position, x: scale, y: scale)
                drawHand(in: context)
            }
            return
        }

        let expansion = smoothStep((radialAmount - 0.5) * 2)
        let scale = lerp(0.14, 1, expansion)
        context.withSavedState {
            context.scaleAbout(position, x: scale, y: scale)
            if radialState == .crosshair {
                drawCrosshair(in: context)
            } else {
                drawForbidden(in: context)
            }
        }
    }

    private func drawCrosshairForbiddenMorph(
        in context: CGContext,
        forbiddenAmount: CGFloat
    ) {
        let radius = lerp(4, 9, forbiddenAmount)
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: radius, radiusY: radius)
        appendCrosshairArms(to: geometry, amount: 1 - forbiddenAmount)
        appendForbiddenSlash(
            to: geometry,
            ringRadius: radius,
            amount: forbiddenAmount
        )
        drawLayeredStrokeGeometry(in: context, path: geometry)
    }

    private func drawArrowAppStartingMorph(
        in context: CGContext,
        appStartingAmount: CGFloat
    ) {
        drawBaseStyle(in: context)
        if appStartingAmount <= 0.001 {
            return
        }
        context.withSavedState {
            context.setAlpha(appStartingAmount)
            drawSpinningLine(
                in: context,
                center: deformTipPoint(offset(17, -4)),
                innerRadius: 1.5,
                outerRadius: lerp(1.8, 7, appStartingAmount),
                phaseDegrees: 35
            )
        }
    }

    private func drawArrowHelpMorph(
        in context: CGContext,
        helpAmount: CGFloat
    ) {
        drawBaseStyle(in: context)
        if helpAmount <= 0.001 {
            return
        }
        context.withSavedState {
            context.setAlpha(helpAmount)
            context.scaleAbout(
                CGPoint(x: position.x + 17, y: position.y - 4),
                x: helpAmount,
                y: helpAmount
            )
            drawHelpBadge(in: context)
        }
    }

    private func drawWaitAppStartingMorph(
        in context: CGContext,
        appStartingAmount: CGFloat
    ) {
        if appStartingAmount > 0.001 {
            context.withSavedState {
                context.scaleAbout(
                    position,
                    x: appStartingAmount,
                    y: appStartingAmount
                )
                drawBaseStyle(in: context)
            }
        }
        drawSpinningLine(
            in: context,
            center: lerp(
                position,
                deformTipPoint(offset(17, -4)),
                appStartingAmount
            ),
            innerRadius: lerp(2, 1.5, appStartingAmount),
            outerRadius: lerp(11, 7, appStartingAmount),
            phaseDegrees: lerp(0, 35, appStartingAmount)
        )
    }

    private func appendStretchedEllipseFigure(
        to path: CGMutablePath,
        radiusX: CGFloat,
        radiusY: CGFloat
    ) {
        let segments = 36
        let first = deformRadialPoint(offset(radiusX, 0))
        path.move(to: first)
        for index in 1..<segments {
            let angle = CGFloat(index) * (.pi * 2 / CGFloat(segments))
            let raw = offset(
                cos(angle) * radiusX,
                sin(angle) * radiusY
            )
            path.addLine(to: deformRadialPoint(raw))
        }
        path.closeSubpath()
    }

    private func appendCrosshairArms(
        to path: CGMutablePath,
        amount: CGFloat
    ) {
        if amount <= 0.005 {
            return
        }
        let inner = max(3.2, 4 - CGFloat(click.leftDeformation) * 0.8)
        let outer = lerp(inner, 10 + CGFloat(click.rightDeformation) * 1.2, amount)
        appendRadialLine(to: path, from: offset(-outer, 0), to: offset(-inner, 0))
        appendRadialLine(to: path, from: offset(inner, 0), to: offset(outer, 0))
        appendRadialLine(to: path, from: offset(0, -outer), to: offset(0, -inner))
        appendRadialLine(to: path, from: offset(0, inner), to: offset(0, outer))
    }

    private func appendForbiddenSlash(
        to path: CGMutablePath,
        ringRadius: CGFloat,
        amount: CGFloat
    ) {
        let extent = ringRadius * Self.sqrt2Over2 * amount
        if extent > 0.01 {
            appendRadialLine(
                to: path,
                from: offset(-extent, -extent),
                to: offset(extent, extent)
            )
        }
    }

    private func appendRadialLine(
        to path: CGMutablePath,
        from: CGPoint,
        to: CGPoint
    ) {
        path.move(to: deformRadialPoint(from))
        path.addLine(to: deformRadialPoint(to))
    }

    private func isArrowState(_ state: CursorState) -> Bool {
        state == .arrow || state == .upArrow
    }

    private func resizeAngle(for state: CursorState) -> CGFloat? {
        switch state {
        case .resizeHorizontal:
            return 0
        case .resizeVertical:
            return 90
        case .resizeDiagonalDown:
            return 45
        case .resizeDiagonalUp:
            return -45
        default:
            return nil
        }
    }

    private func lerpAngle(_ from: CGFloat, _ to: CGFloat, _ amount: CGFloat) -> CGFloat {
        let difference = ((to - from + 540).truncatingRemainder(dividingBy: 360)) - 180
        return from + difference * amount
    }

    private func drawState(in context: CGContext, state: CursorState) {
        let useGenericMorph = stateFoldAmount > 0.001
            && state != .arrow
            && state != .unknown
            && state != .text
        if useGenericMorph && stateFoldAmount >= 0.92 {
            drawText(in: context)
            return
        }

        let foldAngle: CGFloat
        switch state {
        case .resizeHorizontal:
            foldAngle = 90
        case .resizeDiagonalDown:
            foldAngle = 45
        case .resizeDiagonalUp:
            foldAngle = 135
        default:
            foldAngle = 0
        }
        if useGenericMorph {
            context.saveGState()
            if foldAngle != 0 {
                context.rotate(
                    radians: foldAngle * stateFoldAmount * .pi / 180,
                    about: position
                )
            }
            context.scaleAbout(
                position,
                x: 1 - stateFoldAmount * 0.9,
                y: 1 + stateFoldAmount * 0.1
            )
        }

        switch state {
        case .link:
            drawLink(in: context)
        case .text:
            drawText(in: context)
        case .crosshair:
            drawCrosshair(in: context)
        case .wait:
            drawWait(in: context)
        case .appStarting:
            drawAppStarting(in: context)
        case .help:
            drawHelp(in: context)
        case .forbidden:
            drawForbidden(in: context)
        case .move:
            drawMove(in: context)
        case .resizeHorizontal:
            drawResize(in: context, angle: 0)
        case .resizeVertical:
            drawResize(in: context, angle: 90)
        case .resizeDiagonalDown:
            drawResize(in: context, angle: 45)
        case .resizeDiagonalUp:
            drawResize(in: context, angle: -45)
        default:
            drawBaseStyle(in: context)
        }

        if useGenericMorph {
            context.restoreGState()
        }
    }

    private func drawBaseStyle(in context: CGContext) {
        switch settings.baseStyle {
        case .dot:
            drawDot(in: context)
        case .chevron:
            drawChevron(in: context)
        case .cutArrow:
            drawCutArrow(in: context)
        case .windowsArrow:
            drawWindowsArrow(in: context)
        case .adaptiveArrow:
            drawCutArrow(in: context)
        }
    }

    private func drawChevron(in context: CGContext) {
        let foldProgress = smoothStep(min(max(stateFoldAmount / 0.62, 0), 1))
        let alignProgress = smoothStep(min(max((stateFoldAmount - 0.62) / 0.38, 0), 1))
        let tip = offset(1, 1)
        let sharedOuter = offset(10, 13)
        var leftOuter = lerp(offset(6, 16), sharedOuter, foldProgress)
        var rightOuter = lerp(offset(14, 10), sharedOuter, foldProgress)
        let alignedTip = lerp(tip, offset(0, -11), alignProgress)
        let alignedOuter = lerp(sharedOuter, offset(0, 11), alignProgress)
        leftOuter = lerp(leftOuter, alignedOuter, alignProgress)
        rightOuter = lerp(rightOuter, alignedOuter, alignProgress)
        let pressVisibility = 1 - stateFoldAmount
        let leftPress = CGFloat(click.left) * pressVisibility
        let rightPress = CGFloat(click.right) * pressVisibility
        let middlePress = CGFloat(click.middle) * pressVisibility
        leftOuter = lerp(
            leftOuter,
            alignedTip,
            CGFloat(click.leftDeformation) * pressVisibility * 0.3
        )
        rightOuter = lerp(
            rightOuter,
            alignedTip,
            CGFloat(click.rightDeformation) * pressVisibility * 0.3
        )

        let rawTip = alignedTip
        let rawLeft = leftOuter
        let rawRight = rightOuter
        let deformedTip = deformTipPoint(alignedTip)
        let deformedLeft = deformTipPoint(leftOuter)
        let deformedRight = deformTipPoint(rightOuter)

        let path = CGMutablePath()
        path.move(to: deformedLeft)
        if finder.active {
            drawFlexibleEdge(to: path, from: rawLeft, to: rawTip)
            drawFlexibleEdge(to: path, from: rawTip, to: rawRight)
        } else {
            path.addLine(to: deformedTip)
            path.addLine(to: deformedRight)
        }
        drawLayeredStrokeGeometry(in: context, path: path)

        if leftPress > 0.01 {
            drawGradientStroke(
                in: context,
                path: path,
                gradient: leftPressGradient,
                direction: .left,
                alpha: leftPress
            )
        }
        if rightPress > 0.01 {
            drawGradientStroke(
                in: context,
                path: path,
                gradient: rightPressGradient,
                direction: .right,
                alpha: rightPress
            )
        }
        if middlePress > 0.01 {
            context.stroke(
                path,
                color: middlePressColor,
                width: accentWidth,
                alpha: middlePress * 0.85
            )
        }
    }

    private func drawCutArrow(in context: CGContext) {
        let morph = smoothStep(stateFoldAmount)
        let pressVisibility = 1 - morph
        let leftPress = CGFloat(click.left) * pressVisibility
        let rightPress = CGFloat(click.right) * pressVisibility
        let middlePress = CGFloat(click.middle) * pressVisibility

        func pressedOffset(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let anchor = CGPoint(x: 1, y: 1)
            let pressScale = 1 - CGFloat(click.arrowCompression) * pressVisibility * 0.13
            return offset(
                anchor.x + (x - anchor.x) * pressScale,
                anchor.y + (y - anchor.y) * pressScale
            )
        }

        var (leftInset, rightInset) = click.cutCornerOffsets
        leftInset *= Double(pressVisibility)
        rightInset *= Double(pressVisibility)
        func corner(_ point: CGPoint) -> CGPoint {
            finder.active ? point : deformTipPoint(point)
        }
        let points = [
            corner(lerp(pressedOffset(1, 1), offset(-0.8, -11), morph)),
            corner(lerp(
                pressedOffset(5 + CGFloat(leftInset), 18),
                offset(-0.8, 11),
                morph
            )),
            corner(lerp(
                pressedOffset(
                    9 + CGFloat(rightInset),
                    11 + CGFloat(leftInset)
                ),
                offset(0.8, 11),
                morph
            )),
            corner(lerp(
                pressedOffset(17, 10 + CGFloat(rightInset)),
                offset(0.8, -11),
                morph
            ))
        ]
        let geometry = finder.active
            ? createJellyOutline(corners: points)
            : RenderGeometry.polyline(points, closed: true)
        drawGlow(in: context, path: geometry)
        context.stroke(geometry, color: outline, width: outlineWidth)
        context.fill(geometry, color: accent)
        if leftPress > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: leftPressGradient,
                direction: .left,
                alpha: leftPress * 0.45
            )
        }
        if rightPress > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: rightPressGradient,
                direction: .right,
                alpha: rightPress * 0.9
            )
        }
        if middlePress > 0.01 {
            context.fill(geometry, color: middlePressColor, alpha: middlePress * 0.75)
        }
    }

    private func drawDot(in context: CGContext) {
        let radius = 4
            - CGFloat(click.leftDeformation) * 1.15
            + CGFloat(click.rightDeformation) * 0.75
        let morph = smoothStep(stateFoldAmount)
        let radiusX = lerp(max(2.2, radius), 0.8, morph)
        let radiusY = lerp(max(2.2, radius), 11, morph)
        let geometry = createStretchedEllipseGeometry(
            radiusX: radiusX,
            radiusY: radiusY
        )
        drawGlow(in: context, path: geometry)
        context.fill(geometry, color: accent)
        context.stroke(geometry, color: outline, width: outlineWidth)
        let rightVisibility = CGFloat(click.right) * (1 - morph)
        if rightVisibility > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: rightPressGradient,
                direction: .right,
                alpha: rightVisibility * 0.9
            )
        }
        let middleVisibility = CGFloat(click.middle) * (1 - morph)
        if middleVisibility > 0.01 {
            context.fill(
                geometry,
                color: middlePressColor,
                alpha: middleVisibility * 0.75
            )
        }
    }

    private func drawWindowsArrow(in context: CGContext) {
        let morph = smoothStep(stateFoldAmount)
        let pressVisibility = 1 - morph
        let leftPress = CGFloat(click.left) * pressVisibility
        let middlePress = CGFloat(click.middle) * pressVisibility

        func pressedOffset(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let pressScale = 1 - CGFloat(click.arrowCompression) * pressVisibility * 0.11
            return offset(x * pressScale, y * pressScale)
        }
        let fold = CGFloat(click.windowsWingFold) * pressVisibility
        func corner(_ point: CGPoint) -> CGPoint {
            finder.active ? point : deformTipPoint(point)
        }
        let points = [
            corner(lerp(pressedOffset(0, 0), offset(-0.8, -11), morph)),
            corner(lerp(
                pressedOffset(0.5 + 2.65 * fold, 20 - 2.8 * fold),
                offset(-0.8, 11),
                morph
            )),
            corner(lerp(pressedOffset(5, 15), offset(-0.3, 11), morph)),
            corner(lerp(pressedOffset(8, 22), offset(0, 11), morph)),
            corner(lerp(pressedOffset(12, 20), offset(0.8, 11), morph)),
            corner(lerp(pressedOffset(9, 13), offset(0.8, -11), morph)),
            corner(lerp(
                pressedOffset(17 - 3.2 * fold, 13 - 0.65 * fold),
                offset(0.3, -11),
                morph
            ))
        ]
        let geometry = finder.active
            ? createJellyOutline(corners: points)
            : RenderGeometry.polyline(points, closed: true)
        drawGlow(in: context, path: geometry)
        context.stroke(geometry, color: outline, width: outlineWidth)
        context.fill(geometry, color: accent)
        if leftPress > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: leftPressGradient,
                direction: .left,
                alpha: leftPress * 0.45
            )
        }
        let rightPress = CGFloat(click.right) * pressVisibility
        if rightPress > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: rightPressGradient,
                direction: .right,
                alpha: rightPress * 0.92
            )
        }
        if middlePress > 0.01 {
            context.fill(geometry, color: middlePressColor, alpha: middlePress * 0.75)
        }
    }

    private func createStretchedEllipseGeometry(
        radiusX: CGFloat,
        radiusY: CGFloat
    ) -> CGPath {
        let segments = 36
        var points: [CGPoint] = []
        points.reserveCapacity(segments)
        for index in 0..<segments {
            let angle = CGFloat(index) * (.pi * 2 / CGFloat(segments))
            points.append(deformRadialPoint(offset(
                cos(angle) * radiusX,
                sin(angle) * radiusY
            )))
        }
        return RenderGeometry.polyline(points, closed: true)
    }

    private func drawLink(in context: CGContext) {
        if settings.linkStyle == .hand {
            drawHand(in: context)
            return
        }

        let radius = max(
            5.8,
            8.0
                - CGFloat(click.leftDeformation) * 1.45
                + CGFloat(click.rightDeformation) * 0.5
        )
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: radius, radiusY: radius)
        drawLayeredStrokeGeometry(in: context, path: geometry)

        if click.right > 0.01 {
            drawGradientStroke(
                in: context,
                path: geometry,
                gradient: rightPressGradient,
                direction: .right,
                alpha: CGFloat(click.right) * 0.9
            )
        }
        if click.middle > 0.01 {
            context.stroke(
                geometry,
                color: middlePressColor,
                width: accentWidth,
                alpha: CGFloat(click.middle) * 0.85
            )
        }

        let coreRadius = max(
            CGFloat(click.left),
            CGFloat(click.middle) * 0.85
        ) * 2.1
        if coreRadius > 0.1 {
            let rect = CGRect(
                x: position.x - coreRadius,
                y: position.y - coreRadius,
                width: coreRadius * 2,
                height: coreRadius * 2
            )
            context.fill(
                CGPath(ellipseIn: rect, transform: nil),
                color: click.middle > click.left ? middlePressColor : accent
            )
        }
    }

    private func drawHand(in context: CGContext) {
        let rightTilt = CGFloat(click.rightDeformation) * 5.0
        let hasRightTilt = abs(rightTilt) > 0.05
        context.saveGState()
        if hasRightTilt {
            context.rotate(radians: rightTilt * .pi / 180, about: position)
        }
        let points = buildHandContourPoints(
            leftPress: CGFloat(click.leftDeformation),
            rightPress: CGFloat(click.rightDeformation)
        )
        let geometry = RenderGeometry.polyline(points, closed: true)
        drawGlow(in: context, path: geometry)
        context.stroke(geometry, color: outline, width: outlineWidth)
        context.fill(geometry, color: accent)

        if click.left > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: leftPressGradient,
                direction: .left,
                alpha: CGFloat(click.left) * 0.45
            )
        }
        if click.right > 0.01 {
            drawGradientFill(
                in: context,
                path: geometry,
                gradient: rightPressGradient,
                direction: .right,
                alpha: CGFloat(click.right) * 0.9
            )
        }
        if click.middle > 0.01 {
            context.fill(
                geometry,
                color: middlePressColor,
                alpha: CGFloat(click.middle) * 0.78
            )
        }
        context.restoreGState()
    }

    private func buildHandContourPoints(
        leftPress: CGFloat,
        rightPress: CGFloat
    ) -> [CGPoint] {
        var raw: [CGPoint] = []
        raw.reserveCapacity(Self.handBaseControlPoints.count)
        let palmPressScaleY = 1 - leftPress * 0.14
        let palmPressScaleX = 1 - leftPress * 0.07 + rightPress * 0.05
        for (index, base) in Self.handBaseControlPoints.enumerated() {
            if index == 0 {
                raw.append(position)
                continue
            }
            let thumbExtraX: CGFloat = (3...5).contains(index)
                ? -rightPress * 0.8 + leftPress * 0.6
                : 0
            raw.append(offset(
                base.x * palmPressScaleX + thumbExtraX,
                base.y * palmPressScaleY
            ))
        }

        var smoothed: [CGPoint] = []
        smoothed.reserveCapacity(raw.count * 2)
        smoothed.append(deformTipPoint(raw[0]))
        for index in 1..<raw.count {
            let current = raw[index]
            let next = raw[(index + 1) % raw.count]
            let previous = raw[index - 1]
            let q = index == 1
                ? lerp(previous, current, 0.45)
                : lerp(previous, current, 0.75)
            let r = index == raw.count - 1
                ? lerp(current, next, 0.55)
                : lerp(current, next, 0.25)
            smoothed.append(deformTipPoint(q))
            smoothed.append(deformTipPoint(r))
        }
        return smoothed
    }

    private func drawText(in context: CGContext) {
        let tiltDegrees = min(max(CGFloat(velocity.x) / 260, -4.2), 4.2)
        let hasTilt = abs(tiltDegrees) > 0.15
        context.saveGState()
        if hasTilt {
            context.rotate(radians: tiltDegrees * .pi / 180, about: position)
        }
        let halfHeight = 11 - CGFloat(click.leftDeformation) * 1.2
        let serifHalfWidth = 2.4 - CGFloat(click.leftDeformation) * 0.6
        let geometry = createTextGeometry(
            topY: -halfHeight,
            bottomY: halfHeight,
            serifHalfWidth: serifHalfWidth
        )
        drawLayeredStrokeGeometry(
            in: context,
            path: geometry,
            leftPressOpacity: CGFloat(click.left) * 0.65,
            rightPressOpacity: CGFloat(click.right) * 0.85
        )
        context.restoreGState()
    }

    private func createTextGeometry(
        topY: CGFloat,
        bottomY: CGFloat,
        serifHalfWidth: CGFloat
    ) -> CGPath {
        let geometry = CGMutablePath()
        geometry.move(to: offset(0, topY))
        geometry.addLine(to: offset(0, bottomY))
        if serifHalfWidth > 0.01 {
            geometry.move(to: offset(-serifHalfWidth, topY))
            geometry.addLine(to: offset(serifHalfWidth, topY))
            geometry.move(to: offset(-serifHalfWidth, bottomY))
            geometry.addLine(to: offset(serifHalfWidth, bottomY))
        }
        return geometry
    }

    private func drawCrosshair(in context: CGContext) {
        let centerRadius = max(2.8, 4 - CGFloat(click.leftDeformation) * 0.9)
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(
            to: geometry,
            radiusX: centerRadius,
            radiusY: centerRadius
        )
        appendCrosshairArms(to: geometry, amount: 1)
        drawLayeredStrokeGeometry(
            in: context,
            path: geometry,
            leftPressOpacity: CGFloat(click.left) * 0.55,
            rightPressOpacity: CGFloat(click.right) * 0.8
        )
    }

    private func drawWait(in context: CGContext) {
        drawSpinningLine(
            in: context,
            center: position,
            innerRadius: 2,
            outerRadius: 11,
            phaseDegrees: 0
        )
    }

    private func drawAppStarting(in context: CGContext) {
        drawBaseStyle(in: context)
        drawSpinningLine(
            in: context,
            center: deformTipPoint(offset(17, -4)),
            innerRadius: 1.5,
            outerRadius: 7,
            phaseDegrees: 35
        )
    }

    private func drawHelp(in context: CGContext) {
        drawBaseStyle(in: context)
        drawHelpBadge(in: context)
    }

    private func drawHelpBadge(in context: CGContext) {
        let center = deformTipPoint(offset(17, -4))
        let arcSamples = 14
        var arcPoints: [CGPoint] = []
        for index in 0...arcSamples {
            let angle = CGFloat(-205 + 245.0 * Double(index) / Double(arcSamples)) * .pi / 180
            arcPoints.append(CGPoint(
                x: center.x + cos(angle) * 3.1,
                y: center.y - 1.5 + sin(angle) * 3.1
            ))
        }
        arcPoints.append(CGPoint(x: center.x, y: center.y + 2.1))
        let arcGeometry = RenderGeometry.polyline(arcPoints, closed: false)
        drawLayeredStrokeGeometry(in: context, path: arcGeometry)

        let dotCenter = CGPoint(x: center.x, y: center.y + 4.9)
        let dotRadius = max(0.95, accentWidth * 0.55)
        let outlineRect = CGRect(
            x: dotCenter.x - dotRadius - 0.85,
            y: dotCenter.y - dotRadius - 0.85,
            width: (dotRadius + 0.85) * 2,
            height: (dotRadius + 0.85) * 2
        )
        context.fill(CGPath(ellipseIn: outlineRect, transform: nil), color: outline)
        let dotRect = CGRect(
            x: dotCenter.x - dotRadius,
            y: dotCenter.y - dotRadius,
            width: dotRadius * 2,
            height: dotRadius * 2
        )
        context.fill(CGPath(ellipseIn: dotRect, transform: nil), color: accent)
    }

    private func drawSpinningLine(
        in context: CGContext,
        center: CGPoint,
        innerRadius: CGFloat,
        outerRadius: CGFloat,
        phaseDegrees: CGFloat
    ) {
        let angle = (CGFloat(animationSeconds) * 420 + phaseDegrees)
            .truncatingRemainder(dividingBy: 360)
        let halfLength = max(0.5, (outerRadius - innerRadius) * 0.5)
        let geometry = CGMutablePath()
        geometry.move(to: CGPoint(x: center.x, y: center.y - halfLength))
        geometry.addLine(to: CGPoint(x: center.x, y: center.y + halfLength))
        context.withSavedState {
            context.rotate(radians: angle * .pi / 180, about: center)
            drawLayeredStrokeGeometry(in: context, path: geometry)
        }
    }

    private func drawForbidden(in context: CGContext) {
        let geometry = CGMutablePath()
        appendStretchedEllipseFigure(to: geometry, radiusX: 9, radiusY: 9)
        appendForbiddenSlash(to: geometry, ringRadius: 9, amount: 1)
        drawLayeredStrokeGeometry(in: context, path: geometry)
    }

    private func drawMove(in context: CGContext) {
        let geometry = CGMutablePath()
        appendResizeArrows(to: geometry, angleDegrees: 0)
        appendResizeArrows(to: geometry, angleDegrees: 90)
        drawLayeredStrokeGeometry(
            in: context,
            path: geometry,
            leftPressOpacity: CGFloat(click.left) * 0.75
        )
    }

    private func drawResize(in context: CGContext, angle: CGFloat) {
        let geometry = CGMutablePath()
        appendResizeArrows(to: geometry, angleDegrees: angle)
        drawLayeredStrokeGeometry(
            in: context,
            path: geometry,
            leftPressOpacity: CGFloat(click.left) * 0.75
        )
    }

    private func appendResizeArrows(
        to path: CGMutablePath,
        angleDegrees: CGFloat
    ) {
        let tension = CGFloat(click.leftDeformation) * 1.6
        let extent = 10 + tension
        let headBack = 6 + tension
        let rad = angleDegrees * .pi / 180
        let cosine = cos(rad)
        let sine = sin(rad)
        func rotateLocal(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            deformRadialPoint(offset(
                x * cosine - y * sine,
                x * sine + y * cosine
            ))
        }

        let leftTip = rotateLocal(-extent, 0)
        let rightTip = rotateLocal(extent, 0)
        path.move(to: leftTip)
        path.addLine(to: rightTip)
        path.move(to: rotateLocal(-headBack, -3))
        path.addLine(to: leftTip)
        path.addLine(to: rotateLocal(-headBack, 3))
        path.move(to: rotateLocal(headBack, -3))
        path.addLine(to: rightTip)
        path.addLine(to: rotateLocal(headBack, 3))
    }

    private func drawLayeredStrokeGeometry(
        in context: CGContext,
        path: CGPath,
        leftPressOpacity: CGFloat = 0,
        rightPressOpacity: CGFloat = 0
    ) {
        drawGlow(in: context, path: path)
        context.stroke(path, color: outline, width: outlineWidth)
        context.stroke(path, color: accent, width: accentWidth)
        if leftPressOpacity > 0.01 {
            drawGradientStroke(
                in: context,
                path: path,
                gradient: leftPressGradient,
                direction: .left,
                alpha: leftPressOpacity
            )
        }
        if rightPressOpacity > 0.01 {
            drawGradientStroke(
                in: context,
                path: path,
                gradient: rightPressGradient,
                direction: .right,
                alpha: rightPressOpacity
            )
        }
    }

    private func drawGlow(in context: CGContext, path: CGPath) {
        if let glowColor {
            context.stroke(path, color: glowColor, width: glowWidth)
        }
    }

    private var hasInsetTip: Bool {
        let insetStates: [CursorState] = [.arrow, .unknown, .help, .appStarting]
        let insetStyles: [CursorBaseStyle] = [.cutArrow, .chevron, .adaptiveArrow]
        return insetStates.contains(state) && insetStyles.contains(settings.baseStyle)
    }

    private func drawFlexibleEdge(
        to path: CGMutablePath,
        from: CGPoint,
        to endPoint: CGPoint
    ) {
        let midpoint = deformTipPoint(lerp(from, endPoint, 0.5))
        let end = deformTipPoint(endPoint)
        let chord = lerp(deformTipPoint(from), end, 0.5)
        path.addQuadCurve(
            to: end,
            control: CGPoint(
                x: midpoint.x + (midpoint.x - chord.x),
                y: midpoint.y + (midpoint.y - chord.y)
            )
        )
    }

    private func createJellyOutline(corners: [CGPoint]) -> CGPath {
        let outline = CGMutablePath()
        guard !corners.isEmpty else {
            return outline
        }
        let softness = 0.21 * CGFloat(finder.jelly.amount)
        var previous = corners[0]
        outline.move(to: deformTipPoint(previous))
        if corners.count > 1 {
            for index in 1..<corners.count {
                let corner = corners[index]
                let entry = lerp(corner, corners[index - 1], softness)
                let exit = lerp(corner, corners[(index + 1) % corners.count], softness)
                drawFlexibleEdge(to: outline, from: previous, to: entry)
                outline.addQuadCurve(
                    to: deformTipPoint(exit),
                    control: deformTipPoint(corner)
                )
                previous = exit
            }
        }
        drawFlexibleEdge(to: outline, from: previous, to: corners[0])
        outline.closeSubpath()
        return outline
    }

    private func deformTipPoint(_ point: CGPoint) -> CGPoint {
        if finder.active {
            let anchor = hasInsetTip ? offset(1, 1) : position
            let spine: SIMD2<Double>
            if state == .link {
                spine = SIMD2<Double>(2, 21)
            } else if settings.baseStyle == .windowsArrow {
                spine = SIMD2<Double>(10, 21)
            } else {
                spine = SIMD2<Double>(10, 13)
            }
            let local = SIMD2<Double>(
                Double(point.x - anchor.x),
                Double(point.y - anchor.y)
            )
            let warped = finder.jelly.warpArrow(point: local, spine: spine)
            return CGPoint(x: anchor.x + CGFloat(warped.x), y: anchor.y + CGFloat(warped.y))
        }
        if activeDragOffset.x * activeDragOffset.x
            + activeDragOffset.y * activeDragOffset.y < 0.000001 {
            return point
        }
        let deformed = VisualInertia.applyAnchoredDrag(
            point: SIMD2<Double>(Double(point.x), Double(point.y)),
            anchor: SIMD2<Double>(Double(position.x), Double(position.y)),
            dragOffset: activeDragOffset
        )
        return CGPoint(x: CGFloat(deformed.x), y: CGFloat(deformed.y))
    }

    private func deformRadialPoint(_ point: CGPoint) -> CGPoint {
        if finder.active {
            let local = SIMD2<Double>(
                Double(point.x - position.x),
                Double(point.y - position.y)
            )
            let warped = finder.jelly.warpRadial(point: local)
            return offset(CGFloat(warped.x), CGFloat(warped.y))
        }
        if settings.velocityStretchStrength <= 0.001
            || inertiaAmount.x * inertiaAmount.x
                + inertiaAmount.y * inertiaAmount.y < 0.000001 {
            return point
        }
        let deformed = VisualInertia.applyRadialStretch(
            point: SIMD2<Double>(Double(point.x), Double(point.y)),
            center: SIMD2<Double>(Double(position.x), Double(position.y)),
            lagAmount: inertiaAmount,
            strength: settings.velocityStretchStrength
        )
        return CGPoint(x: CGFloat(deformed.x), y: CGFloat(deformed.y))
    }

    private var accentWidth: CGFloat {
        CGFloat(settings.strokeWidth)
    }

    private var outlineWidth: CGFloat {
        CGFloat(settings.strokeWidth + 2.2)
    }

    private var middlePressColor: RenderColor {
        middlePress
    }

    private func offset(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: position.x + x, y: position.y + y)
    }

    private enum GradientDirection {
        case left
        case right
    }

    private func gradientEndpoints(
        for path: CGPath,
        direction: GradientDirection
    ) -> (CGPoint, CGPoint) {
        let bounds = path.boundingBoxOfPath
        let minX = bounds.minX
        let maxX = bounds.maxX
        let minY = bounds.minY
        let maxY = bounds.maxY
        switch direction {
        case .left:
            return (CGPoint(x: minX, y: maxY), CGPoint(x: maxX, y: minY))
        case .right:
            return (CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: maxY))
        }
    }

    private func drawGradientStroke(
        in context: CGContext,
        path: CGPath,
        gradient: CGGradient?,
        direction: GradientDirection,
        alpha: CGFloat
    ) {
        guard let gradient else {
            context.stroke(path, color: accent, width: accentWidth, alpha: alpha)
            return
        }
        let (start, end) = gradientEndpoints(for: path, direction: direction)
        context.strokeGradient(
            path,
            gradient: gradient,
            width: accentWidth,
            alpha: alpha,
            from: start,
            to: end
        )
    }

    private func drawGradientFill(
        in context: CGContext,
        path: CGPath,
        gradient: CGGradient?,
        direction: GradientDirection,
        alpha: CGFloat
    ) {
        guard let gradient else {
            context.fill(path, color: accent, alpha: alpha)
            return
        }
        let (start, end) = gradientEndpoints(for: path, direction: direction)
        context.fillGradient(
            path,
            gradient: gradient,
            alpha: alpha,
            from: start,
            to: end
        )
    }
}
