import AppKit
import CoreGraphics
import CoreVideo
import IOSurface
import MorphCursorCore
import MorphCursorRendering
import QuartzCore

private final class CursorOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct OverlayPixelBuffer {
    let pixelBuffer: CVPixelBuffer
    let surface: IOSurfaceRef
    let context: CGContext
}

private final class CursorOverlayView: NSView {
    let surface: CursorSurface
    private let rootLayer = CALayer()
    private let cursorLayer = CALayer()
    private var buffers: [OverlayPixelBuffer] = []
    private var fallbackContext: CGContext?
    private var bufferIndex = 0
    private var logicalSide: CGFloat = 0
    private var pixelScale: CGFloat = 0

    init(surface: CursorSurface, frame: CGRect) {
        self.surface = surface
        super.init(frame: frame)
        layer = rootLayer
        wantsLayer = true
        rootLayer.backgroundColor = NSColor.clear.cgColor
        rootLayer.isOpaque = false
        rootLayer.masksToBounds = true
        cursorLayer.backgroundColor = NSColor.clear.cgColor
        cursorLayer.isOpaque = false
        cursorLayer.contentsGravity = .resize
        cursorLayer.contentsFormat = .RGBA8Uint
        rootLayer.addSublayer(cursorLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    func syncRootLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootLayer.frame = bounds
        CATransaction.commit()
    }

    func renderFrame(center: CGPoint, anchor: CGFloat, backingScale: CGFloat) {
        let side = max(anchor * 2, 1)
        let scale = max(backingScale, 1)
        ensureResources(side: side, scale: scale)
        guard let image = drawFrame(side: side) else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorLayer.contentsScale = scale
        cursorLayer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        cursorLayer.contents = image
        cursorLayer.position = center
        CATransaction.commit()
    }

    func clearFrame() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorLayer.contents = nil
        CATransaction.commit()
    }

