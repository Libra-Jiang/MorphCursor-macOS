import AppKit
import ApplicationServices
import CoreGraphics
import MorphCursorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var singleInstanceGuard: SingleInstanceGuard?

    private let arguments: [String]
    private var model: AppModel!
    private var overlay: OverlayController!
    private var tray: TrayController!
    private var settingsWindow: SettingsWindowController!
    private var releaseNotesWindow: ReleaseNotesWindowController!
    private var sessionMonitor: SessionMonitor!
    private var hotKeyManager: HotKeyManager!
    private let startupRegistration = StartupRegistration()
    private var activationObserver: NSObjectProtocol?
    private var autoUpdateTask: Task<Void, Never>?
    private var smokeTestTask: Task<Void, Never>?
    private var permissionTimer: Timer?
    private var permissionProbeInFlight = false
    private var permissionRefreshPending = false

    init(arguments: [String]) {
        self.arguments = arguments
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppModel()
        releaseNotesWindow = ReleaseNotesWindowController()
        overlay = OverlayController(settings: model.settings, hybrid: arguments.contains("--hybrid"))
        settingsWindow = SettingsWindowController(model: model)
        bindModel()

        tray = TrayController(
            model: model,
            onOpenSettings: { [weak self] page in self?.openSettings(page: page) },
            onCheckUpdates: { [weak self] in self?.checkUpdatesFromTray() },
            onShowReleaseNotes: { [weak self] in self?.showReleaseNotes() },
            onOpenPermissions: { [weak self] in self?.openPermissions() },
            onQuit: { NSApp.terminate(nil) }
        )

        synchronizeStartupRegistration()
        overlay.start()
        if !model.isCursorEnabled {
            overlay.setPaused(true)
        }

        sessionMonitor = SessionMonitor(autoStart: true)
        sessionMonitor.onEvent = { [weak self] event in
            self?.overlay.handleSessionEvent(event)
            if case .applicationActivated = event {
                self?.refreshPermissions()
            }
        }

        hotKeyManager = HotKeyManager()
        hotKeyManager.onPressed = { [weak self] in
            self?.model.toggleCursorMode()
        }
        let registered = hotKeyManager.registerDefaultPauseHotKey()
        model.setHotKeyAvailable(registered)
        if !registered {
            Diagnostics.log("Unable to register ⌃⌥M global hotkey")
        }

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPermissions()
            }
        }

        refreshPermissions()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self,
                      self.settingsWindow.isWindowVisible,
                      self.model.selectedPage == .system else {
                    return
                }
                self.refreshPermissions()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
        model.scheduleInitialSave()
        model.scheduleAutoUpdateTimer()
        if model.autoUpdateEnabled {
            scheduleStartupUpdateCheck()
        }

        configureLaunchBehavior()
        configureSmokeTest()
    }

    func applicationWillTerminate(_ notification: Notification) {
        autoUpdateTask?.cancel()
        smokeTestTask?.cancel()
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        model?.flushPendingSave()
        overlay?.stop()
        sessionMonitor?.stop()
        hotKeyManager?.unregister()
        singleInstanceGuard?.release()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        openSettings()
        return true
    }

    func openSettings(page: SettingsPage? = nil) {
        refreshPermissions()
        settingsWindow.show(page: page)
        overlay.wake()
    }

    private func bindModel() {
        model.onSettingsApplied = { [weak self] settings in
            self?.overlay.applySettings(settings)
            self?.tray?.syncState()
        }
        model.onCursorEnabledChanged = { [weak self] enabled in
            self?.overlay.setPaused(!enabled)
            self?.tray?.syncState()
        }
        model.onInstallReady = {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                NSApp.terminate(nil)
            }
        }
        model.startupSetter = { [weak self] enabled in
            guard let self else {
                return
            }
            let status = try self.startupRegistration.setEnabled(enabled)
            if enabled && status == .requiresApproval {
                self.startupRegistration.openLoginItemsSettings()
                throw StartupRegistrationError.failed(
                    "macOS 需要你在“系统设置 → 通用 → 登录项”中批准 MorphCursor。"
                )
            }
        }
        model.onOpenPermissions = { [weak self] kind in
            self?.openPermissions(kind)
        }
        model.onRefreshPermissions = { [weak self] in
            self?.refreshPermissions()
        }
        model.onShowReleaseNotes = { [weak self] markdown in
            self?.releaseNotesWindow.show(
                markdown: markdown,
                releaseURL: self?.model.availableUpdate?.releaseURL
                    ?? URL(string: "https://github.com/Libra-Jiang/MorphCursor-macOS/releases/latest")!
            )
        }
    }

    private func synchronizeStartupRegistration() {
        if model.settings.autoStart {
            do {
                _ = try startupRegistration.setEnabled(true)
            } catch {
                Diagnostics.log("Startup registration synchronization failed: \(error.localizedDescription)")
                model.update { $0.autoStart = false }
            }
        } else if startupRegistration.status == .enabled
                    || startupRegistration.status == .requiresApproval {
            do {
                _ = try startupRegistration.setEnabled(false)
            } catch {
                Diagnostics.log("Unable to clear startup registration: \(error.localizedDescription)")
            }
        }
    }

    private func refreshPermissions() {
        guard !permissionProbeInFlight else {
            permissionRefreshPending = true
            return
        }
        permissionProbeInFlight = true
        Task.detached(priority: .utility) {
            let probe = PermissionProbe.probe()
            await MainActor.run { [weak self] in
                guard let self else {
                    return
                }
                self.permissionProbeInFlight = false
                self.model.updatePermissionState(
                    accessibility: probe.accessibilityRuntime,
                    inputMonitoring: probe.inputMonitoringRuntime,
                    accessibilityTCC: probe.accessibilityTCC,
                    inputMonitoringTCC: probe.inputMonitoringTCC
                )
                self.overlay.refreshKeyboardMonitoring()
                if self.permissionRefreshPending {
                    self.permissionRefreshPending = false
                    self.refreshPermissions()
                }
            }
        }
    }

    private func openPermissions(_ kind: PermissionKind = .accessibility) {
        switch kind {
        case .accessibility:
            if !AXIsProcessTrusted() {
                let options = [
                    kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
                ] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
            }
        case .inputMonitoring:
            if !CGPreflightListenEventAccess() {
                _ = CGRequestListenEventAccess()
            }
        }
        NSWorkspace.shared.open(kind.settingsURL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refreshPermissions()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.refreshPermissions()
        }
    }

    private func checkUpdatesFromTray() {
        openSettings(page: .system)
        Task {
            await model.checkForUpdates(userInitiated: true)
        }
    }

    private func showReleaseNotes() {
        releaseNotesWindow.show(
            markdown: model.releaseNotes(),
            releaseURL: model.availableUpdate?.releaseURL
                ?? URL(string: "https://github.com/Libra-Jiang/MorphCursor-macOS/releases/latest")!
        )
    }

    private func configureLaunchBehavior() {
        if let index = arguments.firstIndex(of: "--updated-from"),
           arguments.indices.contains(index + 1) {
            let previous = arguments[index + 1]
            model.statusMessage = "已从 v\(previous) 更新至 v\(model.currentVersion)。"
            openSettings(page: .system)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.showReleaseNotes()
            }
            return
        }
        if arguments.contains("--update-failed") {
            openSettings(page: .system)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.model.errorMessage = "自动更新未能完成，已回滚并保留原版本。请查看 ~/Library/Logs/MorphCursor/updater.log。"
            }
            return
        }
        if let argument = arguments.first(where: { $0.hasPrefix("--page=") }),
           let raw = argument.split(separator: "=", maxSplits: 1).last.map(String.init),
           let page = SettingsPage(rawValue: raw) {
            openSettings(page: page)
            return
        }
        if !arguments.contains("--start-minimized") {
            openSettings()
        }
    }

    private func scheduleStartupUpdateCheck() {
        autoUpdateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15 * 1_000_000_000)
            guard !Task.isCancelled else {
                return
            }
            await self?.model.checkForUpdates(userInitiated: false)
        }
    }

    private func configureSmokeTest() {
        let duration: Double?
        if let argument = arguments.first(where: { $0.hasPrefix("--smoke-test-ms=") }) {
            let value = argument.split(separator: "=", maxSplits: 1).last.map(String.init) ?? ""
            duration = Double(value).map { $0 / 1000 }
        } else if let index = arguments.firstIndex(of: "--test-duration-ms"),
                  arguments.indices.contains(index + 1),
                  let milliseconds = Double(arguments[index + 1]) {
            duration = milliseconds / 1000
        } else {
            duration = nil
        }
        guard let duration, duration > 0 else {
            return
        }
        smokeTestTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(min(duration, 120) * 1_000_000_000)
            )
            guard !Task.isCancelled else {
                return
            }
            Diagnostics.log("Smoke test timer elapsed; terminating")
            _ = self
            NSApp.terminate(nil)
        }
    }
}
