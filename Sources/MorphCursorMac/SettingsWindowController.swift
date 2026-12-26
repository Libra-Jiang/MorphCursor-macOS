import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let pointerPreview = PointerPreviewModel()
    private let finderPreview = FinderPreviewModel()
    private let uiState = SettingsUIState()
    private var window: NSWindow?
    var onClose: (() -> Void)?

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    func show(page: SettingsPage? = nil) {
        if let page {
            model.selectedPage = page
        }
        if window == nil {
            let root = SettingsView(
                model: model,
                pointerPreview: pointerPreview,
                finderPreview: finderPreview,
                uiState: uiState,
                onClose: { [weak self] in
                    self?.window?.close()
                }
            )
            let hosting = NSHostingController(rootView: root)
            let newWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                styleMask: [
                    .titled,
                    .closable,
                    .miniaturizable,
                    .resizable,
                    .fullSizeContentView
                ],
                backing: .buffered,
                defer: false
            )
            newWindow.title = "MorphCursor"
            newWindow.titleVisibility = .hidden
            newWindow.titlebarAppearsTransparent = true
            newWindow.isMovableByWindowBackground = true
            newWindow.isReleasedWhenClosed = false
            newWindow.contentViewController = hosting
            newWindow.contentMinSize = NSSize(width: 1060, height: 720)
            newWindow.backgroundColor = NSColor(
                calibratedRed: 0.98,
                green: 0.976,
                blue: 0.961,
                alpha: 1
            )
            newWindow.delegate = self
            newWindow.center()
            window = newWindow
        }
        guard let window else {
            return
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            window.makeFirstResponder(nil)
        }
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
