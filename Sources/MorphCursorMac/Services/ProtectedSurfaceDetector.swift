import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import MorphCursorCore

public enum ProtectedSurfaceKind: String, Equatable, Sendable {
    case dock
    case menuBar
    case controlCenter
    case notificationCenter
    case spotlight
    case taskSwitcher
    case missionControl
    case screenshotUI
    case snowShotUI
    case loginWindow
    case lockScreen
    case systemOverlay

    var usesShellPreference: Bool {
        self != .screenshotUI && self != .snowShotUI
    }

    var sharesThemeDuringNativeFallback: Bool {
        self == .dock || self == .missionControl || self == .taskSwitcher
    }
}

enum MacCursorRouting {
    static func themeState(
        state: CursorState,
        fingerprint: String?,
        surface: ProtectedSurfaceInfo?,
        settings: CursorSettings
    ) -> CursorState? {
        guard settings.hideNativeCursor else { return nil }
        let resolved: CursorState
        switch surface?.kind {
        case .snowShotUI:
            resolved = CursorVisibilityPolicy.resolveSnowShotCursorState(
                systemState: state, fingerprint: fingerprint, layer: surface?.layer ?? 0
            )
        case .screenshotUI:
            resolved = CursorVisibilityPolicy.resolveScreenshotCursorState(
                systemState: state,
                fingerprint: fingerprint,
                bundleIdentifier: surface?.bundleIdentifier,
                ownerName: surface?.ownerName
            )
        case .loginWindow, .lockScreen:
            return nil
        case nil:
            resolved = state
        default:
            resolved = state == .unknown ? .arrow : state
        }
        guard CursorVisibilityPolicy.shouldRenderOverlay(
            state: resolved,
            shellFallbackEnabled: settings.shellCursorFallback,
            pointerOverProtectedShell: surface?.kind.usesShellPreference == true
        ) else { return nil }
        return resolved
    }
}

public struct ProtectedSurfaceInfo: Equatable, Sendable {
    public let kind: ProtectedSurfaceKind
    public let ownerName: String
    public let bundleIdentifier: String?
    public let ownerPID: pid_t
    public let layer: Int
    public let bounds: CGRect
    public let windowNumber: Int

    public init(
        kind: ProtectedSurfaceKind,
        ownerName: String,
        bundleIdentifier: String?,
        ownerPID: pid_t,
        layer: Int,
        bounds: CGRect,
        windowNumber: Int
    ) {
        self.kind = kind
        self.ownerName = ownerName
        self.bundleIdentifier = bundleIdentifier
        self.ownerPID = ownerPID
        self.layer = layer
        self.bounds = bounds
        self.windowNumber = windowNumber
    }
}

public struct SessionSecurityState: Equatable, Sendable {
    public let isOnConsole: Bool
    public let loginDone: Bool
    public let isScreenLocked: Bool
    public let isSecureInputEnabled: Bool

    public init(
        isOnConsole: Bool,
        loginDone: Bool,
        isScreenLocked: Bool,
        isSecureInputEnabled: Bool
    ) {
        self.isOnConsole = isOnConsole
        self.loginDone = loginDone
        self.isScreenLocked = isScreenLocked
        self.isSecureInputEnabled = isSecureInputEnabled
    }

    public var isInteractive: Bool {
        isOnConsole && loginDone && !isScreenLocked
    }
}

public enum SessionStateDetector {
    private struct SessionFlags {
        let isOnConsole: Bool
        let loginDone: Bool
        let isScreenLocked: Bool
    }

    private static let cacheLock = NSLock()
    private static var cachedFlags: SessionFlags?
    private static var cachedAt: TimeInterval = -Double.infinity
    private static let cacheDuration: TimeInterval = 0.25

    public static func current(forceRefresh: Bool = false) -> SessionSecurityState {
        let now = ProcessInfo.processInfo.systemUptime
        cacheLock.lock()
        let flags: SessionFlags
        if !forceRefresh,
           let cachedFlags,
           now - cachedAt < cacheDuration {
            flags = cachedFlags
            cacheLock.unlock()
        } else {
            cacheLock.unlock()
            flags = queryCurrentFlags()
            cacheLock.lock()
            cachedFlags = flags
            cachedAt = now
            cacheLock.unlock()
        }
        return SessionSecurityState(
            isOnConsole: flags.isOnConsole,
            loginDone: flags.loginDone,
            isScreenLocked: flags.isScreenLocked,
            isSecureInputEnabled: IsSecureEventInputEnabled()
        )
    }

