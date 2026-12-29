import AppKit
import CoreGraphics
import Foundation
import MorphCursorCore

public struct FullscreenDetection: Equatable, Sendable {
    public let isFullscreen: Bool
    public let ownerPID: pid_t?
    public let ownerName: String?
    public let bundleIdentifier: String?
    public let windowBounds: CGRect?
    public let displayID: CGDirectDisplayID?
    public let displayBounds: CGRect?
    public let isSessionLocked: Bool
    public let isProtectedSurfaceActive: Bool

    public init(
        isFullscreen: Bool,
        ownerPID: pid_t?,
        ownerName: String?,
        bundleIdentifier: String?,
        windowBounds: CGRect?,
        displayID: CGDirectDisplayID?,
        displayBounds: CGRect?,
        isSessionLocked: Bool,
        isProtectedSurfaceActive: Bool
    ) {
        self.isFullscreen = isFullscreen
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.bundleIdentifier = bundleIdentifier
        self.windowBounds = windowBounds
        self.displayID = displayID
        self.displayBounds = displayBounds
        self.isSessionLocked = isSessionLocked
        self.isProtectedSurfaceActive = isProtectedSurfaceActive
    }
}

public struct FullscreenDetector {
    private let protectedSurfaceDetector: ProtectedSurfaceDetector

    public init(protectedSurfaceDetector: ProtectedSurfaceDetector = ProtectedSurfaceDetector()) {
        self.protectedSurfaceDetector = protectedSurfaceDetector
    }

    public func detect(protectedSurfaceActive: Bool? = nil) -> FullscreenDetection {
        let session = SessionStateDetector.current()
        let protectedSurfaceActive = protectedSurfaceActive
            ?? (protectedSurfaceDetector.detectCurrent() != nil)
        guard session.isInteractive,
              let frontmost = NSWorkspace.shared.frontmostApplication else {
            return inactive(
                isSessionLocked: session.isScreenLocked,
                isProtectedSurfaceActive: protectedSurfaceActive
            )
        }

        let pid = frontmost.processIdentifier
        let bundleIdentifier = frontmost.bundleIdentifier
        let ownerName = frontmost.localizedName
        guard pid > 0, pid != getpid(),
              !CursorVisibilityPolicy.isSnowShotApplication(
                  bundleIdentifier: bundleIdentifier,
                  ownerName: ownerName
              ),
              !SystemSurfaceClassifier.isSystemApplication(
                  bundleIdentifier: bundleIdentifier,
                  ownerName: ownerName
              ) else {
            return FullscreenDetection(
                isFullscreen: false,
                ownerPID: pid > 0 ? pid : nil,
                ownerName: ownerName,
                bundleIdentifier: bundleIdentifier,
                windowBounds: nil,
                displayID: nil,
                displayBounds: nil,
                isSessionLocked: session.isScreenLocked,
                isProtectedSurfaceActive: protectedSurfaceActive
            )
        }

        let windows = CGWindowSnapshot.onScreenWindows().filter {
            $0.ownerPID == pid
                && $0.alpha > 0.01
                && $0.layer >= 0
                && $0.layer < 1_000_000
                && $0.bounds.width > 0
                && $0.bounds.height > 0
        }
        let displays = CGWindowSnapshot.activeDisplays()

        for window in windows {
            for display in displays {
                guard coversDisplay(window.bounds, display.bounds) else {
                    continue
                }
                return FullscreenDetection(
                    isFullscreen: true,
                    ownerPID: pid,
                    ownerName: ownerName,
                    bundleIdentifier: bundleIdentifier,
                    windowBounds: window.bounds,
                    displayID: display.id,
                    displayBounds: display.bounds,
                    isSessionLocked: session.isScreenLocked,
                    isProtectedSurfaceActive: protectedSurfaceActive
                )
            }
        }

        return FullscreenDetection(
            isFullscreen: false,
            ownerPID: pid,
            ownerName: ownerName,
            bundleIdentifier: bundleIdentifier,
            windowBounds: nil,
            displayID: nil,
            displayBounds: nil,
            isSessionLocked: session.isScreenLocked,
            isProtectedSurfaceActive: protectedSurfaceActive
        )
    }

    public func isFullscreenActive() -> Bool {
        detect().isFullscreen
    }

    private func inactive(
        isSessionLocked: Bool,
        isProtectedSurfaceActive: Bool
    ) -> FullscreenDetection {
        FullscreenDetection(
            isFullscreen: false,
            ownerPID: nil,
            ownerName: nil,
            bundleIdentifier: nil,
            windowBounds: nil,
            displayID: nil,
            displayBounds: nil,
            isSessionLocked: isSessionLocked,
            isProtectedSurfaceActive: isProtectedSurfaceActive
        )
    }

    private func coversDisplay(_ window: CGRect, _ display: CGRect) -> Bool {
        let displayArea = display.width * display.height
        guard displayArea > 0 else {
            return false
        }
        let intersection = window.intersection(display)
        guard !intersection.isNull, !intersection.isEmpty else {
            return false
        }
        let coverage = intersection.width * intersection.height / displayArea
        return coverage >= 0.995
            && window.width >= display.width - 4
            && window.height >= display.height - 4
    }
}
