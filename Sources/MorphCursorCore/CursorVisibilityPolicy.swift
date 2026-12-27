import Foundation

public enum CursorVisibilityPolicy {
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
            && !(shellFallbackEnabled && pointerOverProtectedShell)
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
