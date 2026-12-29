import Foundation

public enum CursorVisibilityPolicy {
    public enum SnowShotWindowFamily: String, Equatable, Sendable {
        case normal
        case desktopToolbar
        case pinned
        case captureOverlay
        case screenshot
    }

    private static let snowShotBundleIdentifiers: Set<String> = [
        "com.snowshot.snow_shot",
        "com.snowshot.snow_shot_mini"
    ]

    private static let snowShotMoveFingerprints: Set<String> = [
        "16x16:4dd827193a9a20ff827ce2414d841524d19a8c7217179ff0c9e6417516a84fde"
    ]

    public static func isKnownMoveCursor(_ fingerprint: String) -> Bool {
        snowShotMoveFingerprints.contains(fingerprint)
    }

    public static func isSnowShotApplication(
        bundleIdentifier: String?,
        ownerName: String?
    ) -> Bool {
        let bundle = bundleIdentifier?.lowercased() ?? ""
        if !bundle.isEmpty {
            return snowShotBundleIdentifiers.contains(bundle)
        }
        switch ownerName?.lowercased() {
        case "snow shot", "snow shot mini", "snowshot", "snowshot mini", "snow_shot", "snow_shot_mini":
            return true
        default:
            return false
        }
    }

    public static func snowShotWindowFamily(layer: Int) -> SnowShotWindowFamily {
        switch layer {
        case 1_000...:
            return .screenshot
        case 872...999:
            return .captureOverlay
        case 153...280:
            return .pinned
        case 25...152:
            return .desktopToolbar
        default:
            return .normal
        }
    }

    public static func resolveSnowShotCursorState(
        systemState: CursorState,
        fingerprint: String?,
        layer: Int
    ) -> CursorState {
        guard systemState == .unknown else {
            return systemState
        }
        if let fingerprint, isKnownMoveCursor(fingerprint) {
            return .move
        }
        switch snowShotWindowFamily(layer: layer) {
        case .pinned:
            return .move
        case .captureOverlay:
            return .crosshair
        case .normal, .desktopToolbar, .screenshot:
            return .arrow
        }
    }

    public static func resolveScreenshotCursorState(
        systemState: CursorState,
        fingerprint: String?,
        bundleIdentifier: String?,
        ownerName: String?
    ) -> CursorState {
        guard systemState == .unknown else {
            return systemState
        }
        if isSnowShotApplication(
            bundleIdentifier: bundleIdentifier,
            ownerName: ownerName
        ), let fingerprint, isKnownMoveCursor(fingerprint) {
            return .move
        }
        return .arrow
    }

    public static func shouldUseStaticTheme(
        settings: CursorSettings,
        animationEnabled: Bool,
        secureDesktop: Bool,
        protectedShell: Bool,
        elevatedWindow: Bool,
        fullscreen: Bool
    ) -> Bool {
        settings.hideNativeCursor
            && (!animationEnabled || secureDesktop || elevatedWindow
                || (settings.shellCursorFallback && protectedShell)
                || (settings.pauseInFullscreen && fullscreen))
    }

    public static func shouldAnimateShell(
        settings: CursorSettings,
        animationEnabled: Bool,
        secureDesktop: Bool,
        protectedShell: Bool,
        elevatedWindow: Bool,
        fullscreen: Bool
    ) -> Bool {
        settings.hideNativeCursor
            && settings.shellCursorFallback
            && settings.shellCursorAnimation
            && protectedShell
            && animationEnabled
            && !secureDesktop
            && !elevatedWindow
            && !(settings.pauseInFullscreen && fullscreen)
    }

    public static func shouldRenderOverlay(
        state: CursorState,
        shellFallbackEnabled: Bool,
        pointerOverProtectedShell: Bool,
        pointerOverElevatedWindow: Bool = false,
        fullscreenYieldActive: Bool = false
    ) -> Bool {
        state != .unknown
            && !fullscreenYieldActive
            && !pointerOverElevatedWindow
            && (!pointerOverProtectedShell || shellFallbackEnabled)
    }

    public static func shouldAllowFinderInFullscreen(
        settings: CursorSettings,
        fullscreenDetected: Bool,
        protectedSurface: Bool
    ) -> Bool {
        fullscreenDetected
            && settings.finderEnabled
            && settings.finderInFullscreen
            && !protectedSurface
    }

    public static func shouldBlockFinder(
        settings: CursorSettings,
        fullscreenDetected: Bool,
        staticMode: Bool,
        protectedSurface: Bool
    ) -> Bool {
        let fullscreenAllowed = shouldAllowFinderInFullscreen(
            settings: settings,
            fullscreenDetected: fullscreenDetected,
            protectedSurface: protectedSurface
        )
        return (fullscreenDetected && !settings.finderInFullscreen)
            || (staticMode && !fullscreenAllowed)
    }
}
