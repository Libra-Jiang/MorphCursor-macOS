import AppKit
import SwiftUI

private struct ReleaseNotesView: View {
    let markdown: String
    let releaseURL: URL
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MorphCursor")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Warm.muted)
                    Text("本版更新")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Warm.ink)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(Warm.softGreen)

            ScrollView {
                Text(attributedNotes)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Warm.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 20)
            }
            .background(Warm.background)

            Rectangle()
                .fill(Warm.edge)
                .frame(height: 1)
            HStack {
                Link(destination: releaseURL) {
                    HStack(spacing: 4) {
                        Text("完整发布说明")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Warm.pine)
                }
                .buttonStyle(.plain)
                Spacer()
                Button("知道了") {
                    onClose()
                }
                .buttonStyle(WarmPrimaryButtonStyle(compact: true))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(Warm.paper)
        }
        .frame(minWidth: 560, minHeight: 520)
        .preferredColorScheme(.light)
    }

    private var attributedNotes: AttributedString {
        let cleaned = markdown
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "## ", with: "")
            .replacingOccurrences(of: "# ", with: "")
        return (try? AttributedString(markdown: cleaned)) ?? AttributedString(cleaned)
    }
}

@MainActor
final class ReleaseNotesWindowController: NSWindowController {
    private var dismissHandler: (() -> Void)?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 590),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MorphCursor 本版更新"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(
        markdown: String,
        releaseURL: URL = URL(
            string: "https://github.com/Libra-Jiang/MorphCursor-macOS/releases/latest"
        )!
    ) {
        guard let window else {
            return
        }
        let content = ReleaseNotesView(
            markdown: markdown,
            releaseURL: releaseURL,
            onClose: { [weak self] in self?.window?.close() }
        )
        let hosting = NSHostingView(rootView: content)
        window.contentView = hosting
        window.setContentSize(NSSize(width: 620, height: 590))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
