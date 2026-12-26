import AppKit
import CoreGraphics
import MorphCursorCore
import MorphCursorRendering
import QuartzCore

private final class CursorOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class CursorOverlayView: NSView {
    let surface: CursorSurface

    init(surface: CursorSurface) {
        self.surface = surface
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        context.clear(bounds)
        surface.render(in: context, canvasSize: bounds.size)
    }
}

@MainActor
final class OverlayController {
    private let surface: CursorSurface
    private let tracker: CursorTracker
    private let motion = SpringMotion()
    private let finder = PointerFinder()
    private let pacer = FramePacer()
    private let cursorController: SystemCursorController
    private let protectedSurfaceDetector = ProtectedSurfaceDetector()
    private let fullscreenDetector = FullscreenDetector()
    private let recoveryGuard = CursorRecoveryGuard()
    private let inputMonitor = GlobalInputMonitor()

    private var settings: CursorSettings
    private var panel: CursorOverlayPanel?
    private var overlayView: CursorOverlayView?
    private var timer: DispatchSourceTimer?
    private var lastSnapshot: CursorSnapshot?
    private var previousLeft = false
    private var previousRight = false
    private var previousMiddle = false
    private var lastRenderTime: CFTimeInterval = 0
    private var lastEnvironmentCheck: CFTimeInterval = 0
    private var lastFullscreenCheck: CFTimeInterval = 0
    private var resetFollowOnResume = true
    private var wakeJustTriggered = true
    private var isIdle = false
    private var settledSince: CFTimeInterval = 0
    private var pendingFinderInterrupt = false
    private var screenshotYieldUntil: CFTimeInterval = 0
    private var screenshotYieldActive = false
    private var currentAnchor: CGFloat = 160
    private var fullscreenActive = false
    private var protectedSurface: ProtectedSurfaceInfo?
    private var isPaused = false
    private var isStarted = false
    private var smoothedFrameMilliseconds: Double = 0
    private var lastUpdateMilliseconds: Double = 0
    private var renderedFrames: Int64 = 0
    private var totalUpdateMilliseconds: Double = 0
    private let startTime = CACurrentMediaTime()

    init(settings: CursorSettings) {
        self.settings = settings.normalize()
        surface = CursorSurface(settings: self.settings)
        tracker = CursorTracker()
        cursorController = SystemCursorController()
    }

    func start() {
        guard !isStarted else {
            return
        }
        isStarted = true
        createPanel()
        do {
            try recoveryGuard.start()
        } catch {
            Diagnostics.log("Cursor recovery guard unavailable: \(error.localizedDescription)")
        }
        inputMonitor.onEvent = { [weak self] event in
            self?.handleInputEvent(event)
        }
        inputMonitor.onMouseActivity = { [weak self] in
            self?.wake()
        }
        inputMonitor.start(includeKeyboard: false)
        _ = inputMonitor.startKeyboardMonitoring(
            requestPermission: false,
            allowPollingFallback: true
        )
        scheduleTimer(active: true)
    }

    func stop() {
        guard isStarted else {
            return
        }
        isStarted = false
        timer?.cancel()
        timer = nil
        inputMonitor.stop()
        cursorController.restore()
        recoveryGuard.cancel()
        panel?.orderOut(nil)
        panel = nil
        overlayView = nil
        surface.setVisible(false)
    }

    func applySettings(_ newSettings: CursorSettings) {
        settings = newSettings.normalize()
        surface.applySettings(settings)
        if !settings.pauseInFullscreen && fullscreenActive {
            fullscreenActive = false
        }
        wake()
    }

    func setPaused(_ paused: Bool) {
        guard isPaused != paused else {
            return
        }
        isPaused = paused
        if paused {
            pendingFinderInterrupt = false
            finder.reset()
            surface.cancelFinder()
            surface.setVisible(false)
            panel?.orderOut(nil)
            cursorController.restore()
            isIdle = true
            settledSince = 0
            scheduleTimer(active: false)
        } else {
            resetFollowOnResume = true
            lastSnapshot = nil
            wakeJustTriggered = true
            wake()
        }
    }

