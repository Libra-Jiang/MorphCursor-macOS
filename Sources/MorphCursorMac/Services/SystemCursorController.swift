import AppKit
import CoreGraphics
import Foundation

public final class SystemCursorController {
    private struct DisplayState: Equatable {
        let id: CGDirectDisplayID
        let bounds: CGRect
    }

    private let lock = NSRecursiveLock()
    private var hideCount = 0
    private var displayHideCounts: [CGDirectDisplayID: Int] = [:]
    private var wantsHidden = false
    private var backgroundPropertyEnabled = false
    private var hiddenDisplayState: [DisplayState]?
    private var terminationObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?

    public init(observesSystemNotifications: Bool = true) {
        if observesSystemNotifications {
            installObservers()
        }
    }

    deinit {
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        restore()
    }

    public static var isBackgroundCursorControlAvailable: Bool {
        CursorVisibilitySPI.isBackgroundCursorControlAvailable
    }

    public var wantsToHideCursor: Bool {
        lock.lock()
        defer { lock.unlock() }
        return wantsHidden
    }

    public var isCursorHidden: Bool {
        lock.lock()
        defer { lock.unlock() }
        guard hideCount > 0 else {
            return false
        }
        return CursorVisibilitySPI.isVisible() != true
    }

    public var isHidingCursor: Bool {
        isCursorHidden
    }

    @discardableResult
    public func setHidden(_ hidden: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if hidden {
            wantsHidden = true
            if hideCount == 0 {
                hideOnActiveDisplaysLocked()
            } else {
                reassertHiddenLocked(force: false)
            }
            return isCursorHiddenLocked
        }
        wantsHidden = false
        drainHidesLocked()
        return true
    }

    @discardableResult
    public func reassertHidden(force: Bool = false) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        wantsHidden = true
        reassertHiddenLocked(force: force)
        return isCursorHiddenLocked
    }

    public func restore() {
        lock.lock()
        wantsHidden = false
        drainHidesLocked()
        lock.unlock()
    }

    public func handlePauseOrUnknownCursor() {
        restore()
    }

    public func handleScreenConfigurationChange() {
        lock.lock()
        defer { lock.unlock() }
        guard wantsHidden else {
            return
        }
        let current = displayState()
        if hideCount == 0 || current != hiddenDisplayState {
            drainHidesLocked()
            hideOnActiveDisplaysLocked()
        }
    }

    public func handleApplicationWillTerminate() {
        restore()
    }

    public func handleSystemWillSleep() {
        lock.lock()
        defer { lock.unlock() }
        guard wantsHidden else {
            return
        }
        drainHidesLocked()
    }

    public func handleSystemDidWake() {
        lock.lock()
        defer { lock.unlock() }
        guard wantsHidden else {
            return
        }
        let current = displayState()
        if hideCount == 0 || current != hiddenDisplayState {
            drainHidesLocked()
            hideOnActiveDisplaysLocked()
        }
    }

    private var isCursorHiddenLocked: Bool {
        guard hideCount > 0 else {
            return false
        }
        return CursorVisibilitySPI.isVisible() != true
    }

    private func installObservers() {
        let center = NotificationCenter.default
        terminationObserver = center.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleApplicationWillTerminate()
        }
        screenObserver = center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenConfigurationChange()
        }
    }

    private func hideOnActiveDisplaysLocked() {
        guard hideCount == 0 else {
            return
        }
        enableBackgroundCursorChangesLocked()
        let displays = activeDisplayIDs()
        for display in displays {
            if CGDisplayHideCursor(display) == .success {
                displayHideCounts[display, default: 0] += 1
                hideCount += 1
            }
        }
        if hideCount == 0, CGDisplayHideCursor(CGMainDisplayID()) == .success {
            displayHideCounts[CGMainDisplayID(), default: 0] += 1
            hideCount = 1
        }
        hiddenDisplayState = displayState()
    }

    private func reassertHiddenLocked(force: Bool) {
        if hideCount == 0 {
            hideOnActiveDisplaysLocked()
            return
        }
        if let visible = CursorVisibilitySPI.isVisible() {
            if !visible {
                return
            }
        } else if !force {
            return
        }

        enableBackgroundCursorChangesLocked()
        for display in activeDisplayIDs() {
            if CGDisplayHideCursor(display) == .success {
                displayHideCounts[display, default: 0] += 1
                hideCount += 1
            }
        }
    }

    private func drainHidesLocked() {
        if hideCount > 0 {
            enableBackgroundCursorChangesLocked()
            for (display, count) in displayHideCounts {
                for _ in 0..<count {
                    _ = CGDisplayShowCursor(display)
                }
            }
        }
        hideCount = 0
        displayHideCounts.removeAll(keepingCapacity: true)
        hiddenDisplayState = nil
        disableBackgroundCursorChangesLocked()
    }

    private func enableBackgroundCursorChangesLocked() {
        if CursorVisibilitySPI.isBackgroundCursorControlAvailable {
            if CursorVisibilitySPI.setBackgroundCursorChangesEnabled(true) {
                backgroundPropertyEnabled = true
            }
        }
    }

    private func disableBackgroundCursorChangesLocked() {
        guard backgroundPropertyEnabled else {
            return
        }
        _ = CursorVisibilitySPI.setBackgroundCursorChangesEnabled(false)
        backgroundPropertyEnabled = false
    }

    private func activeDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return [CGMainDisplayID()]
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let status = displays.withUnsafeMutableBufferPointer { buffer in
            CGGetActiveDisplayList(count, buffer.baseAddress, &count)
        }
        guard status == .success else {
            return [CGMainDisplayID()]
        }
        var seen = Set<CGDirectDisplayID>()
        return displays.prefix(Int(count)).filter { seen.insert($0).inserted }
    }

    private func displayState() -> [DisplayState] {
        activeDisplayIDs()
            .map { DisplayState(id: $0, bounds: CGDisplayBounds($0)) }
            .sorted { $0.id < $1.id }
    }
}