    public static func invalidateCache() {
        cacheLock.lock()
        cachedFlags = nil
        cachedAt = -Double.infinity
        cacheLock.unlock()
    }

    private static func queryCurrentFlags() -> SessionFlags {
        let dictionary = CGSessionCopyCurrentDictionary() as? [String: Any]
        let isOnConsole = dictionary?["kCGSSessionOnConsoleKey"] as? Bool ?? true
        let loginDone = dictionary?["kCGSSessionLoginDoneKey"] as? Bool ?? true
        let isLocked = dictionary?["CGSSessionScreenIsLocked"] as? Bool ?? false
        return SessionFlags(
            isOnConsole: isOnConsole,
            loginDone: loginDone,
            isScreenLocked: isLocked
        )
    }
}

public struct ProtectedSurfaceDetector: Sendable {
    public init() {}

    public func detect(at appKitPoint: CGPoint) -> ProtectedSurfaceInfo? {
        detect(quartzPoint: quartzPoint(fromAppKit: appKitPoint))
    }

    public func detectCurrent() -> ProtectedSurfaceInfo? {
        detect(at: NSEvent.mouseLocation)
    }

    public func isProtectedSurface(at appKitPoint: CGPoint) -> Bool {
        detect(at: appKitPoint) != nil
    }

    public func currentSessionState() -> SessionSecurityState {
        SessionStateDetector.current()
    }

    public func quartzPoint(fromAppKit point: CGPoint) -> CGPoint {
        let mainBounds = CGDisplayBounds(CGMainDisplayID())
        return CGPoint(
            x: point.x + mainBounds.minX,
            y: mainBounds.maxY - point.y
        )
    }

    public func detect(quartzPoint: CGPoint) -> ProtectedSurfaceInfo? {
        observe(quartzPoint: quartzPoint).surface
    }

    struct Observation: Sendable {
        let surface: ProtectedSurfaceInfo?
        let ordinary: (number: Int, bounds: CGRect)?
    }

    func observe(quartzPoint: CGPoint) -> Observation {
        let displayBounds = CGWindowSnapshot.activeDisplays().first { display in
            display.bounds.contains(quartzPoint)
        }?.bounds ?? CGWindowSnapshot.mainDisplayBounds
        var ordinary: (number: Int, bounds: CGRect)?
        let surface = detect(
            quartzPoint: quartzPoint,
            windows: CGWindowSnapshot.onScreenWindows(),
            session: SessionStateDetector.current(),
            displayBounds: displayBounds,
            currentProcessID: getpid(),
            ordinaryWindow: { ordinary = ($0.windowNumber, $0.bounds) },
            accessibilityHitTest: { accessibilityOwnerPID(at: quartzPoint) }
        )
        return Observation(surface: surface, ordinary: ordinary)
    }

