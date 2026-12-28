import AppKit
import MorphCursorCore
import MorphCursorRendering
import SwiftUI

@MainActor
final class PointerPreviewModel: ObservableObject {
    @Published var pressToken = 0
    @Published var pressedButton = 0
    @Published var releaseToken = 0
    @Published var hold = false
    @Published var replayToken = 0
    @Published var colorPreviewToken = 0

    func press(_ button: Int, hold: Bool = false) {
        pressedButton = button
        self.hold = hold
        pressToken += 1
    }

    func release(_ button: Int? = nil) {
        pressedButton = button ?? pressedButton
        hold = false
        releaseToken += 1
    }

    func replayLastPress() {
        replayToken += 1
    }

    func previewColor() {
        colorPreviewToken += 1
    }
}

@MainActor
final class FinderPreviewModel: ObservableObject {
    @Published var playToken = 0
    @Published var fast = true
    @Published var shownZoom = 1.0
    private var scheduledRequest = 0
    private var scheduledTask: Task<Void, Never>?

    func play(fast: Bool) {
        scheduledRequest &+= 1
        scheduledTask?.cancel()
        scheduledTask = nil
        self.fast = fast
        shownZoom = 1
        playToken += 1
    }

    func schedulePlay(fast: Bool, delayNanoseconds: UInt64 = 120_000_000) {
        scheduledRequest &+= 1
        let request = scheduledRequest
        scheduledTask?.cancel()
        scheduledTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled,
                  let self,
                  request == self.scheduledRequest else {
                return
            }
            self.play(fast: fast)
        }
    }

    func cancelScheduledPlay() {
        scheduledRequest &+= 1
        scheduledTask?.cancel()
        scheduledTask = nil
    }
}

private struct PreviewGeometry {
    let centerX: CGFloat
    let centerY: CGFloat
    let extent: CGFloat

    init(style: CursorBaseStyle) {
        switch style {
        case .chevron:
            centerX = 7.4
            centerY = 8.8
            extent = 20
        case .dot:
            centerX = 0
            centerY = 0
            extent = 15
        case .windowsArrow:
            centerX = 6.8
            centerY = 10.5
            extent = 26
        default:
            centerX = 6.7
            centerY = 10.4
            extent = 25
        }
    }
}

final class PointerPreviewNSView: NSView {
    var settings = CursorSettings() {
        didSet { rebuild() }
    }
    var large = false
    var thumbnail = false
    weak var model: PointerPreviewModel?

    private let surface = CursorSurface()
    private var timer: Timer?
    private var heldButtons = 0
    private var activeButton = 0
    private var pressStart = Date()
    private var previousTime = 0.0
    private var releaseAt = 0.0
    private var lastPressToken = 0
    private var lastReleaseToken = 0
    private var lastReplayToken = 0
    private var lastColorToken = 0
    private var previewZoom: CGFloat = 0.74