    func handleSessionEvent(_ event: SessionEvent) {
        switch event {
        case .systemWillSleep, .screensDidSleep, .sessionResignedActive, .screenLocked, .systemWillPowerOff:
            finder.reset()
            pendingFinderInterrupt = false
            surface.cancelFinder()
            surface.setVisible(false)
            panel?.orderOut(nil)
            cursorController.handleSystemWillSleep()
            lastSnapshot = nil
            resetFollowOnResume = true
        case .systemDidWake, .screensDidWake, .sessionBecameActive, .screenUnlocked,
             .screenParametersChanged, .activeSpaceChanged:
            cursorController.handleScreenConfigurationChange()
            resetFollowOnResume = true
            lastSnapshot = nil
            wake()
        case .applicationActivated, .applicationDeactivated:
            lastEnvironmentCheck = 0
            lastFullscreenCheck = 0
            wake()
        }
    }

    func wake() {
        guard isStarted, !isPaused else {
            return
        }
        if isIdle {
            isIdle = false
            settledSince = 0
            wakeJustTriggered = true
            pacer.reset()
            scheduleTimer(active: true)
        }
    }

    func refreshKeyboardMonitoring() {
        _ = inputMonitor.startKeyboardMonitoring(
            requestPermission: false,
            allowPollingFallback: true
        )
    }

    func currentMetrics() -> RendererMetrics {
        let elapsed = max(CACurrentMediaTime() - startTime, 0.001)
        return RendererMetrics(
            renderer: "CoreGraphics layered renderer / adaptive idle-aware loop",
            renderedFrames: renderedFrames,
            elapsedSeconds: elapsed,
            effectiveFramesPerSecond: Double(renderedFrames) / elapsed,
            averageUpdateMilliseconds: renderedFrames == 0
                ? 0
                : totalUpdateMilliseconds / Double(renderedFrames),
            configuredRefreshRate: settings.refreshRate
        )
    }