    func detect(
        quartzPoint: CGPoint,
        windows: [CGWindowRecord],
        session: SessionSecurityState,
        displayBounds: CGRect,
        currentProcessID: pid_t,
        pointerOwnerPID: pid_t? = nil,
        ordinaryWindow: ((CGWindowRecord) -> Void)? = nil,
        accessibilityHitTest: (() -> pid_t?)? = nil
    ) -> ProtectedSurfaceInfo? {
        let displayArea = displayBounds.width * displayBounds.height
        guard quartzPoint.x.isFinite,
              quartzPoint.y.isFinite,
              displayBounds.size.width > 0,
              displayBounds.size.height > 0,
              displayBounds.contains(quartzPoint),
              displayArea.isFinite,
              displayArea > 0 else {
            return nil
        }
        var resolvedPointerOwnerPID = pointerOwnerPID.flatMap { ownerPID in
            ownerPID > 0 ? ownerPID : nil
        }
        var didResolvePointerOwner = pointerOwnerPID != nil

        for window in windows {
            if window.layer >= CGWindowSnapshot.cursorWindowLayer - 1,
               window.bundleIdentifier?.lowercased() == "com.librajiang.morphcursor" {
                continue
            }
            guard window.alpha.isFinite,
                  window.alpha > 0.01,
                  window.ownerPID != currentProcessID,
                  window.layer < CGWindowSnapshot.cursorWindowLayer,
                  window.bounds.size.width > 0,
                  window.bounds.size.height > 0,
                  window.bounds.minX.isFinite,
                  window.bounds.minY.isFinite,
                  window.bounds.maxX.isFinite,
                  window.bounds.maxY.isFinite,
                  window.bounds.contains(quartzPoint) else {
                continue
            }
            guard let kind = classify(
                window,
                session: session,
                displayArea: displayArea
            ) else {
                if window.layer == 0,
                   window.ownerPID > 0,
                   !window.ownerName.isEmpty,
                   resolvedPointerOwnerPID == nil || resolvedPointerOwnerPID == window.ownerPID,
                   !SystemSurfaceClassifier.isSystemApplication(
                       bundleIdentifier: window.bundleIdentifier,
                       ownerName: window.ownerName
                   ) {
                    ordinaryWindow?(window)
                }
                return nil
            }
            if kind == .snowShotUI, !didResolvePointerOwner {
                let hitTestOwnerPID = accessibilityHitTest?()
                resolvedPointerOwnerPID = hitTestOwnerPID.flatMap { ownerPID in
                    ownerPID > 0 ? ownerPID : nil
                }
                didResolvePointerOwner = true
            }
            if kind != .loginWindow,
               kind != .lockScreen,
               let resolvedPointerOwnerPID,
               resolvedPointerOwnerPID != window.ownerPID {
                if kind == .snowShotUI {
                    continue
                }
                return nil
            }
            return ProtectedSurfaceInfo(
                kind: kind,
                ownerName: window.ownerName,
                bundleIdentifier: window.bundleIdentifier,
                ownerPID: window.ownerPID,
                layer: window.layer,
                bounds: window.bounds,
                windowNumber: window.windowNumber
            )
        }
        return nil
    }

    private func accessibilityOwnerPID(at quartzPoint: CGPoint) -> pid_t? {
        guard AXIsProcessTrusted() else {
            return nil
        }
        let horizontalPosition = Float(quartzPoint.x)
        let verticalPosition = Float(quartzPoint.y)
        let systemWideElement = AXUIElementCreateSystemWide()
        guard horizontalPosition.isFinite,
              verticalPosition.isFinite,
              AXUIElementSetMessagingTimeout(systemWideElement, 0.05) == .success else {
            return nil
        }
        var element: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            systemWideElement,
            horizontalPosition,
            verticalPosition,
            &element
        )
        guard status == .success, let element else {
            return nil
        }
        var ownerPID: pid_t = 0
        guard AXUIElementGetPid(element, &ownerPID) == .success, ownerPID > 0 else {
            return nil
        }
        return ownerPID
    }

    private func classify(
        _ window: CGWindowRecord,
        session: SessionSecurityState,
        displayArea: CGFloat
    ) -> ProtectedSurfaceKind? {
        let bundle = window.bundleIdentifier?.lowercased()
        let owner = window.ownerName.lowercased()
        let areaRatio = window.bounds.width * window.bounds.height / displayArea

        if bundle == "com.apple.dock" || owner == "dock" || owner == "程序坞" {
            if areaRatio > 0.7 {
                return window.layer > 20 ? .missionControl : nil
            }
            if window.layer > 20, areaRatio > 0.15 {
                return .taskSwitcher
            }
            return .dock
        }

        if bundle == "com.apple.controlcenter"
            || owner == "control center"
            || owner == "控制中心" {
            return .controlCenter
        }

        if bundle == "com.apple.notificationcenterui"
            || owner == "notification center"
            || owner == "通知中心" {
            return .notificationCenter
        }

        if bundle == "com.apple.spotlight"
            || owner == "spotlight"
            || owner == "聚焦" {
            return .spotlight
        }

        if bundle == "com.apple.loginwindow" || owner == "loginwindow" {
            return session.isScreenLocked ? .lockScreen : .loginWindow
        }

        if CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: window.bundleIdentifier,
            ownerName: window.ownerName
        ) {
            return .snowShotUI
        }

        if isSystemScreenshotUI(window), window.layer >= 100 {
            return .screenshotUI
        }

        if bundle == "com.apple.windowmanager" || owner == "windowmanager" {
            if areaRatio > 0.7 && window.layer <= 0 {
                return nil
            }
            return areaRatio > 0.15 ? .missionControl : .systemOverlay
        }

        if bundle == "com.apple.systemuiserver" || owner == "systemuiserver" {
            return window.layer >= 24 && window.layer <= 25 && window.bounds.height <= 64
                ? .menuBar
                : .controlCenter
        }

        if owner == "window server" || owner == "windowserver" {
            if (window.layer == 24 || window.layer == 25), window.bounds.height <= 64 {
                return .menuBar
            }
            if window.layer >= 100, areaRatio > 0.15, areaRatio <= 0.7 {
                return .taskSwitcher
            }
            return nil
        }

        return nil
    }

    private func isSystemScreenshotUI(_ window: CGWindowRecord) -> Bool {
        let bundle = window.bundleIdentifier?.lowercased() ?? ""
        let owner = window.ownerName.lowercased()
        if !bundle.isEmpty {
            return Self.screenshotBundleIdentifiers.contains(bundle)
        }
        return ["screenshot", "screenshotcontrols", "screencaptureui", "截屏", "截圖"].contains(owner)
    }

    private static let screenshotBundleIdentifiers: Set<String> = [
        "com.apple.screencaptureui",
        "com.apple.controls.screenshot",
        "com.apple.screenshot.launcher"
    ]
}

