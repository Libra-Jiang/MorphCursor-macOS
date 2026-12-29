import CoreGraphics
import MorphCursorCore

final class SystemCursorController {
    private var handoff = CursorHandoff()
    private var backgroundPropertyEnabled = false
    private let recoveryGuard: CursorRecoveryGuard

    init(recoveryGuard: CursorRecoveryGuard) {
        self.recoveryGuard = recoveryGuard
    }

    deinit {
        restore()
    }

    static var isBackgroundCursorControlAvailable: Bool {
        CursorVisibilitySPI.isBackgroundCursorControlAvailable
    }

    var ownsHide: Bool { handoff.ownsHide }

    func surfaceChanged() {
        handoff.surfaceChanged()
    }

    func isWaiting(at now: Double) -> Bool {
        !handoff.ownsHide && now < handoff.retryAfter
    }

    func present(now: Double, frameReady: Bool) -> Bool {
        if frameReady && !handoff.ownsHide && !backgroundPropertyEnabled && !isWaiting(at: now) {
            backgroundPropertyEnabled = CursorVisibilitySPI.setBackgroundCursorChangesEnabled(true)
        }
        let presented = handoff.present(
            now: now,
            frameReady: frameReady,
            visible: CursorVisibilitySPI.isVisible,
            hide: { [recoveryGuard] in
                recoveryGuard.prepareToHide() && CGDisplayHideCursor(CGMainDisplayID()) == .success
            },
            show: Self.show
        )
        endBackgroundControlIfNeeded()
        return presented
    }

    func restore() {
        handoff.restore(show: Self.show)
        endBackgroundControlIfNeeded()
    }

    private static func show() -> Bool {
        CGDisplayShowCursor(CGMainDisplayID()) == .success
    }

    private func endBackgroundControlIfNeeded() {
        guard !handoff.ownsHide else { return }
        recoveryGuard.didRestore()
        if backgroundPropertyEnabled {
            _ = CursorVisibilitySPI.setBackgroundCursorChangesEnabled(false)
            backgroundPropertyEnabled = false
        }
    }
}
