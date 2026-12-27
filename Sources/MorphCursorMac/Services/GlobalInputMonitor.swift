import AppKit
import CoreGraphics
import Foundation

public enum MouseButton: Int, Equatable, Sendable {
    case left = 0
    case right = 1
    case middle = 2
}

public enum GlobalInputEvent: Equatable {
    case mouseMoved(CGPoint)
    case mouseDragged(CGPoint, MouseButton)
    case mouseDown(CGPoint, MouseButton)
    case mouseUp(CGPoint, MouseButton)
    case scroll(CGPoint, deltaX: Double, deltaY: Double)
    case keyDown(keyCode: UInt16, modifiers: NSEvent.ModifierFlags)
    case keyUp(keyCode: UInt16, modifiers: NSEvent.ModifierFlags)
    case modifiersChanged(NSEvent.ModifierFlags)
}

public enum KeyboardMonitoringMode: String, Equatable, Sendable {
    case none
    case globalMonitor
    case polling
}

public final class GlobalInputMonitor {
    private static let screenshotKeyCodes = [20, 21, 23]

    public var onEvent: ((GlobalInputEvent) -> Void)?
    public var onMouseActivity: (() -> Void)?

    public private(set) var isMonitoring = false
    public private(set) var keyboardMonitoringMode: KeyboardMonitoringMode = .none

    private let stateLock = NSLock()
    private var globalMouseMonitors: [Any] = []
    private var localMouseMonitors: [Any] = []
    private var keyEventTap: CFMachPort?
    private var keyEventTapSource: CFRunLoopSource?
    private var observedButtons: [MouseButton: Bool] = [:]
    private var keyPollingTimer: DispatchSourceTimer?
    private var previousKeyStates = [Bool](repeating: false, count: 128)
    private var previousPolledModifiers: NSEvent.ModifierFlags = []
    private var screenshotPollingTimer: DispatchSourceTimer?
    private var previousScreenshotKeyStates = [Bool](repeating: false, count: 3)
    private let keyPollingQueue = DispatchQueue(
        label: "MorphCursorMac.GlobalInputMonitor.keyPolling",
        qos: .utility
    )

    public init() {}

    deinit {
        stop()
    }

    public var hasKeyboardListeningPermission: Bool {
        CGPreflightListenEventAccess()
    }

    public func start(includeKeyboard: Bool = false) {
        if !isMonitoring {
            installMouseMonitors()
            isMonitoring = true
            startScreenshotHotkeyPolling()
        }
        if includeKeyboard {
            _ = startKeyboardMonitoring(requestPermission: false, allowPollingFallback: true)
        }
    }

    public func stop() {
        stopKeyboardMonitoring(restartScreenshotPolling: false)
        stopScreenshotHotkeyPolling()
        let global = globalMouseMonitors
        let local = localMouseMonitors
        globalMouseMonitors.removeAll()
        localMouseMonitors.removeAll()
        global.forEach(NSEvent.removeMonitor)
        local.forEach(NSEvent.removeMonitor)
        isMonitoring = false
    }

    @discardableResult
    public func startKeyboardMonitoring(
        requestPermission: Bool = false,
        allowPollingFallback: Bool = true
    ) -> Bool {
        if keyboardMonitoringMode == .globalMonitor,
           keyEventTap != nil,
           CGPreflightListenEventAccess() {
            return true
        }
        stopKeyboardMonitoring(restartScreenshotPolling: false)

        var hasPermission = CGPreflightListenEventAccess()
        if !hasPermission, requestPermission {
            hasPermission = CGRequestListenEventAccess()
        }

        if hasPermission, installKeyboardEventTap() {
            stopScreenshotHotkeyPolling()
            keyboardMonitoringMode = .globalMonitor
            return true
        }
        if allowPollingFallback {
            stopScreenshotHotkeyPolling()
            startKeyPolling()
            keyboardMonitoringMode = .polling
            return true
        }
        keyboardMonitoringMode = .none
        if isMonitoring {
            startScreenshotHotkeyPolling()
        }
        return false
    }

    @discardableResult
    public func requestKeyboardMonitoring() -> Bool {
        startKeyboardMonitoring(requestPermission: true, allowPollingFallback: true)
    }

    public func stopKeyboardMonitoring() {
        stopKeyboardMonitoring(restartScreenshotPolling: true)
    }

