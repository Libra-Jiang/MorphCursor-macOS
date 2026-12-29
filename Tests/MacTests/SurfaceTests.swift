import Foundation
import MorphCursorCore
import Testing
@testable import MorphCursorMac

private let screen = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
private let pointer = CGPoint(x: -900, y: -40)
private let dock = window("Dock", 10, 20)
private let desktop = window("Editor", 20, 0)

private func window(
    _ name: String, _ pid: Int32, _ layer: Int,
    bounds: CGRect = CGRect(x: -1000, y: -80, width: 200, height: 80),
    alpha: Double = 1
) -> CGWindowRecord {
    CGWindowRecord(
        ownerName: name, bundleIdentifier: nil, ownerPID: pid,
        layer: layer, alpha: alpha, bounds: bounds, windowNumber: Int(pid) + layer
    )
}

private func surface(
    _ windows: [CGWindowRecord], owner: Int32? = nil, locked: Bool = false
) -> ProtectedSurfaceKind? {
    ProtectedSurfaceDetector().detect(
        quartzPoint: pointer,
        windows: windows,
        session: SessionSecurityState(
            isOnConsole: true, loginDone: true, isScreenLocked: locked, isSecureInputEnabled: false
        ),
        displayBounds: screen,
        currentProcessID: 42,
        pointerOwnerPID: owner
    )?.kind
}

@Test func topmostInteractiveSurface() {
    let pin = window("Snow Shot", 30, 153)
    let otherScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    #expect(surface([pin, dock]) == .snowShotUI)
    #expect(surface([pin, dock], owner: 10) == .dock)
    #expect(surface([pin, desktop, dock], owner: 20) == nil)
    #expect(surface([desktop, pin, dock]) == nil)
    #expect(surface([window("MorphCursor", 42, 0), dock]) == .dock)
    #expect(surface([window("Snow Shot", 30, 1003, bounds: otherScreen), dock]) == .dock)
    #expect(surface([window("Screenshot", 31, 1000, bounds: otherScreen), dock]) == .dock)
    #expect(surface([window("Snow Shot", 30, 872, alpha: 0), dock]) == .dock)
    #expect(surface([window("loginwindow", 40, 101, bounds: screen), pin], locked: true) == .lockScreen)
}

@Test func distinguishesUnclassifiedSurfacesFromOrdinaryWindows() {
    func ordinaryHit(_ windows: [CGWindowRecord]) -> Bool {
        var hit = false
        _ = ProtectedSurfaceDetector().detect(
            quartzPoint: pointer, windows: windows,
            session: SessionSecurityState(
                isOnConsole: true, loginDone: true, isScreenLocked: false, isSecureInputEnabled: false
            ),
            displayBounds: screen, currentProcessID: 42, ordinaryWindow: { _ in hit = true }
        )
        return hit
    }
    #expect(!ordinaryHit([]))
    #expect(!ordinaryHit([window("Dock", 10, 0, bounds: screen)]))
    #expect(!ordinaryHit([dock, desktop]))
    #expect(ordinaryHit([desktop, dock]))
}

@Test func snowShotWindowFamilies() {
    for layer in [0, 27, 153, 280, 872, 874, 1000, 1003] {
        #expect(surface([window("Snow Shot", 30, layer), desktop], owner: 30) == .snowShotUI)
    }
}

@Test func shellWindowsAndDesktopBackgrounds() {
    #expect(surface([window("Dock", 10, 0, bounds: screen)]) == nil)
    #expect(surface([window("Dock", 10, 101, bounds: screen)]) == .missionControl)
    #expect(surface([window("WindowManager", 11, 30, bounds: screen)]) == .missionControl)
    #expect(surface([window("WindowManager", 11, 0, bounds: screen)]) == nil)
    #expect(surface([window("Screenshot", 31, 1000, bounds: screen)]) == .screenshotUI)
    #expect(surface([window("Screenshot Viewer", 20, 102)]) == nil)
}

@Test func themeAndNativeDecisions() {
    #expect(ProtectedSurfaceKind.dock.sharesThemeDuringNativeFallback)
    #expect(ProtectedSurfaceKind.missionControl.sharesThemeDuringNativeFallback)
    #expect(!ProtectedSurfaceKind.loginWindow.sharesThemeDuringNativeFallback)
    #expect(!ProtectedSurfaceKind.lockScreen.sharesThemeDuringNativeFallback)
    #expect(!ProtectedSurfaceKind.snowShotUI.sharesThemeDuringNativeFallback)
    var settings = CursorSettings()
    func preferred(_ kind: ProtectedSurfaceKind?, state: CursorState = .unknown) -> CursorState? {
        let surface = kind.map {
            ProtectedSurfaceInfo(
                kind: $0, ownerName: "Fixture", bundleIdentifier: nil,
                ownerPID: 20, layer: 153, bounds: screen, windowNumber: 2
            )
        }
        return MacCursorRouting.themeState(
            state: state, fingerprint: nil, surface: surface, settings: settings
        )
    }
    #expect(preferred(.dock) == .arrow)
    #expect(preferred(.missionControl) == .arrow)
    #expect(preferred(.missionControl, state: .link) == .link)
    #expect(preferred(nil) == nil)
    #expect(preferred(.lockScreen, state: .arrow) == nil)
    #expect(preferred(.loginWindow, state: .arrow) == nil)
    settings.shellCursorFallback = false
    #expect(preferred(.dock, state: .arrow) == nil)
    #expect(preferred(.missionControl) == nil)
    #expect(preferred(.snowShotUI) == .move)
    #expect(preferred(.screenshotUI) == .arrow)
    settings.hideNativeCursor = false
    #expect(preferred(.snowShotUI, state: .text) == nil)
    #expect(preferred(nil, state: .arrow) == nil)
}

@Test func overlappingSessionNotifications() {
    var session = CursorSession()
    session.handle(.screenLocked)
    session.handle(.systemWillSleep)
    session.handle(.screensDidSleep)
    session.handle(.screenParametersChanged)
    session.handle(.systemDidWake)
    session.handle(.activeSpaceChanged)
    session.handle(.screenUnlocked)
    #expect(session.isSuspended)
    session.handle(.screensDidWake)
    #expect(!session.isSuspended)
    session.handle(.sessionResignedActive)
    session.handle(.screenUnlocked)
    #expect(session.isSuspended)
    session.handle(.sessionBecameActive)
    #expect(!session.isSuspended)
}