    private func createPanel() {
        let surface = self.surface
        let view = CursorOverlayView(surface: surface)
        view.frame = CGRect(x: 0, y: 0, width: currentAnchor * 2, height: currentAnchor * 2)
        let panel = CursorOverlayPanel(
            contentRect: view.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.sharingType = .none
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        panel.contentView = view
        panel.orderOut(nil)
        self.panel = panel
        overlayView = view
    }

    private func scheduleTimer(active: Bool) {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        if active {
            timer.schedule(
                deadline: .now(),
                repeating: .nanoseconds(2_000_000),
                leeway: .microseconds(400)
            )
        } else {
            timer.schedule(
                deadline: .now() + .milliseconds(16),
                repeating: .milliseconds(16),
                leeway: .milliseconds(2)
            )
        }
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        self.timer = timer
        timer.resume()
    }

    private func handleInputEvent(_ event: GlobalInputEvent) {
        switch event {
        case .keyDown(let keyCode, let modifiers):
            if [20, 21, 23].contains(keyCode)
                && modifiers.contains(.command)
                && modifiers.contains(.shift) {
                beginScreenshotYield()
            }
            if finder.frame.active && !finder.frame.retracting {
                pendingFinderInterrupt = true
            }
            wake()
        case .mouseDown, .mouseDragged:
            if finder.frame.active && !finder.frame.retracting {
                pendingFinderInterrupt = true
            }
            wake()
        case .mouseMoved, .mouseUp, .scroll:
            wake()
        case .keyUp, .modifiersChanged:
            break
        }
    }

    private func beginScreenshotYield() {
        screenshotYieldUntil = CACurrentMediaTime() + 2.5
        finder.reset()
        pendingFinderInterrupt = false
        hideOverlayAndRestoreNative()
        lastSnapshot = nil
        resetFollowOnResume = true
        wake()
    }

    private func tick() {
        guard isStarted, !isPaused else {
            return
        }
        let now = CACurrentMediaTime()
        let session = protectedSurfaceDetector.currentSessionState()
        guard session.isInteractive, !session.isSecureInputEnabled else {
            if let panel, panel.isVisible {
                panel.orderOut(nil)
            }
            cursorController.restore()
            surface.setVisible(false)
            finder.reset()
            pendingFinderInterrupt = false
            lastSnapshot = nil
            resetFollowOnResume = true
            return
        }

        let snapshot = tracker.snapshot()
        let inputChanged = lastSnapshot.map {
            abs($0.location.x - snapshot.location.x) >= 0.01
                || abs($0.location.y - snapshot.location.y) >= 0.01
                || $0.state != snapshot.state
                || $0.leftButtonDown != snapshot.leftButtonDown
                || $0.rightButtonDown != snapshot.rightButtonDown
                || $0.middleButtonDown != snapshot.middleButtonDown
        } ?? true

        var environmentChanged = false
        let forceEnvironment = lastEnvironmentCheck == 0
            || lastFullscreenCheck == 0
            || now - lastEnvironmentCheck >= 1.0 / 30.0
        if forceEnvironment {
            let detected = protectedSurfaceDetector.detect(at: snapshot.location)
            if detected != protectedSurface {
                environmentChanged = true
            }
            protectedSurface = detected
            lastEnvironmentCheck = now
        }
        let forceFullscreen = lastFullscreenCheck == 0
            || now - lastFullscreenCheck >= 0.10
        if forceFullscreen {
            let detection = fullscreenDetector.detect()
            let active = settings.pauseInFullscreen && detection.isFullscreen
            if active != fullscreenActive {
                fullscreenActive = active
                environmentChanged = true
            }
            lastFullscreenCheck = now
        }

        let screenshotActive = protectedSurface?.kind == .screenshotUI
            || now < screenshotYieldUntil
        if screenshotActive {
            screenshotYieldActive = true
            hideOverlayAndRestoreNative()
            lastSnapshot = snapshot
            previousLeft = snapshot.leftButtonDown
            previousRight = snapshot.rightButtonDown
            previousMiddle = snapshot.middleButtonDown
            return
        }
        if screenshotYieldActive {
            screenshotYieldActive = false
            environmentChanged = true
        }

        if environmentChanged {
            wakeJustTriggered = true
            pacer.reset()
        }
        if isIdle && !inputChanged && !environmentChanged {
            return
        }

        let uptime = Int64(DispatchTime.now().uptimeNanoseconds)
        if !wakeJustTriggered,
           !pacer.shouldRender(
               nowTicks: uptime,
               ticksPerSecond: 1_000_000_000,
               targetRefreshRate: min(240, settings.refreshRate + 2)
           ) {
            return
        }
        wakeJustTriggered = false

        let delta: Double
        if lastRenderTime == 0 {
            delta = 1.0 / Double(max(settings.refreshRate, 30))
        } else {
            delta = min(max(now - lastRenderTime, 1.0 / 1000.0), 0.05)
        }
        lastRenderTime = now
        let frameMilliseconds = delta * 1000
        smoothedFrameMilliseconds = smoothedFrameMilliseconds == 0
            ? frameMilliseconds
            : smoothedFrameMilliseconds * 0.9 + frameMilliseconds * 0.1
        let frameStart = CACurrentMediaTime()

        let stateKnown = snapshot.state != .unknown
        let isProtected = protectedSurface != nil
        let shellFallback = !isProtected || settings.shellCursorFallback
        let drawOverlay = stateKnown && shellFallback
        guard drawOverlay else {
            hideOverlayAndRestoreNative()
            lastSnapshot = snapshot
            previousLeft = snapshot.leftButtonDown
            previousRight = snapshot.rightButtonDown
            previousMiddle = snapshot.middleButtonDown
            recordFrame(start: frameStart)
            updateIdle(now: now, inputChanged: inputChanged, canSleep: true)
            return
        }

        let staticMode = fullscreenActive
            || (isProtected && !settings.shellCursorAnimation)
        let target = SIMD2<Double>(Double(snapshot.location.x), Double(snapshot.location.y))
        let pressed = pendingFinderInterrupt
            || snapshot.leftButtonDown
            || snapshot.rightButtonDown
            || snapshot.middleButtonDown
        pendingFinderInterrupt = false

        let wasFinding = finder.frame.active
        let wasRetracting = finder.frame.retracting
        let finding = finder.step(
            position: target,
            dt: delta,
            dpi: 1.0,
            settings: settings,
            blocked: fullscreenActive || staticMode,
            pressed: pressed && !staticMode
        )
        if wasFinding != finding.active || wasRetracting != finding.retracting {
            if wasFinding && !finding.active {
                motion.reset(target)
                if wasRetracting || pressed {
                    surface.cancelFinder()
                }
            }
        }

        let leftRising = snapshot.leftButtonDown && !previousLeft
        let rightRising = snapshot.rightButtonDown && !previousRight
        let middleRising = snapshot.middleButtonDown && !previousMiddle
        if !staticMode && (leftRising || rightRising || middleRising)
            && settings.clickAnchorSnap {
            motion.snapToward(target)
        }
        if !staticMode && leftRising && snapshot.state == .forbidden {
            surface.triggerForbiddenFeedback()
        }
        previousLeft = snapshot.leftButtonDown
        previousRight = snapshot.rightButtonDown
        previousMiddle = snapshot.middleButtonDown

        let visualPosition: SIMD2<Double>
        if staticMode {
            motion.reset(target)
            surface.resetNativeFrame(state: snapshot.state)
            visualPosition = target
        } else if resetFollowOnResume {
            motion.reset(target)
            resetFollowOnResume = false
            visualPosition = target
        } else {
            visualPosition = motion.step(
                target: target,
                deltaSeconds: delta,
                frequency: settings.followFrequency,
                dampingRatio: settings.dampingRatio
            )
        }

        let anchor = finderAnchor(for: finding)
        if anchor != currentAnchor {
            currentAnchor = anchor
            let size = anchor * 2
            overlayView?.frame = CGRect(x: 0, y: 0, width: size, height: size)
            panel?.setContentSize(CGSize(width: size, height: size))
        }
        let center = finding.active ? target : visualPosition
        movePanel(center: center, anchor: anchor)

        surface.setFinder(finding)
        surface.updateCursor(
            at: CGPoint(x: anchor, y: anchor),
            state: snapshot.state,
            leftPressed: !staticMode && snapshot.leftButtonDown,
            rightPressed: !staticMode && snapshot.rightButtonDown,
            middlePressed: !staticMode && snapshot.middleButtonDown,
            deltaSeconds: delta,
            velocity: staticMode ? .zero : motion.velocity,
            framesPerSecond: smoothedFrameMilliseconds <= 0
                ? 0
                : 1000 / smoothedFrameMilliseconds,
            updateMilliseconds: lastUpdateMilliseconds
        )
        if panel?.isVisible != true {
            panel?.orderFrontRegardless()
        }
        overlayView?.needsDisplay = true
        if settings.hideNativeCursor {
            cursorController.setHidden(true)
        } else {
            cursorController.setHidden(false)
        }

        lastSnapshot = snapshot
        recordFrame(start: frameStart)
        let canSleep = !inputChanged
            && motion.isSettled(target)
            && !surface.isAnimating
            && !finding.active
        updateIdle(now: now, inputChanged: inputChanged, canSleep: canSleep)
    }

    private func hideOverlayAndRestoreNative() {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
        }
        cursorController.setHidden(false)
        surface.setVisible(false)
        finder.reset()
        motion.reset(.zero)
        pendingFinderInterrupt = false
        resetFollowOnResume = true
    }