enum SystemSurfaceClassifier {
    private static let systemBundleIdentifiers: Set<String> = [
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.spotlight",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.screencaptureui",
        "com.apple.controls.screenshot",
        "com.apple.screenshot.launcher",
        "com.apple.windowmanager"
    ]

    private static let systemOwnerNames: Set<String> = [
        "dock",
        "control center",
        "notification center",
        "spotlight",
        "loginwindow",
        "systemuiserver",
        "screenshot",
        "screenshotcontrols",
        "screencaptureui",
        "window server",
        "windowserver",
        "windowmanager"
    ]

    static func isSystemApplication(bundleIdentifier: String?, ownerName: String?) -> Bool {
        if let bundleIdentifier,
           systemBundleIdentifiers.contains(bundleIdentifier.lowercased()) {
            return true
        }
        guard let ownerName else {
            return false
        }
        return systemOwnerNames.contains(ownerName.lowercased())
    }
}

struct CGWindowRecord {
    let ownerName: String
    let bundleIdentifier: String?
    let ownerPID: pid_t
    let layer: Int
    let alpha: Double
    let bounds: CGRect
    let windowNumber: Int
}

enum CGWindowSnapshot {
    static let cursorWindowLayer = Int(Int32.max) - 17

    static var mainDisplayBounds: CGRect {
        CGDisplayBounds(CGMainDisplayID())
    }

    static func onScreenWindows() -> [CGWindowRecord] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let rawWindows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        var bundleCache: [pid_t: String] = [:]

        return rawWindows.compactMap { raw in
            guard let ownerPIDNumber = raw[kCGWindowOwnerPID as String] as? NSNumber,
                  let layerNumber = raw[kCGWindowLayer as String] as? NSNumber,
                  let boundsDictionary = raw[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                  let windowNumber = raw[kCGWindowNumber as String] as? NSNumber else {
                return nil
            }

            let pid = pid_t(ownerPIDNumber.int32Value)
            let bundleIdentifier: String?
            if let cached = bundleCache[pid] {
                bundleIdentifier = cached
            } else {
                bundleIdentifier = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
                if let bundleIdentifier {
                    bundleCache[pid] = bundleIdentifier
                }
            }

            return CGWindowRecord(
                ownerName: raw[kCGWindowOwnerName as String] as? String ?? "",
                bundleIdentifier: bundleIdentifier,
                ownerPID: pid,
                layer: layerNumber.intValue,
                alpha: (raw[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1,
                bounds: bounds,
                windowNumber: windowNumber.intValue
            )
        }
    }

    static func activeDisplays() -> [(id: CGDirectDisplayID, bounds: CGRect)] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            let id = CGMainDisplayID()
            return [(id, CGDisplayBounds(id))]
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let status = displays.withUnsafeMutableBufferPointer { buffer in
            CGGetActiveDisplayList(count, buffer.baseAddress, &count)
        }
        guard status == .success else {
            let id = CGMainDisplayID()
            return [(id, CGDisplayBounds(id))]
        }
        return displays.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) }
    }
}