    private func stopKeyboardMonitoring(restartScreenshotPolling: Bool) {
        if let keyEventTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), keyEventTapSource, .commonModes)
            self.keyEventTapSource = nil
        }
        if let keyEventTap {
            CGEvent.tapEnable(tap: keyEventTap, enable: false)
            CFMachPortInvalidate(keyEventTap)
            self.keyEventTap = nil
        }
        keyPollingTimer?.cancel()
        keyPollingTimer = nil
        keyboardMonitoringMode = .none
        if restartScreenshotPolling, isMonitoring {
            startScreenshotHotkeyPolling()
        }
    }

    public func currentButtonStates() -> (left: Bool, right: Bool, middle: Bool) {
        (
            currentButtonState(.left),
            currentButtonState(.right),
            currentButtonState(.middle)
        )
    }

    public func currentButtonState(_ button: MouseButton) -> Bool {
        stateLock.lock()
        let observed = observedButtons[button] ?? false
        stateLock.unlock()
        return Self.sourceButtonState(button) || observed
    }

    public func currentModifiers() -> NSEvent.ModifierFlags {
        Self.modifiers(from: CGEventSource.flagsState(.combinedSessionState))
    }

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
            .scrollWheel
        ]

        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handleMouseEvent(event)
        }) {
            globalMouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handleMouseEvent(event)
            return event
        }) {
            localMouseMonitors.append(local)
        }
    }

    private func installKeyboardEventTap() -> Bool {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
            | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: Self.keyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        keyEventTap = tap
        keyEventTapSource = source
        return true
    }

    private func startKeyPolling() {
        previousKeyStates = Self.scanKeyStates()
        previousPolledModifiers = currentModifiers()

        let timer = DispatchSource.makeTimerSource(queue: keyPollingQueue)
        timer.schedule(deadline: .now() + .milliseconds(50), repeating: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            self?.pollKeyboardState()
        }
        keyPollingTimer = timer
        timer.resume()
    }

    private func startScreenshotHotkeyPolling() {
        guard isMonitoring,
              keyboardMonitoringMode == .none,
              screenshotPollingTimer == nil else {
            return
        }
        previousScreenshotKeyStates = Self.scanScreenshotKeyStates()
        let timer = DispatchSource.makeTimerSource(queue: keyPollingQueue)
        timer.schedule(
            deadline: .now() + .milliseconds(50),
            repeating: .milliseconds(50),
            leeway: .milliseconds(10)
        )
        timer.setEventHandler { [weak self] in
            self?.pollScreenshotHotkeys()
        }
        screenshotPollingTimer = timer
        timer.resume()
    }

    private func stopScreenshotHotkeyPolling() {
        screenshotPollingTimer?.cancel()
        screenshotPollingTimer = nil
    }

    private func pollScreenshotHotkeys() {
        let modifiers = currentModifiers()
        let current = Self.scanScreenshotKeyStates()
        let previous = previousScreenshotKeyStates
        previousScreenshotKeyStates = current
        guard modifiers.contains([.command, .shift]) else {
            return
        }
        for index in current.indices
        where current[index] && !previous[index] {
            deliver(
                .keyDown(
                    keyCode: UInt16(Self.screenshotKeyCodes[index]),
                    modifiers: modifiers
                ),
                isMouseEvent: false
            )
        }
    }

    private func pollKeyboardState() {
        let current = Self.scanKeyStates()
        let modifiers = currentModifiers()
        let previous = previousKeyStates
        previousKeyStates = current

        if modifiers != previousPolledModifiers {
            previousPolledModifiers = modifiers
            deliver(.modifiersChanged(modifiers), isMouseEvent: false)
        }
        for keyCode in 0..<min(current.count, previous.count) where current[keyCode] != previous[keyCode] {
            if current[keyCode] {
                deliver(.keyDown(keyCode: UInt16(keyCode), modifiers: modifiers), isMouseEvent: false)
            } else {
                deliver(.keyUp(keyCode: UInt16(keyCode), modifiers: modifiers), isMouseEvent: false)
            }
        }
    }

    private func handleMouseEvent(_ event: NSEvent) {
        let location = NSEvent.mouseLocation
        switch event.type {
        case .mouseMoved:
            deliver(.mouseMoved(location), isMouseEvent: true)
        case .leftMouseDragged:
            deliver(.mouseDragged(location, .left), isMouseEvent: true)
        case .rightMouseDragged:
            deliver(.mouseDragged(location, .right), isMouseEvent: true)
        case .otherMouseDragged:
            guard event.buttonNumber == 2 else {
                return
            }
            deliver(.mouseDragged(location, .middle), isMouseEvent: true)
        case .leftMouseDown:
            updateObservedButton(.left, pressed: true)
            deliver(.mouseDown(location, .left), isMouseEvent: true)
        case .leftMouseUp:
            updateObservedButton(.left, pressed: false)
            deliver(.mouseUp(location, .left), isMouseEvent: true)
        case .rightMouseDown:
            updateObservedButton(.right, pressed: true)
            deliver(.mouseDown(location, .right), isMouseEvent: true)
        case .rightMouseUp:
            updateObservedButton(.right, pressed: false)
            deliver(.mouseUp(location, .right), isMouseEvent: true)
        case .otherMouseDown:
            guard event.buttonNumber == 2 else {
                return
            }
            updateObservedButton(.middle, pressed: true)
            deliver(.mouseDown(location, .middle), isMouseEvent: true)
        case .otherMouseUp:
            guard event.buttonNumber == 2 else {
                return
            }
            updateObservedButton(.middle, pressed: false)
            deliver(.mouseUp(location, .middle), isMouseEvent: true)
        case .scrollWheel:
            deliver(
                .scroll(
                    location,
                    deltaX: Double(event.scrollingDeltaX),
                    deltaY: Double(event.scrollingDeltaY)
                ),
                isMouseEvent: true
            )
        default:
            break
        }
    }

    private func handleEventTap(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let keyEventTap {
                CGEvent.tapEnable(tap: keyEventTap, enable: true)
            }
        case .keyDown:
            deliver(
                .keyDown(
                    keyCode: UInt16(
                        truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)
                    ),
                    modifiers: Self.modifiers(from: event.flags)
                ),
                isMouseEvent: false
            )
        case .keyUp:
            deliver(
                .keyUp(
                    keyCode: UInt16(
                        truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)
                    ),
                    modifiers: Self.modifiers(from: event.flags)
                ),
                isMouseEvent: false
            )
        case .flagsChanged:
            deliver(
                .modifiersChanged(Self.modifiers(from: event.flags)),
                isMouseEvent: false
            )
        default:
            break
        }
    }

    private static let keyTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let monitor = Unmanaged<GlobalInputMonitor>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        monitor.handleEventTap(type: type, event: event)
        return Unmanaged.passUnretained(event)
    }

    private func updateObservedButton(_ button: MouseButton, pressed: Bool) {
        stateLock.lock()
        observedButtons[button] = pressed
        stateLock.unlock()
    }

    private func deliver(_ event: GlobalInputEvent, isMouseEvent: Bool) {
        let work = { [weak self] in
            guard let self else {
                return
            }
            self.onEvent?(event)
            if isMouseEvent {
                self.onMouseActivity?()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private static func scanKeyStates() -> [Bool] {
        (0..<128).map { index in
            CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(index))
        }
    }

    private static func scanScreenshotKeyStates() -> [Bool] {
        screenshotKeyCodes.map { keyCode in
            CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode))
        }
    }

    private static func sourceButtonState(_ button: MouseButton) -> Bool {
        let sourceButton: CGMouseButton
        switch button {
        case .left:
            sourceButton = .left
        case .right:
            sourceButton = .right
        case .middle:
            sourceButton = .center
        }
        return CGEventSource.buttonState(.combinedSessionState, button: sourceButton)
    }

    private static func modifiers(from flags: CGEventFlags) -> NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if flags.contains(.maskAlphaShift) {
            result.insert(.capsLock)
        }
        if flags.contains(.maskShift) {
            result.insert(.shift)
        }
        if flags.contains(.maskControl) {
            result.insert(.control)
        }
        if flags.contains(.maskAlternate) {
            result.insert(.option)
        }
        if flags.contains(.maskCommand) {
            result.insert(.command)
        }
        if flags.contains(.maskHelp) {
            result.insert(.help)
        }
        if flags.contains(.maskSecondaryFn) {
            result.insert(.function)
        }
        if flags.contains(.maskNumericPad) {
            result.insert(.numericPad)
        }
        return result
    }
}