    private func finderAnchor(for frame: FinderFrame) -> CGFloat {
        guard frame.active else {
            return 160
        }
        let base = settings.finderStars ? 200.0 : 160.0
        let required = 32 * ceil(settings.cursorSize * Double(settings.finderZoom) * 1.70)
        return CGFloat(min(max(base, required), 1_200))
    }

    private func movePanel(center: SIMD2<Double>, anchor: CGFloat) {
        guard let panel else {
            return
        }
        let origin = CGPoint(
            x: CGFloat(center.x) - anchor,
            y: CGFloat(center.y) - anchor
        )
        let current = panel.frame.origin
        if abs(current.x - origin.x) > 0.01 || abs(current.y - origin.y) > 0.01 {
            panel.setFrameOrigin(origin)
        }
    }

    private func recordFrame(start: CFTimeInterval) {
        let milliseconds = (CACurrentMediaTime() - start) * 1000
        lastUpdateMilliseconds = milliseconds
        totalUpdateMilliseconds += milliseconds
        renderedFrames += 1
    }

    private func updateIdle(
        now: CFTimeInterval,
        inputChanged: Bool,
        canSleep: Bool
    ) {
        if inputChanged || !canSleep {
            settledSince = 0
            if isIdle {
                wake()
            }
            return
        }
        if isIdle {
            return
        }
        if settledSince == 0 {
            settledSince = now
            return
        }
        if now - settledSince >= 0.125 {
            isIdle = true
            cursorController.reassertHidden(force: false)
            scheduleTimer(active: false)
        }
    }
}