    override var isFlipped: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            timer?.invalidate()
            timer = nil
        }
    }

    override func layout() {
        super.layout()
        rebuild()
    }

    func sync(with model: PointerPreviewModel?) {
        self.model = model
        guard let model else {
            return
        }
        if model.pressToken != lastPressToken {
            lastPressToken = model.pressToken
            press(model.pressedButton, hold: model.hold)
        }
        if model.releaseToken != lastReleaseToken {
            lastReleaseToken = model.releaseToken
            release(model.pressedButton)
        }
        if model.replayToken != lastReplayToken {
            lastReplayToken = model.replayToken
            replay(preferColor: false)
        }
        if model.colorPreviewToken != lastColorToken {
            lastColorToken = model.colorPreviewToken
            replay(preferColor: true)
        }
    }

    private func rebuild() {
        let geometry = PreviewGeometry(style: settings.baseStyle)
        let fit = min(bounds.width > 0 ? bounds.width : 280, bounds.height > 0 ? bounds.height : 200)
            / geometry.extent
        previewZoom = thumbnail
            ? max(0.35, min(fit * 0.82, 1.0))
            : max(0.45, min(fit * (large ? 0.62 : 0.58), 1.35))
        var configured = settings
        configured.cursorSize = Double(previewZoom)
        configured.showDiagnostics = false
        surface.configure(settings: configured)
        surface.setVisible(true)
        updateCursor(delta: 1.0 / 60.0)
        needsDisplay = true
    }

    private func previewPosition() -> CGPoint {
        let geometry = PreviewGeometry(style: settings.baseStyle)
        return CGPoint(
            x: bounds.midX - geometry.centerX * previewZoom,
            y: bounds.midY - geometry.centerY * previewZoom
        )
    }

    private func updateCursor(delta: Double, velocity: SIMD2<Double> = .zero) {
        guard bounds.width > 0, bounds.height > 0 else {
            return
        }
        surface.updateCursor(
            at: previewPosition(),
            state: .arrow,
            leftPressed: heldButtons & 1 != 0,
            rightPressed: heldButtons & 4 != 0,
            middlePressed: heldButtons & 2 != 0,
            deltaSeconds: delta,
            velocity: velocity,
            framesPerSecond: 60,
            updateMilliseconds: 0
        )
        needsDisplay = true
    }

    func press(_ button: Int, hold: Bool = false) {
        guard settings.baseStyle != .dot || button >= 0 else {
            return
        }
        activeButton = button
        heldButtons = hold ? heldButtons | (1 << button) : 0
        releaseAt = hold ? 0 : 0.28
        pressStart = Date()
        previousTime = 0
        startTimer()
        updateCursor(delta: 1.0 / 60.0)
    }

    func release(_ button: Int? = nil) {
        guard heldButtons != 0 else {
            return
        }
        if let button {
            heldButtons &= ~(1 << button)
        } else {
            heldButtons = 0
        }
        previousTime = Date().timeIntervalSince(pressStart)
        startTimer()
        updateCursor(delta: 1.0 / 120.0)
    }

    func replay(preferColor: Bool) {
        let animations = [
            settings.leftButtonAnimation,
            settings.middleButtonAnimation,
            settings.rightButtonAnimation
        ]
        var button = preferColor
            ? animations.firstIndex(of: .secondary)
            : activeButton
        if button == nil {
            button = animations.firstIndex(of: .squeeze)
        }
        if button == nil || animations[button!] == .none {
            button = animations.firstIndex(where: { $0 != .none })
        }
        if let button {
            press(button)
        }
    }

    private func startTimer() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        let time = Date().timeIntervalSince(pressStart)
        let delta = min(max(time - previousTime, 1.0 / 120.0), 0.04)
        previousTime = time
        let down = heldButtons != 0 || time < releaseAt
        let buttons = heldButtons != 0 ? heldButtons : (down ? (1 << activeButton) : 0)
        if buttons != heldButtons {
            heldButtons = buttons
        }
        updateCursor(delta: delta)
        if time >= releaseAt && heldButtons == 0 && !surface.isAnimating {
            timer?.invalidate()
            timer = nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        context.clear(bounds)
        surface.render(in: context, canvasSize: bounds.size)
    }
}

struct PointerPreviewView: NSViewRepresentable {
    let settings: CursorSettings
    let large: Bool
    @ObservedObject var model: PointerPreviewModel

    func makeNSView(context: Context) -> PointerPreviewNSView {
        let view = PointerPreviewNSView(frame: .zero)
        view.large = large
        view.settings = settings
        view.sync(with: model)
        return view
    }

    func updateNSView(_ nsView: PointerPreviewNSView, context: Context) {
        if nsView.settings != settings || nsView.large != large {
            nsView.large = large
            nsView.settings = settings
        }
        nsView.sync(with: model)
    }
}

struct PointerThumbnailView: NSViewRepresentable {
    let settings: CursorSettings

    func makeNSView(context: Context) -> PointerPreviewNSView {
        let view = PointerPreviewNSView(frame: .zero)
        view.thumbnail = true
        view.settings = settings
        return view
    }

    func updateNSView(_ nsView: PointerPreviewNSView, context: Context) {
        if nsView.settings != settings {
            nsView.settings = settings
        }
    }
}

final class FinderPreviewNSView: NSView {
    var settings = CursorSettings() {
        didSet { configure() }
    }
    weak var model: FinderPreviewModel?

    private let surface = CursorSurface()
    private let finder = PointerFinder()
    private var timer: Timer?
    private var startDate = Date()
    private var sample = 0
    private var pressed = false
    private var previous = SIMD2<Double>.zero
    private var fast = true
    private var lastPlayToken = 0
    private var lastShownZoom = 1.0
    private var hasSyncedModel = false