    private func ensureResources(side: CGFloat, scale: CGFloat) {
        guard logicalSide != side || pixelScale != scale else {
            return
        }
        logicalSide = side
        pixelScale = scale
        bufferIndex = 0
        fallbackContext = nil
        buffers.removeAll(keepingCapacity: true)
        clearFrame()

        let pixelSide = max(1, Int(ceil(side * scale)))
        let attributes: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:],
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfaceCoreAnimationCompatibilityKey: true
        ]
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        var created: [OverlayPixelBuffer] = []
        for _ in 0..<3 {
            var pixelBuffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                pixelSide,
                pixelSide,
                kCVPixelFormatType_32BGRA,
                attributes as CFDictionary,
                &pixelBuffer
            )
            guard status == kCVReturnSuccess,
                  let pixelBuffer,
                  let surface = CVPixelBufferGetIOSurface(pixelBuffer)?
                    .takeUnretainedValue() else {
                Diagnostics.log("Unable to allocate IOSurface overlay buffers")
                break
            }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            let context = CVPixelBufferGetBaseAddress(pixelBuffer).flatMap {
                CGContext(
                    data: $0,
                    width: pixelSide,
                    height: pixelSide,
                    bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                    space: colorSpace,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                        | CGImageAlphaInfo.premultipliedFirst.rawValue
                )
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            guard let context else {
                Diagnostics.log("Unable to create IOSurface overlay context")
                break
            }
            context.scaleBy(x: scale, y: scale)
            created.append(
                OverlayPixelBuffer(
                    pixelBuffer: pixelBuffer,
                    surface: surface,
                    context: context
                )
            )
        }
        if created.count == 3 {
            buffers = created
            return
        }
        fallbackContext = CGContext(
            data: nil,
            width: pixelSide,
            height: pixelSide,
            bitsPerComponent: 8,
            bytesPerRow: pixelSide * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                | CGImageAlphaInfo.premultipliedFirst.rawValue
        )
        fallbackContext?.scaleBy(x: scale, y: scale)
    }

    private func drawFrame(side: CGFloat) -> Any? {
        let canvas = CGRect(x: 0, y: 0, width: side, height: side)
        let canvasSize = canvas.size
        if !buffers.isEmpty {
            let buffer = buffers[bufferIndex]
            bufferIndex = (bufferIndex + 1) % buffers.count
            guard CVPixelBufferLockBaseAddress(buffer.pixelBuffer, []) == kCVReturnSuccess else {
                return nil
            }
            buffer.context.clear(canvas)
            surface.render(in: buffer.context, canvasSize: canvasSize)
            CVPixelBufferUnlockBaseAddress(buffer.pixelBuffer, [])
            return buffer.surface
        }
        guard let fallbackContext else {
            return nil
        }
        fallbackContext.clear(canvas)
        surface.render(in: fallbackContext, canvasSize: canvasSize)
        return fallbackContext.makeImage()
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
    private let sharedCursorProvider = SharedCursorSnapshotProvider()
    private let protectedSurfaceDetector = ProtectedSurfaceDetector()
    private let fullscreenDetector = FullscreenDetector()
    private let recoveryGuard = CursorRecoveryGuard()
    private let inputMonitor = GlobalInputMonitor()
    private let environmentQueue = DispatchQueue(
        label: "com.librajiang.MorphCursor.environment",
        qos: .utility
    )

    private var settings: CursorSettings
    private var panel: CursorOverlayPanel?
    private var overlayView: CursorOverlayView?
    private var timer: DispatchSourceTimer?
    private var lastSnapshot: CursorSnapshot?
    private var environmentProbeInFlight = false
    private var environmentProbeGeneration = 0
    private var nextCursorReassertTime: CFTimeInterval = 0
    private var nativeYieldUntil: CFTimeInterval = 0
    private var nativeProbeUntil: CFTimeInterval = 0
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
    private var currentScreenFrame: CGRect?
    private var currentBackingScale: CGFloat = 0
    private var scheduledRefreshRate = 0
    private var fullscreenDetected = false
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
            allowPollingFallback: false
        )
        scheduleTimer(active: true)
    }

    func stop() {
        guard isStarted else {
            return
        }
        isStarted = false
        environmentProbeGeneration += 1
        environmentProbeInFlight = false
        timer?.cancel()
        timer = nil
        inputMonitor.stop()
        cursorController.restore()
        sharedCursorProvider.deactivate()
        nextCursorReassertTime = 0
        nativeYieldUntil = 0
        nativeProbeUntil = 0
        recoveryGuard.cancel()
        panel?.orderOut(nil)
        panel = nil
        overlayView = nil
        surface.setVisible(false)
    }

    func applySettings(_ newSettings: CursorSettings) {
        let previousRefreshRate = settings.refreshRate
        settings = newSettings.normalize()
        surface.applySettings(settings)
        if !settings.pauseInFullscreen && fullscreenActive {
            fullscreenActive = false
        }
        if isStarted,
           !isPaused,
           !isIdle,
           previousRefreshRate != settings.refreshRate {
            lastRenderTime = 0
            pacer.reset()
            scheduleTimer(active: true)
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
            sharedCursorProvider.deactivate()
            nextCursorReassertTime = 0
            nativeYieldUntil = 0
            nativeProbeUntil = 0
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
        SessionStateDetector.invalidateCache()
        environmentProbeGeneration += 1
        environmentProbeInFlight = false
        lastEnvironmentCheck = 0
        switch event {
        case .systemWillSleep, .screensDidSleep, .sessionResignedActive, .screenLocked, .systemWillPowerOff:
            finder.reset()
            pendingFinderInterrupt = false
            surface.cancelFinder()
            surface.setVisible(false)
            panel?.orderOut(nil)
            cursorController.handleSystemWillSleep()
            sharedCursorProvider.deactivate()
            nextCursorReassertTime = 0
            nativeYieldUntil = 0
            nativeProbeUntil = 0
            lastSnapshot = nil
            resetFollowOnResume = true
        case .systemDidWake, .screensDidWake, .sessionBecameActive, .screenUnlocked,
             .screenParametersChanged, .activeSpaceChanged:
            currentScreenFrame = nil
            currentBackingScale = 0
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
        if inputMonitor.hasKeyboardListeningPermission {
            _ = inputMonitor.startKeyboardMonitoring(
                requestPermission: false,
                allowPollingFallback: false
            )
        } else if finder.frame.active && !finder.frame.retracting {
            _ = inputMonitor.startKeyboardMonitoring(
                requestPermission: false,
                allowPollingFallback: true
            )
        } else if inputMonitor.keyboardMonitoringMode != .none {
            inputMonitor.stopKeyboardMonitoring()
        }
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
        let initialScreen = NSScreen.main ?? NSScreen.screens.first
        let initialFrame = initialScreen?.frame
            ?? CGRect(x: 0, y: 0, width: 320, height: 320)
        let view = CursorOverlayView(
            surface: surface,
            frame: CGRect(origin: .zero, size: initialFrame.size)
        )
        let panel = CursorOverlayPanel(
            contentRect: initialFrame,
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
        panel.setFrame(initialFrame, display: false)
        panel.contentView = view
        view.syncRootLayer()
        panel.orderOut(nil)
        self.panel = panel
        overlayView = view
        currentScreenFrame = initialFrame
        currentBackingScale = initialScreen?.backingScaleFactor ?? 1
    }

    private func scheduleTimer(active: Bool) {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        if active {
            let refreshRate = effectiveRefreshRate()
            scheduledRefreshRate = refreshRate
            let intervalNanoseconds = max(
                1_000_000,
                Int(1_000_000_000.0 / Double(refreshRate))
            )
            timer.schedule(
                deadline: .now(),
                repeating: .nanoseconds(intervalNanoseconds),
                leeway: .microseconds(500)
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
        case .keyDown:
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
            nextCursorReassertTime = 0
            surface.setVisible(false)
            finder.reset()
            pendingFinderInterrupt = false
            lastSnapshot = nil
            resetFollowOnResume = true
            return
        }

        let snapshot = tracker.snapshot(includeVisibility: false)
        let inputChanged = lastSnapshot.map {
            abs($0.location.x - snapshot.location.x) >= 0.01
                || abs($0.location.y - snapshot.location.y) >= 0.01
                || $0.state != snapshot.state
                || $0.leftButtonDown != snapshot.leftButtonDown
                || $0.rightButtonDown != snapshot.rightButtonDown
                || $0.middleButtonDown != snapshot.middleButtonDown
        } ?? true

        var environmentChanged = false
        if !environmentProbeInFlight,
           lastEnvironmentCheck == 0 || now - lastEnvironmentCheck >= 0.15 {
            environmentProbeInFlight = true
            lastEnvironmentCheck = now
            let generation = environmentProbeGeneration
            let detector = protectedSurfaceDetector
            let location = snapshot.location
            environmentQueue.async { [weak self] in
                let detected = detector.detect(at: location)
                DispatchQueue.main.async {
                    guard let self,
                          self.isStarted,
                          generation == self.environmentProbeGeneration else {
                        return
                    }
                    self.environmentProbeInFlight = false
                    if detected != self.protectedSurface {
                        self.protectedSurface = detected
                        self.wakeJustTriggered = true
                        self.pacer.reset()
                        self.wake()
                    }
                }
            }
        }
        let forceFullscreen = lastFullscreenCheck == 0
            || now - lastFullscreenCheck >= 0.35
        if forceFullscreen {
            let detection = fullscreenDetector.detect(
                protectedSurfaceActive: protectedSurface != nil
            )
            fullscreenDetected = detection.isFullscreen
            let active = settings.pauseInFullscreen && detection.isFullscreen
            if active != fullscreenActive {
                fullscreenActive = active
                environmentChanged = true
            }
            lastFullscreenCheck = now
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
               targetRefreshRate: min(240, effectiveRefreshRate() + 1)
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

        let screenshotSurfaceActive = protectedSurface?.kind == .screenshotUI
        let renderState = screenshotSurfaceActive
            ? CursorVisibilityPolicy.resolveScreenshotCursorState(
                systemState: snapshot.state,
                fingerprint: snapshot.cursorFingerprint,
                bundleIdentifier: protectedSurface?.bundleIdentifier,
                ownerName: protectedSurface?.ownerName
            )
            : snapshot.state
        let stateKnown = renderState != .unknown
        let isProtected = protectedSurface != nil && !screenshotSurfaceActive
        let shellFallback = !isProtected || settings.shellCursorFallback
        let drawOverlay = stateKnown && shellFallback
        let sharedCursorActive = drawOverlay && settings.hideNativeCursor
        if sharedCursorActive {
            sharedCursorProvider.update(
                settings: settings,
                state: renderState,
                active: true
            )
            if handleNativeCursorYield(
                now: now,
                snapshot: snapshot,
                frameStart: frameStart,
                inputChanged: inputChanged
            ) {
                return
            }
        }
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
        let fullscreenFinderAllowed = CursorVisibilityPolicy.shouldAllowFinderInFullscreen(
            settings: settings,
            fullscreenDetected: fullscreenDetected,
            protectedSurface: isProtected
        )
        let finderBlocked = CursorVisibilityPolicy.shouldBlockFinder(
            settings: settings,
            fullscreenDetected: fullscreenDetected,
            staticMode: staticMode,
            protectedSurface: isProtected
        )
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
            blocked: finderBlocked,
            pressed: pressed
        )
        if wasFinding != finding.active || wasRetracting != finding.retracting {
            if wasFinding && !finding.active {
                motion.reset(target)
                if wasRetracting || pressed {
                    surface.cancelFinder()
                }
            }
        }
        if finding.active && !finding.retracting
            && inputMonitor.keyboardMonitoringMode == .none {
            _ = inputMonitor.startKeyboardMonitoring(
                requestPermission: false,
                allowPollingFallback: true
            )
        } else if !finding.active
            && (inputMonitor.keyboardMonitoringMode == .polling
                || (inputMonitor.keyboardMonitoringMode == .globalMonitor
                    && !inputMonitor.hasKeyboardListeningPermission)) {
            inputMonitor.stopKeyboardMonitoring()
        }
        let animatedFinder = fullscreenFinderAllowed
            && (finding.active || finding.retracting || wasFinding)
        let effectiveStaticMode = staticMode && !animatedFinder

        let leftRising = snapshot.leftButtonDown && !previousLeft
        let rightRising = snapshot.rightButtonDown && !previousRight
        let middleRising = snapshot.middleButtonDown && !previousMiddle
        if !effectiveStaticMode && (leftRising || rightRising || middleRising)
            && settings.clickAnchorSnap {
            motion.snapToward(target)
        }
        if !effectiveStaticMode && leftRising && snapshot.state == .forbidden {
            surface.triggerForbiddenFeedback()
        }
        previousLeft = snapshot.leftButtonDown
        previousRight = snapshot.rightButtonDown
        previousMiddle = snapshot.middleButtonDown

        let visualPosition: SIMD2<Double>
        if effectiveStaticMode {
            motion.reset(target)
            surface.resetNativeFrame(state: renderState)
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
        let center = finding.active ? target : visualPosition
        let overlayPosition = positionOverlay(center: center)

        surface.setFinder(finding)
        surface.updateCursor(
            at: CGPoint(x: anchor, y: anchor),
            state: renderState,
            leftPressed: !effectiveStaticMode && snapshot.leftButtonDown,
            rightPressed: !effectiveStaticMode && snapshot.rightButtonDown,
            middlePressed: !effectiveStaticMode && snapshot.middleButtonDown,
            deltaSeconds: delta,
            velocity: effectiveStaticMode ? .zero : motion.velocity,
            framesPerSecond: smoothedFrameMilliseconds <= 0
                ? 0
                : 1000 / smoothedFrameMilliseconds,
            updateMilliseconds: lastUpdateMilliseconds
        )
        if let overlayPosition {
            overlayView?.renderFrame(
                center: overlayPosition.center,
                anchor: anchor,
                backingScale: overlayPosition.scale
            )
        }
        if panel?.isVisible != true {
            panel?.orderFrontRegardless()
        }
        if settings.hideNativeCursor {
            if !cursorController.wantsToHideCursor || now >= nextCursorReassertTime {
                cursorController.setHidden(true)
                nextCursorReassertTime = now + 0.5
            }
        } else {
            if cursorController.wantsToHideCursor {
                cursorController.setHidden(false)
            }
            sharedCursorProvider.deactivate()
            nextCursorReassertTime = 0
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
        overlayView?.clearFrame()
        cursorController.setHidden(false)
        sharedCursorProvider.deactivate()
        nextCursorReassertTime = 0
        nativeYieldUntil = 0
        nativeProbeUntil = 0
        surface.setVisible(false)
        finder.reset()
        motion.reset(.zero)
        pendingFinderInterrupt = false
        resetFollowOnResume = true
    }

    private func handleNativeCursorYield(
        now: CFTimeInterval,
        snapshot: CursorSnapshot,
        frameStart: CFTimeInterval,
        inputChanged: Bool
    ) -> Bool {
        let hidden = cursorController.isCursorHidden
        if nativeProbeUntil > 0 {
            if !hidden {
                nativeProbeUntil = 0
                nativeYieldUntil = now + 0.35
                return yieldOverlayToNative(
                    now: now,
                    snapshot: snapshot,
                    frameStart: frameStart,
                    inputChanged: inputChanged
                )
            } else if now < nativeProbeUntil {
                return yieldOverlayToNative(
                    now: now,
                    snapshot: snapshot,
                    frameStart: frameStart,
                    inputChanged: inputChanged
                )
            } else {
                nativeProbeUntil = 0
            }
        } else if nativeYieldUntil > 0 {
            if hidden {
                nativeYieldUntil = 0
            } else if now < nativeYieldUntil {
                return yieldOverlayToNative(
                    now: now,
                    snapshot: snapshot,
                    frameStart: frameStart,
                    inputChanged: inputChanged
                )
            } else {
                _ = cursorController.reassertHidden(force: true)
                nativeYieldUntil = 0
                nativeProbeUntil = now + 0.06
                return yieldOverlayToNative(
                    now: now,
                    snapshot: snapshot,
                    frameStart: frameStart,
                    inputChanged: inputChanged
                )
            }
        } else if !hidden && cursorController.wantsToHideCursor {
            nativeYieldUntil = now + 0.35
            return yieldOverlayToNative(
                now: now,
                snapshot: snapshot,
                frameStart: frameStart,
                inputChanged: inputChanged
            )
        }
        return false
    }

    private func yieldOverlayToNative(
        now: CFTimeInterval,
        snapshot: CursorSnapshot,
        frameStart: CFTimeInterval,
        inputChanged: Bool
    ) -> Bool {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
        }
        overlayView?.clearFrame()
        surface.setVisible(false)
        finder.reset()
        motion.reset(.zero)
        pendingFinderInterrupt = false
        resetFollowOnResume = true
        lastSnapshot = snapshot
        previousLeft = snapshot.leftButtonDown
        previousRight = snapshot.rightButtonDown
        previousMiddle = snapshot.middleButtonDown
        recordFrame(start: frameStart)
        updateIdle(now: now, inputChanged: inputChanged, canSleep: false)
        return true
    }

    private func finderAnchor(for frame: FinderFrame) -> CGFloat {
        guard frame.active else {
            return 160
        }
        let base = settings.finderStars ? 200.0 : 160.0
        let required = 32 * ceil(settings.cursorSize * Double(settings.finderZoom) * 1.70)
        return CGFloat(min(max(base, required), 1_200))
    }

    private func positionOverlay(
        center: SIMD2<Double>
    ) -> (center: CGPoint, scale: CGFloat)? {
        guard let panel else {
            return nil
        }
        let point = CGPoint(x: center.x, y: center.y)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let screen {
            let screenChanged = currentScreenFrame != screen.frame
            let scaleChanged = currentBackingScale != screen.backingScaleFactor
            if screenChanged || scaleChanged {
                currentScreenFrame = screen.frame
                currentBackingScale = screen.backingScaleFactor
                if panel.frame != screen.frame {
                    panel.setFrame(screen.frame, display: false)
                }
                if screenChanged || overlayView?.frame.size != screen.frame.size {
                    overlayView?.frame = CGRect(origin: .zero, size: screen.frame.size)
                    overlayView?.syncRootLayer()
                }
                let newRate = effectiveRefreshRate(for: point)
                if newRate != scheduledRefreshRate, isStarted, !isPaused, !isIdle {
                    lastRenderTime = 0
                    pacer.reset()
                    scheduleTimer(active: true)
                }
            }
        }
        let screenOrigin = screen?.frame.origin ?? .zero
        return (
            center: CGPoint(
                x: CGFloat(center.x) - screenOrigin.x,
                y: CGFloat(center.y) - screenOrigin.y
            ),
            scale: screen?.backingScaleFactor ?? max(currentBackingScale, 1)
        )
    }

    private func effectiveRefreshRate(for point: CGPoint? = nil) -> Int {
        let location = point ?? CGPoint(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(location) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let displayMaximum = screen?.maximumFramesPerSecond ?? 60
        return min(max(settings.refreshRate, 30), max(displayMaximum, 30), 240)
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
            nextCursorReassertTime = now + 0.5
            scheduleTimer(active: false)
        }
    }
}
