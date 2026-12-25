import AppKit
import MorphCursorCore

@MainActor
final class TrayController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let onOpenSettings: (SettingsPage?) -> Void
    private let onCheckUpdates: () -> Void
    private let onShowReleaseNotes: () -> Void
    private let onOpenPermissions: () -> Void
    private let onQuit: () -> Void

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem()
    private let shellFallbackItem = NSMenuItem()
    private let fullscreenItem = NSMenuItem()
    private let diagnosticsItem = NSMenuItem()
    private var presetItems: [(CursorPreset, NSMenuItem)] = []
    private var linkItems: [(LinkCursorStyle, NSMenuItem)] = []

    init(
        model: AppModel,
        onOpenSettings: @escaping (SettingsPage?) -> Void,
        onCheckUpdates: @escaping () -> Void,
        onShowReleaseNotes: @escaping () -> Void,
        onOpenPermissions: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.model = model
        self.onOpenSettings = onOpenSettings
        self.onCheckUpdates = onCheckUpdates
        self.onShowReleaseNotes = onShowReleaseNotes
        self.onOpenPermissions = onOpenPermissions
        self.onQuit = onQuit
        super.init()
        configureStatusItem()
        buildMenu()
        syncState()
    }

    func syncState() {
        toggleItem.title = model.isCursorEnabled
            ? "暂停指针动效    ⌃⌥M"
            : "继续指针动效    ⌃⌥M"
        shellFallbackItem.state = model.settings.shellCursorFallback ? .on : .off
        fullscreenItem.state = model.settings.pauseInFullscreen ? .on : .off
        diagnosticsItem.state = model.settings.showDiagnostics ? .on : .off
        for (preset, item) in presetItems {
            item.state = model.settings.preset == preset ? .on : .off
        }
        for (style, item) in linkItems {
            item.state = model.settings.linkStyle == style ? .on : .off
        }
    }

    private func configureStatusItem() {
        if let button = statusItem.button {
            button.image = Self.makeStatusIcon()
            button.imagePosition = .imageOnly
            button.toolTip = "MorphCursor"
            button.setAccessibilityLabel("MorphCursor")
        }
        menu.delegate = self
        statusItem.menu = menu
    }

    private func buildMenu() {
        menu.removeAllItems()
        menu.autoenablesItems = false

        let open = NSMenuItem(
            title: "打开设置…",
            action: #selector(openSettingsAction),
            keyEquivalent: ","
        )
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())

        toggleItem.action = #selector(toggleAction)
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())

        let presetRoot = NSMenuItem(title: "预设", action: nil, keyEquivalent: "")
        let presetMenu = NSMenu(title: "预设")
        for preset in CursorPreset.allCases {
            let item = NSMenuItem(
                title: AppModel.displayName(for: preset),
                action: #selector(selectPresetAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset.rawValue
            presetMenu.addItem(item)
            presetItems.append((preset, item))
        }
        presetRoot.submenu = presetMenu
        menu.addItem(presetRoot)

        let linkRoot = NSMenuItem(title: "链接样式", action: nil, keyEquivalent: "")
        let linkMenu = NSMenu(title: "链接样式")
        for (style, title) in [
            (LinkCursorStyle.circle, "极简圆环"),
            (LinkCursorStyle.hand, "灵动手型")
        ] {
            let item = NSMenuItem(
                title: title,
                action: #selector(selectLinkStyleAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = style.rawValue
            linkMenu.addItem(item)
            linkItems.append((style, item))
        }
        linkRoot.submenu = linkMenu
        menu.addItem(linkRoot)
        menu.addItem(.separator())

        shellFallbackItem.title = "系统界面使用备用指针"
        shellFallbackItem.action = #selector(toggleShellFallbackAction)
        shellFallbackItem.target = self
        menu.addItem(shellFallbackItem)

        fullscreenItem.title = "全屏自动避让"
        fullscreenItem.action = #selector(toggleFullscreenAction)
        fullscreenItem.target = self
        menu.addItem(fullscreenItem)

        diagnosticsItem.title = "显示性能信息"
        diagnosticsItem.action = #selector(toggleDiagnosticsAction)
        diagnosticsItem.target = self
        menu.addItem(diagnosticsItem)
        menu.addItem(.separator())

        let update = NSMenuItem(
            title: "检查更新…",
            action: #selector(checkUpdatesAction),
            keyEquivalent: ""
        )
        update.target = self
        menu.addItem(update)

        let notes = NSMenuItem(
            title: "本版更新",
            action: #selector(releaseNotesAction),
            keyEquivalent: ""
        )
        notes.target = self
        menu.addItem(notes)

        let permissions = NSMenuItem(
            title: "辅助功能与输入监控…",
            action: #selector(permissionsAction),
            keyEquivalent: ""
        )
        permissions.target = self
        menu.addItem(permissions)
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出 MorphCursor",
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncState()
    }

    @objc private func openSettingsAction() {
        onOpenSettings(nil)
    }

    @objc private func toggleAction() {
        model.toggleCursorMode()
    }

    @objc private func selectPresetAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = CursorPreset(rawValue: raw) else {
            return
        }
        model.selectPreset(preset)
    }

    @objc private func selectLinkStyleAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = LinkCursorStyle(rawValue: raw) else {
            return
        }
        model.setLinkStyle(style)
    }

    @objc private func toggleShellFallbackAction() {
        model.setShellFallback(!model.settings.shellCursorFallback)
    }

    @objc private func toggleFullscreenAction() {
        model.setFullscreenPause(!model.settings.pauseInFullscreen)
    }

    @objc private func toggleDiagnosticsAction() {
        model.setDiagnostics(!model.settings.showDiagnostics)
    }

    @objc private func checkUpdatesAction() {
        onCheckUpdates()
    }

    @objc private func releaseNotesAction() {
        onShowReleaseNotes()
    }

    @objc private func permissionsAction() {
        onOpenPermissions()
    }

    @objc private func quitAction() {
        onQuit()
    }

    private static func makeStatusIcon() -> NSImage {
        if let symbol = NSImage(
            systemSymbolName: "cursorarrow.motionlines",
            accessibilityDescription: "MorphCursor"
        ) {
            let configured = symbol.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            ) ?? symbol
            configured.isTemplate = true
            return configured
        }
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()
        NSColor.black.setStroke()
        NSColor.black.setFill()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 4.5, y: 15.5))
        arrow.line(to: NSPoint(x: 5.7, y: 4.6))
        arrow.line(to: NSPoint(x: 8.8, y: 8.0))
        arrow.line(to: NSPoint(x: 11.3, y: 3.7))
        arrow.line(to: NSPoint(x: 13.3, y: 4.9))
        arrow.line(to: NSPoint(x: 10.8, y: 9.2))
        arrow.line(to: NSPoint(x: 14.8, y: 9.3))
        arrow.close()
        arrow.lineJoinStyle = .round
        arrow.fill()
        NSBezierPath(ovalIn: NSRect(x: 13, y: 13, width: 3.6, height: 3.6)).fill()
        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}
