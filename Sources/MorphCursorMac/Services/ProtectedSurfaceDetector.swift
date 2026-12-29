import AppKit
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
    case loginWindow
    case lockScreen
    case systemOverlay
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
        let session = SessionStateDetector.current()
        let windows = CGWindowSnapshot.onScreenWindows()
        let mainArea = max(CGWindowSnapshot.mainDisplayBounds.width * CGWindowSnapshot.mainDisplayBounds.height, 1)

        if let screenshot = windows.first(where: {
            isScreenshotUI($0)
                && $0.alpha > 0.01
                && $0.layer >= 100
        }) {
            return ProtectedSurfaceInfo(
                kind: .screenshotUI,
                ownerName: screenshot.ownerName,
                bundleIdentifier: screenshot.bundleIdentifier,
                ownerPID: screenshot.ownerPID,
                layer: screenshot.layer,
                bounds: screenshot.bounds,
                windowNumber: screenshot.windowNumber
            )
        }

        for window in windows {
            guard window.alpha > 0.01,
                  window.ownerPID != getpid(),
                  window.layer < CGWindowSnapshot.cursorWindowLayer,
                  window.bounds.width > 0,
                  window.bounds.height > 0,
                  window.bounds.contains(quartzPoint),
                  let kind = classify(
                      window,
                      session: session,
                      mainDisplayArea: mainArea
                  ) else {
                continue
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

    private func classify(
        _ window: CGWindowRecord,
        session: SessionSecurityState,
        mainDisplayArea: CGFloat
    ) -> ProtectedSurfaceKind? {
        let bundle = window.bundleIdentifier?.lowercased()
        let owner = window.ownerName.lowercased()
        let areaRatio = window.bounds.width * window.bounds.height / mainDisplayArea

        if bundle == "com.apple.dock" || owner == "dock" || owner == "程序坞" {
            if window.layer <= 20, areaRatio > 0.7 {
                return nil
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

        if isScreenshotUI(window), window.layer >= 100 {
            return .screenshotUI
        }

        if bundle == "com.apple.windowmanager" || owner == "windowmanager" {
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
            if window.layer >= 100, areaRatio > 0.15 {
                return .taskSwitcher
            }
            return nil
        }

        return nil
    }

    private func isScreenshotUI(_ window: CGWindowRecord) -> Bool {
        if CursorVisibilityPolicy.isSnowShotApplication(
            bundleIdentifier: window.bundleIdentifier,
            ownerName: window.ownerName
        ) {
            return window.layer >= 1_000
        }
        let bundle = window.bundleIdentifier?.lowercased() ?? ""
        let owner = window.ownerName.lowercased()
        return Self.screenshotBundleIdentifiers.contains(bundle)
            || owner.contains("screenshot")
            || owner.contains("screencapture")
            || owner.contains("截屏")
            || owner.contains("截圖")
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