    override var isFlipped: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        timer?.invalidate()
    }

    override func layout() {
        super.layout()
        if !finder.frame.active {
            drawRestPointer()
        }
        needsDisplay = true
    }

    func sync(with model: FinderPreviewModel?) {
        self.model = model
        guard let model else {
            return
        }
        guard hasSyncedModel else {
            hasSyncedModel = true
            lastPlayToken = model.playToken
            lastShownZoom = model.shownZoom
            return
        }
        if model.playToken != lastPlayToken {
            lastPlayToken = model.playToken
            play(fast: model.fast)
        }
    }

    private func configure() {
        var preview = settings
        preview.cursorSize = 0.75
        preview.showDiagnostics = false
        surface.configure(settings: preview)
        stop()
    }

    func play(fast: Bool) {
        stop()
        self.fast = fast
        guard settings.finderEnabled else {
            return
        }
        startDate = Date()
        let newTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.advance(to: Date().timeIntervalSince(self.startDate))
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        sample = 0
        pressed = false
        previous = .zero
        finder.reset()
        surface.setVisible(false)
        surface.setFinder(.rest)
        drawRestPointer()
        model?.shownZoom = 1
        needsDisplay = true
    }

    private func drawRestPointer() {
        surface.updateCursor(
            at: previewPosition(origin: CGPoint(x: -26, y: -22)),
            state: .arrow,
            leftPressed: false,
            rightPressed: false,
            middlePressed: false,
            deltaSeconds: 1.0 / 60.0,
            velocity: .zero,
            framesPerSecond: 60,
            updateMilliseconds: 0
        )
    }

    func interrupt() {
        if finder.frame.active {
            pressed = true
            advance(to: Date().timeIntervalSince(startDate))
        } else {
            stop()
        }
    }

    func advance(to seconds: Double) {
        let dt = 1.0 / 120.0
        let target = Int(min(3, seconds) / dt)
        let allowedEnd = min(target, sample + 8)
        while sample < allowedEnd {
            if sample == 0 {
                _ = finder.step(
                    position: .zero,
                    dt: dt,
                    dpi: 1,
                    settings: previewSettings()
                )
            }
            sample += 1
            let time = Double(sample) * dt
            let amplitude = fast
                ? 75 + 102 * min(max((time - 0.52) / 0.81, 0), 1)
                : 72
            let phase = time * (fast ? 10 : 9) * Double.pi
            let x = time < 2 ? sin(phase) * amplitude : 0
            let point = pressed ? previous : SIMD2<Double>(x, x * 0.15)
            let frame = finder.step(
                position: point,
                dt: dt,
                dpi: 1,
                settings: previewSettings(),
                pressed: pressed
            )
            let origin = CGPoint(
                x: point.x * 0.23 - 26,
                y: point.y * 0.36 - 22
            )
            surface.setFinder(frame)
            surface.updateCursor(
                at: previewPosition(origin: origin),
                state: .arrow,
                leftPressed: false,
                rightPressed: false,
                middlePressed: false,
                deltaSeconds: dt,
                velocity: (point - previous) * 120,
                framesPerSecond: 60,
                updateMilliseconds: 0
            )
            previous = point
        }
        let rounded = (finder.frame.scale * 10).rounded() / 10
        if rounded != lastShownZoom {
            lastShownZoom = rounded
            model?.shownZoom = rounded
        }
        needsDisplay = true
        if seconds >= 3 || (pressed && !finder.frame.active) {
            timer?.invalidate()
            timer = nil
        }
    }

    private func previewSettings() -> CursorSettings {
        var preview = settings
        preview.cursorSize = 0.75
        preview.showDiagnostics = false
        return preview
    }

    private func previewPosition(origin: CGPoint) -> CGPoint {
        CGPoint(
            x: bounds.midX + origin.x,
            y: bounds.midY + origin.y
        )
    }

    override func mouseDown(with event: NSEvent) {
        interrupt()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        context.clear(bounds)
        surface.render(in: context, canvasSize: bounds.size)
    }
}

struct FinderPreviewView: NSViewRepresentable {
    let settings: CursorSettings
    @ObservedObject var model: FinderPreviewModel

    func makeNSView(context: Context) -> FinderPreviewNSView {
        let view = FinderPreviewNSView(frame: .zero)
        view.settings = settings
        view.sync(with: model)
        return view
    }

    func updateNSView(_ nsView: FinderPreviewNSView, context: Context) {
        if nsView.settings != settings {
            nsView.settings = settings
        }
        nsView.sync(with: model)
    }
}
