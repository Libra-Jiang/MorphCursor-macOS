import Combine
import Foundation
import MorphCursorCore

enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance
    case buttons
    case motion
    case finder
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "指针外观"
        case .buttons: return "按键动效"
        case .motion: return "运动手感"
        case .finder: return "寻找指针"
        case .system: return "系统设置"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var settings: CursorSettings
    @Published private(set) var autoUpdateEnabled: Bool
    @Published private(set) var updateStatusText: String
    @Published private(set) var availableUpdate: UpdateRelease?
    @Published private(set) var isCheckingUpdate = false
    @Published private(set) var isInstallingUpdate = false
    @Published private(set) var isCursorEnabled = true
    @Published var selectedPage: SettingsPage = .appearance
    @Published var statusMessage: String
    @Published var errorMessage: String?
    @Published private(set) var hotKeyAvailable = true
    @Published private(set) var accessibilityTrusted = false
    @Published private(set) var inputMonitoringTrusted = false
    @Published private(set) var accessibilityTCCGranted = false
    @Published private(set) var inputMonitoringTCCGranted = false
    @Published private(set) var permissionsChecking = true

    let store: SettingsStore
    let updateService: UpdateService
    private let presetProfiles: PresetProfiles
    private var pendingSave: DispatchWorkItem?
    private var autoUpdateTask: Task<Void, Never>?

    var onSettingsApplied: ((CursorSettings) -> Void)?
    var onCursorEnabledChanged: ((Bool) -> Void)?
    var onInstallReady: (() -> Void)?
    var startupSetter: ((Bool) throws -> Void)?
    var onOpenPermissions: ((PermissionKind) -> Void)?
    var onRefreshPermissions: (() -> Void)?
    var onShowReleaseNotes: ((String) -> Void)?

    init(store: SettingsStore = SettingsStore()) {
        self.store = store
        let loaded = store.load().normalize()
        settings = loaded
        autoUpdateEnabled = store.autoUpdateEnabled
        presetProfiles = PresetProfiles(
            activeSettings: loaded,
            savedProfiles: store.loadProfiles()
        )
        updateStatusText = "检查 GitHub 上的最新正式版"
        statusMessage = "自动保存已开启"
        updateService = UpdateService()
        let runtime = PermissionProbe.runtimeTrust()
        accessibilityTrusted = runtime.accessibility
        inputMonitoringTrusted = runtime.inputMonitoring
        accessibilityTCCGranted = runtime.accessibility
        inputMonitoringTCCGranted = runtime.inputMonitoring
        permissionsChecking = !(runtime.accessibility && runtime.inputMonitoring)
    }

    var currentVersion: String {
        Diagnostics.currentVersion
    }

    var displayedColors: CursorColors {
        CursorColors.resolve(settings)
    }

    var canEditDisplayedColors: Bool {
        !CursorColors.isMonochrome(settings.colorMode)
    }

    func settings(for preset: CursorPreset) -> CursorSettings {
        presetProfiles.get(preset, globalSource: settings)
    }

    func apply(_ newSettings: CursorSettings, remember: Bool = true) {
        let normalized = newSettings.normalize()
        if remember {
            presetProfiles.remember(normalized)
        }
        settings = normalized
        onSettingsApplied?(normalized)
        scheduleSave()
    }

    func update(_ transform: (inout CursorSettings) -> Void) {
        var copy = settings
        transform(&copy)
        apply(copy)
    }

    func selectPreset(_ preset: CursorPreset) {
        guard preset != settings.preset else {
            return
        }
        presetProfiles.remember(settings)
        let next = presetProfiles.get(preset, globalSource: settings)
        apply(next)
        statusMessage = "已切换到“\(Self.displayName(for: preset))”，设置自动保存。"
    }

    func resetCurrentPreset() {
        let next = presetProfiles.reset(settings.preset, globalSource: settings)
        apply(next)
        statusMessage = "当前预设已恢复出厂参数并自动保存。"
    }

    func resetCurrentAnimations() {
        let defaults = PresetCatalog.create(settings.preset)
        update {
            $0.leftButtonAnimation = defaults.leftButtonAnimation
            $0.middleButtonAnimation = defaults.middleButtonAnimation
            $0.rightButtonAnimation = defaults.rightButtonAnimation
        }
        statusMessage = "当前预设的按键动效已恢复默认。"
    }

    func setLinkStyle(_ style: LinkCursorStyle) {
        update { $0.linkStyle = style }
    }

    func setShellFallback(_ enabled: Bool) {
        update { $0.shellCursorFallback = enabled }
    }

    func setFullscreenPause(_ enabled: Bool) {
        update { $0.pauseInFullscreen = enabled }
    }

    func setDiagnostics(_ enabled: Bool) {
        update { $0.showDiagnostics = enabled }
    }

    func setColorMode(_ mode: CursorColorMode) {
        update { $0.colorMode = mode }
    }

    func setDisplayedColors(fill: String, outline: String) {
        guard canEditDisplayedColors,
              CursorSettings.isHexColor(fill),
              CursorSettings.isHexColor(outline),
              !CursorColors.bothTransparent(fill: fill, outline: outline) else {
            return
        }
        let original = CursorColors(fill.uppercased(), outline.uppercased())
            .transform(settings.colorMode)
        update {
            $0.accentColor = original.fill
            $0.outlineColor = original.outline
        }
    }

    func setAutoStart(_ enabled: Bool) {
        guard let startupSetter else {
            update { $0.autoStart = enabled }
            return
        }
        do {
            try startupSetter(enabled)
            update { $0.autoStart = enabled }
            statusMessage = enabled ? "已启用登录时自动启动。" : "已关闭登录时自动启动。"
        } catch {
            errorMessage = "无法修改开机启动设置：\(error.localizedDescription)"
            statusMessage = "登录启动设置失败，已保留原状态。"
        }
    }

    func setAutoUpdateEnabled(_ enabled: Bool) {
        autoUpdateEnabled = enabled
        store.autoUpdateEnabled = enabled
        scheduleAutoUpdateTimer()
        updateStatusText = enabled
            ? "已开启每日自动检查并安装正式版"
            : "检查 GitHub 上的最新正式版"
    }

    func toggleCursorMode() {
        isCursorEnabled.toggle()
        onCursorEnabledChanged?(isCursorEnabled)
        statusMessage = isCursorEnabled ? "指针动效已继续。" : "指针动效已暂停，原生指针已恢复。"
    }

    func setCursorEnabled(_ enabled: Bool) {
        guard isCursorEnabled != enabled else {
            return
        }
        isCursorEnabled = enabled
        onCursorEnabledChanged?(enabled)
    }

    func setHotKeyAvailable(_ available: Bool) {
        hotKeyAvailable = available
    }

    func updatePermissionState(
        accessibility: Bool,
        inputMonitoring: Bool,
        accessibilityTCC: Bool,
        inputMonitoringTCC: Bool
    ) {
        guard permissionsChecking
            || accessibilityTrusted != accessibility
            || inputMonitoringTrusted != inputMonitoring
            || accessibilityTCCGranted != accessibilityTCC
            || inputMonitoringTCCGranted != inputMonitoringTCC else {
            return
        }
        permissionsChecking = false
        accessibilityTrusted = accessibility
        inputMonitoringTrusted = inputMonitoring
        accessibilityTCCGranted = accessibilityTCC
        inputMonitoringTCCGranted = inputMonitoringTCC
    }

    func requestPermissions(_ kind: PermissionKind = .accessibility) {
        onOpenPermissions?(kind)
    }

    func refreshPermissions() {
        onRefreshPermissions?()
    }

    func checkForUpdates(userInitiated: Bool = true) async {
        guard !isCheckingUpdate, !isInstallingUpdate else {
            return
        }
        isCheckingUpdate = true
        updateStatusText = "正在检查 GitHub 正式版…"
        defer { isCheckingUpdate = false }
        do {
            let release = try await updateService.checkForUpdates(
                currentVersion: currentVersion
            )
            availableUpdate = release
            if let release {
                updateStatusText = "发现新版本 v\(release.version)"
                if !userInitiated && autoUpdateEnabled {
                    _ = await installAvailableUpdate()
                }
            } else {
                updateStatusText = "当前已是最新正式版 v\(currentVersion)"
            }
        } catch {
            availableUpdate = nil
            updateStatusText = "检查更新失败：\(error.localizedDescription)"
            if userInitiated {
                errorMessage = "检查更新失败：\(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    func installAvailableUpdate() async -> Bool {
        guard let release = availableUpdate,
              !isInstallingUpdate,
              !isCheckingUpdate else {
            return false
        }
        isInstallingUpdate = true
        updateStatusText = "正在下载并校验 v\(release.version)…"
        defer { isInstallingUpdate = false }
        do {
            try await updateService.downloadAndInstall(
                release,
                currentVersion: currentVersion
            )
            updateStatusText = "更新已验证，正在重启完成安装…"
            statusMessage = "即将重启并切换到 v\(release.version)。"
            onInstallReady?()
            return true
        } catch {
            updateStatusText = "更新失败：\(error.localizedDescription)"
            errorMessage = "无法安装更新：\(error.localizedDescription)"
            return false
        }
    }

    func importTheme(from url: URL) throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        let document = try CursorThemeCodec.deserialize(text)
        var imported = document.settings
        imported.autoStart = settings.autoStart
        apply(imported)
        statusMessage = "已导入主题：\(document.name)"
    }

    func exportTheme(to url: URL) throws {
        let text = CursorThemeCodec.serialize(
            settings,
            name: "\(Self.displayName(for: settings.preset)) Custom"
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
        statusMessage = "主题已导出：\(url.lastPathComponent)"
    }

    func releaseNotes() -> String {
        let fileManager = FileManager.default
        if let url = Bundle.main.resourceURL?.appendingPathComponent("RELEASE_NOTES.md"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        let cwd = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
        for base in [cwd, cwd.deletingLastPathComponent()] {
            let url = base.appendingPathComponent("Resources/RELEASE_NOTES.md")
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                return text
            }
        }
        return "# MorphCursor macOS\n\n当前版本 \(currentVersion)"
    }

    func scheduleAutoUpdateTimer() {
        autoUpdateTask?.cancel()
        autoUpdateTask = nil
        guard autoUpdateEnabled else {
            return
        }
        autoUpdateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 24 * 60 * 60 * 1_000_000_000)
            guard !Task.isCancelled else {
                return
            }
            await self?.checkForUpdates(userInitiated: false)
            self?.scheduleAutoUpdateTimer()
        }
    }

    func flushPendingSave() {
        pendingSave?.cancel()
        pendingSave = nil
        store.save(settings)
        store.saveProfiles(presetProfiles.snapshot())
    }

    func scheduleInitialSave() {
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }
            self.store.save(self.settings)
            self.store.saveProfiles(self.presetProfiles.snapshot())
            self.pendingSave = nil
        }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
    }

    static func displayName(for preset: CursorPreset) -> String {
        switch preset {
        case .vibeMinimal: return "V 形指针"
        case .neonTrail: return "切角箭头"
        case .softDot: return "柔和圆点"
        case .windowsClassic: return "经典箭头"
        }
    }
}
