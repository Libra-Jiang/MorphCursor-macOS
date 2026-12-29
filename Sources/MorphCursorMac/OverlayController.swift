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
    var effectsOnly = false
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

    func renderFrame(center: CGPoint, anchor: CGFloat, backingScale: CGFloat) -> Bool {
        let side = max(anchor * 2, 1)
        let scale = max(backingScale, 1)
        ensureResources(side: side, scale: scale)
        guard let image = drawFrame(side: side) else {
            return false
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorLayer.contentsScale = scale
        cursorLayer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        cursorLayer.contents = image
        cursorLayer.position = center
        CATransaction.commit()
        return true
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
        func render(_ context: CGContext) {
            if effectsOnly {
                surface.renderHybridEffects(in: context, canvasSize: canvasSize)
            } else {
                surface.render(in: context, canvasSize: canvasSize)
            }
        }
        if !buffers.isEmpty {
            let buffer = buffers[bufferIndex]
            bufferIndex = (bufferIndex + 1) % buffers.count
            guard CVPixelBufferLockBaseAddress(buffer.pixelBuffer, []) == kCVReturnSuccess else {
                return nil
            }
            buffer.context.clear(canvas)
            render(buffer.context)
            CVPixelBufferUnlockBaseAddress(buffer.pixelBuffer, [])
            return buffer.surface
        }
        guard let fallbackContext else {
            return nil
        }
        fallbackContext.clear(canvas)
        render(fallbackContext)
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
    private let nativeCursor: NativeCursorSession?
    private let trial: HybridTrial?
    private let sharedCursorProvider: SharedCursorSnapshotProvider?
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
    private var cursorSession = CursorSession()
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

    init(settings: CursorSettings, hybrid: Bool = false, trial: HybridTrial? = nil) {
        self.settings = settings.normalize()
        self.trial = trial
        nativeCursor = hybrid ? NativeCursorSession() : nil
        sharedCursorProvider = hybrid ? nil : SharedCursorSnapshotProvider()
        surface = CursorSurface(settings: self.settings)
        tracker = CursorTracker(installsButtonMonitors: trial == nil)
        cursorController = SystemCursorController(recoveryGuard: recoveryGuard)
    }

    func start() {
        guard !isStarted else {
            return
        }
        isStarted = true
        createPanel()
        if nativeCursor == nil {
            do {
                try recoveryGuard.start()
            } catch {
                Diagnostics.log("Cursor recovery guard unavailable: \(error.localizedDescription)")
            }
        }
        if trial != nil {
            scheduleTimer(active: true)
            return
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
        if let nativeCursor {
            nativeCursor.restore()
            Diagnostics.log("Hybrid cursor verified=\(nativeCursor.accepted) rejected=\(nativeCursor.rejected) displaced=\(nativeCursor.displaced)")
        }
        for _ in 0..<3 where cursorController.ownsHide {
            cursorController.restore()
        }
        sharedCursorProvider?.deactivate()
        recoveryGuard.cancel()
        panel?.orderOut(nil)
        panel = nil
        overlayView = nil
        surface.setVisible(false)
    }

    func applySettings(_ newSettings: CursorSettings) {
        nativeCursor?.restore()
        tracker.stateDetector.resetCache()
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
            hideOverlayAndRestoreNative()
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
        lastFullscreenCheck = 0
        protectedSurface = nil
        trial?.invalidate()
        cursorSession.handle(event)
        lastSnapshot = nil
        tracker.stateDetector.resetCache()
        guard !cursorSession.isSuspended else {
            hideOverlayAndRestoreNative()
            return
        }
        switch event {
        case .applicationActivated, .applicationDeactivated:
            break
        default:
            currentScreenFrame = nil
            currentBackingScale = 0
            resetFollowOnResume = true
        }
        cursorController.surfaceChanged()
        nativeCursor?.surfaceChanged()
        wakeJustTriggered = true
        wake()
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
        view.effectsOnly = nativeCursor != nil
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
        guard isStarted, !isPaused, !cursorSession.isSuspended else {
            if cursorController.ownsHide { cursorController.restore() }
            return
        }
        let now = CACurrentMediaTime()
        let session = protectedSurfaceDetector.currentSessionState()
        guard session.isInteractive, !session.isSecureInputEnabled else {
            trial?.invalidate()
            hideOverlayAndRestoreNative()
            lastSnapshot = nil
            return
        }

        let observed = tracker.snapshot(includeVisibility: false)
        let snapshot = nativeCursor?.sourceSnapshot(observed) ?? observed
        let inputChanged = lastSnapshot.map {
            abs($0.location.x - snapshot.location.x) >= 0.01
                || abs($0.location.y - snapshot.location.y) >= 0.01
                || $0.state != snapshot.state
                || $0.cursorFingerprint != snapshot.cursorFingerprint
                || $0.cursorHotspot != snapshot.cursorHotspot
                || $0.leftButtonDown != snapshot.leftButtonDown
                || $0.rightButtonDown != snapshot.rightButtonDown
                || $0.middleButtonDown != snapshot.middleButtonDown
        } ?? true

        let cursorBecameUnknown = snapshot.state == .unknown
            && lastSnapshot?.state != .unknown
        let nativeRevealedAtRest = isIdle && cursorController.ownsHide
            && (CursorVisibilitySPI.isVisible() != false
                || panel?.isVisible != true
                || panel?.isOnActiveSpace != true)
        if nativeRevealedAtRest {
            wake()
        }
        if let surface = protectedSurface,
           !surface.bounds.contains(protectedSurfaceDetector.quartzPoint(fromAppKit: snapshot.location)) {
            protectedSurface = nil
            cursorController.surfaceChanged()
            nativeCursor?.surfaceChanged()
            lastEnvironmentCheck = 0
        }
        if let trial, let nativeCursor {
            let point = protectedSurfaceDetector.quartzPoint(fromAppKit: snapshot.location)
            trial.sample(
                now: now, point: point,
                native: nativeCursor, detector: tracker.stateDetector
            )
        }

        var environmentChanged = false
        if !environmentProbeInFlight,
           cursorBecameUnknown || nativeRevealedAtRest
               || lastEnvironmentCheck == 0 || now - lastEnvironmentCheck >= 0.15 {
            environmentProbeInFlight = true
            lastEnvironmentCheck = now
            let generation = environmentProbeGeneration
            let detector = protectedSurfaceDetector
            let location = snapshot.location
            environmentQueue.async { [weak self] in
                let observation = detector.observe(quartzPoint: detector.quartzPoint(fromAppKit: location))
                let detected = observation.surface
                DispatchQueue.main.async {
                    guard let self,
                          self.isStarted,
                          generation == self.environmentProbeGeneration else {
                        return
                    }
                    self.environmentProbeInFlight = false
                    let point = detector.quartzPoint(fromAppKit: NSEvent.mouseLocation)
                    let completedAt = CACurrentMediaTime()
                    if completedAt - now > TrialAttribution.maximumGap {
                        self.trial?.invalidate()
                        self.lastEnvironmentCheck = 0
                        return
                    }
                    self.trial?.confirm(observation, point: point, now: completedAt)
                    if let detected, !detected.bounds.contains(point) {
                        self.lastEnvironmentCheck = 0
                        return
                    }
                    if detected != self.protectedSurface {
                        if detected?.windowNumber != self.protectedSurface?.windowNumber {
                            self.cursorController.surfaceChanged()
                            self.nativeCursor?.surfaceChanged()
                            self.tracker.stateDetector.resetCache()
                        }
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
        if isIdle && !inputChanged && !environmentChanged && nativeCursor?.needsRetry(at: now) != true {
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

        let isProtected = protectedSurface?.kind.usesShellPreference == true
        guard let renderState = MacCursorRouting.themeState(
            state: snapshot.state,
            fingerprint: snapshot.cursorFingerprint,
            surface: protectedSurface,
            settings: settings
        ) else {
            hideOverlayAndRestoreNative()
            finishNativeFrame(snapshot, now: now, frameStart: frameStart, inputChanged: inputChanged)
            return
        }

        if let nativeCursor {
            guard CursorVisibilitySPI.isVisible() == true else {
                hideOverlayAndRestoreNative()
                finishNativeFrame(snapshot, now: now, frameStart: frameStart, inputChanged: inputChanged, canSleep: false)
                return
            }
            let accepted = nativeCursor.accepted
            nativeCursor.install(snapshot: snapshot, state: renderState, settings: settings, now: now)
            if nativeCursor.accepted != accepted {
                tracker.stateDetector.resetCache()
            }
        } else if cursorController.isWaiting(at: now) {
            syncFallbackSnapshot(state: renderState)
            finishNativeFrame(snapshot, now: now, frameStart: frameStart, inputChanged: inputChanged, canSleep: false)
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
        if trial == nil && finding.active && !finding.retracting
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
        let center = finding.active || nativeCursor != nil ? target : visualPosition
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
        if nativeCursor != nil && !surface.hasHybridEffects {
            if panel?.isVisible == true {
                panel?.orderOut(nil)
                overlayView?.clearFrame()
            }
            lastSnapshot = snapshot
            recordFrame(start: frameStart)
            updateIdle(now: now, inputChanged: inputChanged, canSleep: motion.isSettled(target))
            return
        }
        guard let overlayPosition, let panel, let overlayView,
              overlayView.renderFrame(
                  center: overlayPosition.center,
                  anchor: anchor,
                  backingScale: overlayPosition.scale
              ) else {
            hideOverlayAndRestoreNative()
            finishNativeFrame(snapshot, now: now, frameStart: frameStart, inputChanged: inputChanged, canSleep: false)
            return
        }
        if !panel.isVisible || !panel.isOnActiveSpace {
            panel.orderFrontRegardless()
        }
        if nativeCursor == nil {
            let ready = panel.isVisible && panel.isOnActiveSpace
            guard cursorController.present(now: now, frameReady: ready) else {
                dismissOverlay(sharing: ready ? renderState : nil)
                finishNativeFrame(snapshot, now: now, frameStart: frameStart, inputChanged: inputChanged, canSleep: false)
                return
            }
            sharedCursorProvider?.update(settings: settings, state: renderState)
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
        nativeCursor?.restore()
        cursorController.restore()
        dismissOverlay()
    }

    private func syncFallbackSnapshot(state: CursorState?) {
        guard let sharedCursorProvider else { return }
        if let state, protectedSurface?.kind.sharesThemeDuringNativeFallback == true {
            sharedCursorProvider.update(settings: settings, state: state, captureDuringNativeFallback: true)
        } else {
            sharedCursorProvider.deactivate()
        }
    }

    private func dismissOverlay(sharing state: CursorState? = nil) {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
            overlayView?.clearFrame()
        }
        syncFallbackSnapshot(state: state)
        surface.setVisible(false)
        surface.cancelFinder()
        finder.reset()
        motion.reset(.zero)
        pendingFinderInterrupt = false
        resetFollowOnResume = true
        if inputMonitor.keyboardMonitoringMode == .polling {
            inputMonitor.stopKeyboardMonitoring()
        }
    }

    private func finishNativeFrame(
        _ snapshot: CursorSnapshot,
        now: CFTimeInterval,
        frameStart: CFTimeInterval,
        inputChanged: Bool,
        canSleep: Bool = true
    ) {
        lastSnapshot = snapshot
        previousLeft = snapshot.leftButtonDown
        previousRight = snapshot.rightButtonDown
        previousMiddle = snapshot.middleButtonDown
        recordFrame(start: frameStart)
        updateIdle(now: now, inputChanged: inputChanged, canSleep: canSleep && !cursorController.ownsHide)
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
            scheduleTimer(active: false)
        }
    }
}
