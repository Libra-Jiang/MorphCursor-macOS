import AppKit
import MorphCursorCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsUIState: ObservableObject {
    @Published var showResetConfirmation = false
    @Published var linkClicks = 0
    @Published var playgroundFeedback = "悬停或点击上方控件，体验不同状态。"
    @Published var playgroundText = "拖选这行文字，试试指针变化"
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    let pointerPreview: PointerPreviewModel
    let finderPreview: FinderPreviewModel
    @ObservedObject var uiState: SettingsUIState

    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(Warm.edge)
                .frame(height: 1)
            HStack(alignment: .top, spacing: 0) {
                sidebar
                    .frame(width: 346)
                Rectangle()
                    .fill(Warm.edge)
                    .frame(width: 1)
                pagePane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Rectangle()
                .fill(Warm.edge)
                .frame(height: 1)
            footer
        }
        .background(Warm.background)
        .preferredColorScheme(.light)
        .frame(minWidth: 1060, minHeight: 720)
        .onChange(of: model.settings.releaseBounceEnergy) { _ in
            pointerPreview.replayLastPress()
        }
        .onChange(of: model.settings.rightClickColor) { _ in
            pointerPreview.previewColor()
        }
        .onChange(of: model.settings.colorMode) { _ in
            pointerPreview.previewColor()
        }
        .onChange(of: model.settings.finderEnabled) { enabled in
            if enabled && model.selectedPage == .finder {
                scheduleFinderPreview()
            } else if !enabled {
                finderPreview.cancelScheduledPlay()
            }
        }
        .onChange(of: model.selectedPage) { page in
            NSApp.keyWindow?.makeFirstResponder(nil)
            if page == .finder && model.settings.finderEnabled {
                scheduleFinderPreview()
            } else {
                finderPreview.cancelScheduledPlay()
                if page == .system {
                    model.refreshPermissions()
                }
            }
        }
        .onAppear {
            if model.selectedPage == .finder && model.settings.finderEnabled {
                scheduleFinderPreview()
            }
        }
        .alert(
            "MorphCursor",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("好") {
                model.errorMessage = nil
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert(
            "恢复当前预设",
            isPresented: Binding(
                get: { uiState.showResetConfirmation },
                set: { uiState.showResetConfirmation = $0 }
            )
        ) {
            Button("恢复", role: .destructive) {
                model.resetCurrentPreset()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("要恢复“\(AppModel.displayName(for: model.settings.preset))”的出厂参数吗？其他预设不会改变。")
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("MorphCursor")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                Text("v\(model.currentVersion) · macOS")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Warm.muted)
            }
            Spacer(minLength: 20)
            HStack(spacing: 4) {
                ForEach(SettingsPage.allCases) { page in
                    Button {
                        model.selectedPage = page
                    } label: {
                        Text(page.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(
                                model.selectedPage == page ? Warm.pineDeep : Warm.muted
                            )
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(
                                model.selectedPage == page
                                    ? Warm.selected
                                    : Color.clear
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 20)
            HStack(spacing: 6) {
                Circle()
                    .fill(model.isCursorEnabled ? Warm.pine : Warm.warning)
                    .frame(width: 7, height: 7)
                Text(model.isCursorEnabled ? "动效运行中" : "已暂停")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Warm.muted)
            }
        }
        .padding(.top, 34)
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 15) {
            previewCard
            playground
            Spacer(minLength: 0)
        }
        .padding(18)
    }

    private var previewCard: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(red: 0.376, green: 0.506, blue: 0.431))
                        .frame(width: 7, height: 7)
                    Text(model.selectedPage == .finder ? "寻找指针预览" : "实时预览")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 0.263, green: 0.322, blue: 0.282))
                }
                Spacer()
                if model.selectedPage == .finder {
                    FinderZoomLabel(model: finderPreview)
                } else {
                    Text(AppModel.displayName(for: model.settings.preset))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(red: 0.345, green: 0.4, blue: 0.36))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 13)

            Spacer(minLength: 0)

            if model.selectedPage == .finder {
                FinderPreviewView(settings: model.settings, model: finderPreview)
                    .frame(height: 188)
                    .padding(.horizontal, 16)
            } else {
                PointerPreviewView(
                    settings: model.settings,
                    large: true,
                    model: pointerPreview
                )
                .frame(height: 178)
                .padding(.horizontal, 12)
            }

            Spacer(minLength: 0)

            if model.selectedPage == .finder {
                HStack(spacing: 8) {
                    Button {
                        finderPreview.play(fast: false)
                    } label: {
                        Label("轻甩预览", systemImage: "play.fill")
                    }
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
                    Button {
                        finderPreview.play(fast: true)
                    } label: {
                        Label("快甩预览", systemImage: "forward.fill")
                    }
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
                }
                .padding(.bottom, 14)
                .disabled(!model.settings.finderEnabled)
                .opacity(model.settings.finderEnabled ? 1 : 0.45)
            } else {
                HStack(spacing: 6) {
                    previewButton("左键", button: 0)
                    previewButton("中键", button: 1)
                    previewButton("右键", button: 2)
                }
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 278)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.925, green: 0.943, blue: 0.918),
                                Color(red: 0.843, green: 0.878, blue: 0.839)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Ellipse()
                    .fill(Color(red: 0.906, green: 0.737, blue: 0.592).opacity(0.72))
                    .frame(width: 68, height: 68)
                    .offset(x: 104, y: -82)
                Ellipse()
                    .fill(Color(red: 0.749, green: 0.812, blue: 0.737).opacity(0.7))
                    .frame(width: 330, height: 140)
                    .offset(x: -42, y: 118)
                Ellipse()
                    .fill(Color(red: 0.49, green: 0.62, blue: 0.55).opacity(0.48))
                    .frame(width: 360, height: 120)
                    .offset(x: 44, y: 162)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private func previewButton(_ title: String, button: Int) -> some View {
        Button(title) {
            pointerPreview.press(button)
        }
        .buttonStyle(WarmSecondaryButtonStyle(compact: true))
    }

    private var playground: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("交互试验场")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Warm.ink)
            HStack(spacing: 5) {
                PlaygroundCell(
                    title: "链接",
                    cursor: .pointingHand
                ) {
                    uiState.linkClicks += 1
                    uiState.playgroundFeedback = "链接已响应点击 · 第 \(uiState.linkClicks) 次"
                }
                PlaygroundCell(
                    title: "禁止",
                    cursor: .operationNotAllowed
                ) {
                    uiState.playgroundFeedback = model.settings.leftButtonAnimation == .none
                        ? "左键动效已关闭。"
                        : "已触发禁止指针的轻微震动。"
                }
                PlaygroundCell(
                    title: "缩放",
                    cursor: .resizeLeftRight
                ) {
                    uiState.playgroundFeedback = "缩放指针已激活。"
                }
                PlaygroundCell(
                    title: "准星",
                    cursor: .crosshair
                ) {
                    uiState.playgroundFeedback = "准星指针已激活。"
                }
                PlaygroundCell(
                    title: "帮助",
                    cursor: CursorPalette.helpCursor
                ) {
                    uiState.playgroundFeedback = "帮助指针已激活。"
                }
            }
            TextField("", text: $uiState.playgroundText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Warm.ink)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Warm.paper)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Warm.edge, lineWidth: 1)
                )
            Text(uiState.playgroundFeedback)
                .font(.system(size: 11))
                .foregroundStyle(Warm.muted)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pagePane: some View {
        ZStack {
            pageLayer(.appearance, content: appearancePage)
            pageLayer(.buttons, content: buttonsPage)
            pageLayer(.motion, content: motionPage)
            pageLayer(.finder, content: finderPage)
            pageLayer(.system, content: systemPage)
        }
        .background(Warm.background)
        .clipped()
    }

    private func pageLayer<Content: View>(
        _ page: SettingsPage,
        content: Content
    ) -> some View {
        let selected = model.selectedPage == page
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .opacity(selected ? 1 : 0)
        .allowsHitTesting(selected)
        .disabled(!selected)
        .accessibilityHidden(!selected)
        .zIndex(selected ? 1 : 0)
    }

    private var appearancePage: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                SectionHeading(
                    title: "预设外观",
                    detail: "每套预设单独记忆尺寸、配色、描边、链接样式与运动参数。"
                )
                Spacer()
                Button("恢复预设") {
                    uiState.showResetConfirmation = true
                }
                .buttonStyle(WarmSecondaryButtonStyle(compact: true))
            }
            presetRow

            VStack(alignment: .leading, spacing: 11) {
                Text("链接指针样式")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                Picker(
                    "",
                    selection: Binding(
                        get: { model.settings.linkStyle },
                        set: { model.setLinkStyle($0) }
                    )
                ) {
                    Text("极简圆环").tag(LinkCursorStyle.circle)
                    Text("灵动手型").tag(LinkCursorStyle.hand)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .warmCard()

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("指针配色")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Warm.ink)
                    Spacer()
                    Text(colorModeHint)
                        .font(.system(size: 11))
                        .foregroundStyle(Warm.muted)
                }
                Picker(
                    "",
                    selection: Binding(
                        get: { model.settings.colorMode },
                        set: { model.setColorMode($0) }
                    )
                ) {
                    Text("原色").tag(CursorColorMode.original)
                    Text("颜色反转").tag(CursorColorMode.inverted)
                    Text("内外互换").tag(CursorColorMode.swapped)
                    Text("黑底白边").tag(CursorColorMode.blackOnWhite)
                    Text("白底黑边").tag(CursorColorMode.whiteOnBlack)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                ColorEditorRow(
                    title: "主色",
                    hex: Binding(
                        get: { model.displayedColors.fill },
                        set: { value in
                            model.setDisplayedColors(
                                fill: value,
                                outline: model.displayedColors.outline
                            )
                        }
                    ),
                    enabled: model.canEditDisplayedColors
                )
                ColorEditorRow(
                    title: "描边色",
                    hex: Binding(
                        get: { model.displayedColors.outline },
                        set: { value in
                            model.setDisplayedColors(
                                fill: model.displayedColors.fill,
                                outline: value
                            )
                        }
                    ),
                    enabled: model.canEditDisplayedColors
                )
                ColorEditorRow(
                    title: "按键动效色",
                    hex: Binding(
                        get: { model.settings.rightClickColor },
                        set: { value in
                            model.update { $0.rightClickColor = value }
                        }
                    )
                )
                Text("支持 #RRGGBB 与带透明度的 #AARRGGBB；反色、互换和黑白模式不会覆盖已保存的调色板。")
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
            }
            .warmCard()

            VStack(alignment: .leading, spacing: 12) {
                Text("尺寸与描边")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                SettingSlider(
                    title: "指针大小",
                    value: binding(\.cursorSize),
                    range: 0.5...3.0,
                    step: 0.01,
                    valueText: String(format: "%.2f×", model.settings.cursorSize)
                )
                SettingSlider(
                    title: "描边粗细",
                    value: binding(\.strokeWidth),
                    range: 0.8...4.0,
                    step: 0.1,
                    valueText: String(format: "%.1f px", model.settings.strokeWidth)
                )
            }
            .warmCard()
        }
    }

    private var buttonsPage: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                SectionHeading(
                    title: "按键动效",
                    detail: "左、中、右键可分别绑定动效；多个按键共用时，最后一个松开才回弹。"
                )
                Spacer()
                Button("恢复默认动效") {
                    model.resetCurrentAnimations()
                }
                .buttonStyle(WarmSecondaryButtonStyle(compact: true))
            }
            presetRow
            VStack(spacing: 14) {
                animationRow(
                    title: "左键",
                    button: 0,
                    selection: binding(\.leftButtonAnimation)
                )
                Divider().overlay(Warm.edge)
                animationRow(
                    title: "中键",
                    button: 1,
                    selection: binding(\.middleButtonAnimation)
                )
                Divider().overlay(Warm.edge)
                animationRow(
                    title: "右键",
                    button: 2,
                    selection: binding(\.rightButtonAnimation)
                )
            }
            .warmCard()
            Text("每套指针单独保存。动效可重复选择，不影响鼠标按键功能；在左侧按预览按钮可随时重播。")
                .font(.system(size: 11))
                .foregroundStyle(Warm.muted)
        }
    }

    private var motionPage: some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionHeading(
                title: "运动手感",
                detail: "运动参数随预设保存；刷新率是每秒重绘上限，实际帧率仍受显示器刷新与系统合成限制。"
            )
            VStack(alignment: .leading, spacing: 14) {
                SettingSlider(
                    title: "刷新率上限",
                    value: Binding(
                        get: { Double(model.settings.refreshRate) },
                        set: { value in
                            model.update { $0.refreshRate = Int(value.rounded()) }
                        }
                    ),
                    range: 30...240,
                    step: 1,
                    valueText: "\(model.settings.refreshRate) Hz"
                )
                Divider().overlay(Warm.edge)
                HStack {
                    Text("跟随手感")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Warm.ink)
                        .frame(width: 118, alignment: .leading)
                    Picker(
                        "",
                        selection: Binding(
                            get: { followChoice },
                            set: { setFollowChoice($0) }
                        )
                    ) {
                        Text("柔和").tag(0)
                        Text("均衡").tag(1)
                        Text("灵敏").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Text("从柔和到灵敏，指针会更快跟上鼠标；三档分别使用 18 / 24 / 28 Hz 的固定频率与阻尼配对。")
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
            }
            .warmCard()

            VStack(alignment: .leading, spacing: 12) {
                Text("惯性、过渡与点击")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                SettingSlider(
                    title: "锚定甩动强度",
                    value: binding(\.velocityStretchStrength),
                    range: 0...5,
                    step: 0.05,
                    valueText: String(format: "%.2f×", model.settings.velocityStretchStrength)
                )
                SettingSlider(
                    title: "锚点回正速度",
                    value: binding(\.inertiaSpeed),
                    range: 1...30,
                    step: 0.5,
                    valueText: String(format: "%.1f", model.settings.inertiaSpeed)
                )
                SettingSlider(
                    title: "形态过渡速度",
                    value: binding(\.transitionSpeed),
                    range: 1...30,
                    step: 0.1,
                    valueText: String(format: "%.1f", model.settings.transitionSpeed)
                )
                SettingSlider(
                    title: "回弹势能",
                    value: binding(\.releaseBounceEnergy),
                    range: 0...4,
                    step: 0.05,
                    valueText: model.settings.releaseBounceEnergy <= 0.001
                        ? "关闭"
                        : String(format: "%.2f×", model.settings.releaseBounceEnergy)
                )
                Text("先把左、中、右键试按一次，再调节回弹势能即可重播。设为 0 会平滑复位但不再越过静止位置。")
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
            }
            .warmCard()
        }
    }

    private var finderPage: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 8) {
                Text("晃一晃，找到指针")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Warm.pineDeep)
                Text("快速左右或上下晃动两次，画圈不会触发。放大倍数随甩动速度线性增加，停下后弹回原来的大小。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Warm.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Warm.softGreen)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(Warm.edge, lineWidth: 1)
            )

            ToggleRow(
                title: "晃动放大指针",
                detail: "从桌面晃进菜单时继续放大；拖动与画圈不会触发。",
                isOn: binding(\.finderEnabled)
            )
            .warmCard(padding: 13)

            ToggleRow(
                title: "全屏时也允许摇晃寻找",
                detail: "默认关闭；开启后可覆盖全屏静态避让，让快速晃动继续放大、拉伸并显示星星。",
                isOn: binding(\.finderInFullscreen)
            )
            .warmCard(padding: 13)
            .disabled(!model.settings.finderEnabled)
            .opacity(model.settings.finderEnabled ? 1 : 0.55)

            VStack(alignment: .leading, spacing: 13) {
                Text("放大上限")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                HStack(spacing: 6) {
                    ForEach(2...7, id: \.self) { zoom in
                        Button {
                            model.update { $0.finderZoom = zoom }
                        } label: {
                            Text("\(zoom)×")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .foregroundStyle(
                                    model.settings.finderZoom == zoom
                                        ? Warm.pineDeep
                                        : Warm.muted
                                )
                                .background(
                                    model.settings.finderZoom == zoom
                                        ? Warm.selected
                                        : Warm.paper
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(
                                            model.settings.finderZoom == zoom
                                                ? Warm.pine
                                                : Warm.edge,
                                            lineWidth: 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider().overlay(Warm.edge)
                Text("果冻弹性")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                Picker(
                    "",
                    selection: Binding(
                        get: { model.settings.finderElasticity },
                        set: { value in
                            model.update { $0.finderElasticity = value }
                        }
                    )
                ) {
                    Text("轻弹").tag(1)
                    Text("Q 弹").tag(2)
                    Text("超弹").tag(3)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(elasticityHint)
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
            }
            .warmCard()
            .disabled(!model.settings.finderEnabled)
            .opacity(model.settings.finderEnabled ? 1 : 0.55)

            ToggleRow(
                title: "持续晃动时冒星星",
                detail: "连续晃动约 1.2 秒后，小星星从指针周围冒出；点击或按键后约 150 毫秒收回。",
                isOn: binding(\.finderStars)
            )
            .warmCard(padding: 13)
            .disabled(!model.settings.finderEnabled)
            .opacity(model.settings.finderEnabled ? 1 : 0.55)

            Text("单向移动、拖动和未开启“全屏时也允许摇晃寻找”时的全屏画面不会触发。点击或按键后，指针会快速缩回原大小。")
                .font(.system(size: 11))
                .foregroundStyle(Warm.muted)
        }
    }

    private var systemPage: some View {
        VStack(alignment: .leading, spacing: 15) {
            SectionHeading(
                title: "系统设置",
                detail: "macOS 权限、更新、启动与全屏避让集中在这里管理。"
            )

            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MorphCursor v\(model.currentVersion)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Warm.ink)
                        Text("通过 GitHub 正式版检查、SHA-256 校验并原地更新。")
                            .font(.system(size: 11))
                            .foregroundStyle(Warm.muted)
                    }
                    Spacer()
                    Button("本版更新") {
                        model.onShowReleaseNotes?(model.releaseNotes())
                    }
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
                    Button {
                        Task { await model.checkForUpdates(userInitiated: true) }
                    } label: {
                        if model.isCheckingUpdate {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 70)
                        } else {
                            Text("检查更新")
                        }
                    }
                    .buttonStyle(WarmPrimaryButtonStyle(compact: true))
                    .disabled(model.isCheckingUpdate || model.isInstallingUpdate)
                }
                if let update = model.availableUpdate {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("发现 v\(update.version)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Warm.pineDeep)
                            Text("下载 \(ByteCountFormatter.string(fromByteCount: update.size, countStyle: .file)) · \(update.assetName)")
                                .font(.system(size: 11))
                                .foregroundStyle(Warm.muted)
                        }
                        Spacer()
                        Button(model.isInstallingUpdate ? "正在安装…" : "立即更新") {
                            Task { _ = await model.installAvailableUpdate() }
                        }
                        .buttonStyle(WarmPrimaryButtonStyle(compact: true))
                        .disabled(model.isInstallingUpdate)
                    }
                    .padding(10)
                    .background(Warm.softGreen)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                HStack(spacing: 8) {
                    if model.isCheckingUpdate || model.isInstallingUpdate {
                        ProgressView().controlSize(.small)
                    }
                    Text(model.updateStatusText)
                        .font(.system(size: 11))
                        .foregroundStyle(Warm.muted)
                }
                Toggle(
                    "自动检查并安装正式版",
                    isOn: Binding(
                        get: { model.autoUpdateEnabled },
                        set: { model.setAutoUpdateEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .tint(Warm.pine)
                .font(.system(size: 12.5))
                Text("启动约 15 秒后及每隔 24 小时检查 GitHub。导入主题不会开启自动安装。")
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
            }
            .warmCard()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("macOS 权限")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Warm.ink)
                        Text("用于识别鼠标下的系统光标，并让任意按键立即结束寻找指针。")
                            .font(.system(size: 11))
                            .foregroundStyle(Warm.muted)
                    }
                    Spacer()
                    Button("刷新状态") {
                        model.refreshPermissions()
                    }
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
                }
                PermissionStatusRow(
                    title: PermissionKind.accessibility.title,
                    detail: PermissionKind.accessibility.detail,
                    granted: model.accessibilityTrusted,
                    tccGranted: model.accessibilityTCCGranted,
                    checking: model.permissionsChecking,
                    actionTitle: PermissionKind.accessibility.actionTitle,
                    action: {
                        model.requestPermissions(.accessibility)
                    }
                )
                PermissionStatusRow(
                    title: PermissionKind.inputMonitoring.title,
                    detail: PermissionKind.inputMonitoring.detail,
                    granted: model.inputMonitoringTrusted,
                    tccGranted: model.inputMonitoringTCCGranted,
                    checking: model.permissionsChecking,
                    actionTitle: PermissionKind.inputMonitoring.actionTitle,
                    action: {
                        model.requestPermissions(.inputMonitoring)
                    }
                )
                if !model.inputMonitoringTCCGranted {
                    Text("若“输入监控”页未列出 MorphCursor，请点击“+”添加并开启；修改后状态会自动刷新。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Warm.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if hasStalePermissionGrant {
                    Text("系统设置中保留的是旧版本的授权，但当前构建的签名尚未被 macOS 确认。这通常发生在应用更新或重新构建后；仅重启无效。请分别关闭再开启上方开关（需触控 ID/密码），或用“−”移除后重新添加当前的 MorphCursor。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Warm.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("未授权时，基础动画、覆盖层、菜单栏与 ⌃⌥M 热键仍可工作；点击和按键打断可能延迟。若显示“待重新确认”，仅重启 MorphCursor 不会更新旧签名授权，请按上方步骤重新确认。")
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .warmCard()

            VStack(alignment: .leading, spacing: 2) {
                Text("系统行为")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                    .padding(.bottom, 4)
                ToggleRow(
                    title: "隐藏 macOS 原生指针",
                    detail: "在普通桌面与系统界面用同主题覆盖指针替换系统指针。",
                    isOn: binding(\.hideNativeCursor)
                )
                Divider().overlay(Warm.edge)
                ToggleRow(
                    title: "系统界面使用备用指针",
                    detail: "Dock、菜单栏、Control Center、Spotlight 与应用切换器使用当前主题。",
                    isOn: Binding(
                        get: { model.settings.shellCursorFallback },
                        set: { model.setShellFallback($0) }
                    )
                )
                Divider().overlay(Warm.edge)
                ToggleRow(
                    title: "备用指针保留弹性和按键动效",
                    detail: "关闭后系统界面仅显示静态主题指针；遇到卡顿或闪烁可单独关闭。",
                    isOn: binding(\.shellCursorAnimation)
                )
                .disabled(!model.settings.shellCursorFallback)
                .opacity(model.settings.shellCursorFallback ? 1 : 0.55)
                Divider().overlay(Warm.edge)
                ToggleRow(
                    title: "全屏游戏与视频时自动避让",
                    detail: "暂停动态形变并保留当前主题的静态指针，避免遮挡全屏内容。",
                    isOn: Binding(
                        get: { model.settings.pauseInFullscreen },
                        set: { model.setFullscreenPause($0) }
                    )
                )
                Divider().overlay(Warm.edge)
                ToggleRow(
                    title: "点击瞬间热点吸附防偏",
                    detail: "按下时把视觉位置向真实热点快速吸附，减少惯性造成的落点错觉。",
                    isOn: binding(\.clickAnchorSnap)
                )
                Divider().overlay(Warm.edge)
                ToggleRow(
                    title: "登录 macOS 后自动启动",
                    detail: "使用系统登录项注册当前应用；移动应用后需要重新授权。",
                    isOn: Binding(
                        get: { model.settings.autoStart },
                        set: { model.setAutoStart($0) }
                    )
                )
                Divider().overlay(Warm.edge)
                ToggleRow(
                    title: "显示性能信息",
                    detail: "在覆盖层左上角显示预设、指针状态、帧率与更新耗时。",
                    isOn: Binding(
                        get: { model.settings.showDiagnostics },
                        set: { model.setDiagnostics($0) }
                    )
                )
            }
            .warmCard()

            VStack(alignment: .leading, spacing: 9) {
                Text("配置与维护")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                Text(model.store.userSettingsURL.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Warm.muted)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button("恢复当前预设") {
                    uiState.showResetConfirmation = true
                    }
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
                    Button("恢复默认按键动效") {
                        model.resetCurrentAnimations()
                    }
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
                }
                Text("macOS 不提供 Windows 的 UIAccess、注册表系统指针替换和安全桌面接口。本应用不安装证书、不要求管理员权限，并以原生权限与回退策略替代。")
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .warmCard()
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("导入主题") {
                importTheme()
            }
            .buttonStyle(WarmSecondaryButtonStyle(compact: true))
            Button("导出主题") {
                exportTheme()
            }
            .buttonStyle(WarmSecondaryButtonStyle(compact: true))
            Spacer()
            Text(model.statusMessage)
                .font(.system(size: 11))
                .foregroundStyle(Warm.muted)
                .lineLimit(1)
            Spacer()
            Button("完成") {
                onClose()
            }
            .buttonStyle(WarmPrimaryButtonStyle(compact: true))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(Warm.paper)
    }

    private var presetRow: some View {
        HStack(spacing: 8) {
            ForEach(CursorPreset.allCases, id: \.self) { preset in
                let selected = model.settings.preset == preset
                Button {
                    model.selectPreset(preset)
                } label: {
                    VStack(spacing: 2) {
                        PointerThumbnailView(settings: model.settings(for: preset))
                            .frame(height: 46)
                            .allowsHitTesting(false)
                        Text(AppModel.displayName(for: preset))
                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Warm.pineDeep : Warm.muted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(selected ? Warm.selected : Warm.paper)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(selected ? Warm.pine : Warm.edge, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func animationRow(
        title: String,
        button: Int,
        selection: Binding<ButtonAnimation>
    ) -> some View {
        HStack(spacing: 14) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Warm.ink)
                .frame(width: 48, alignment: .leading)
            Picker("", selection: selection) {
                ForEach(animationChoices, id: \.0) { choice in
                    Text(choice.1).tag(choice.0)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: selection.wrappedValue) { _ in
                guard model.selectedPage == .buttons else {
                    return
                }
                pointerPreview.press(button)
            }
        }
    }

    private var animationChoices: [(ButtonAnimation, String)] {
        let style = model.settings.baseStyle
        let primary: String
        let secondary: String
        let squeeze: String
        switch style {
        case .chevron:
            primary = "左臂收短"
            secondary = "右臂收短"
            squeeze = "整体收缩"
        case .cutArrow:
            primary = "左角收拢"
            secondary = "右角收拢"
            squeeze = "整体收缩"
        case .windowsArrow:
            primary = "两翼合拢"
            secondary = "顺时针偏转"
            squeeze = "整体收缩"
        case .dot:
            primary = "原色缩小"
            secondary = "放大变色"
            squeeze = "缩小变色"
        default:
            primary = "箭头压缩"
            secondary = "顺时针偏转"
            squeeze = "整体收缩"
        }
        return [
            (.primary, primary),
            (.squeeze, squeeze),
            (.secondary, secondary),
            (.none, "无动效")
        ]
    }

    private var followChoice: Int {
        let frequency = model.settings.followFrequency
        if frequency < 21 {
            return 0
        }
        if frequency > 26 {
            return 2
        }
        return 1
    }

    private func setFollowChoice(_ choice: Int) {
        let profile: FollowProfile = choice == 0
            ? .soft
            : choice == 2 ? .responsive : .balanced
        model.update {
            $0.followFrequency = profile.frequency
            $0.dampingRatio = profile.damping
        }
    }

    private func scheduleFinderPreview() {
        finderPreview.schedulePlay(fast: true)
    }

    private var colorModeHint: String {
        switch model.settings.colorMode {
        case .original:
            return "使用当前预设保存的主色与描边色"
        case .inverted:
            return "显示反色后的色值，透明度不变"
        case .swapped:
            return "主色与描边已交换"
        case .blackOnWhite:
            return "黑白反转 · 选原色可继续调色"
        case .whiteOnBlack:
            return "黑白反转 · 选原色可继续调色"
        }
    }

    private var elasticityHint: String {
        switch model.settings.finderElasticity {
        case 1:
            return "拉扯幅度小，很快恢复。"
        case 3:
            return "拉伸更长，停下后多弹两下。"
        default:
            return "明显拉伸，在折返时挤压回弹。"
        }
    }

    private var hasStalePermissionGrant: Bool {
        (model.accessibilityTCCGranted && !model.accessibilityTrusted)
            || (model.inputMonitoringTCCGranted && !model.inputMonitoringTrusted)
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<CursorSettings, Value>
    ) -> Binding<Value> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { value in
                model.update { $0[keyPath: keyPath] = value }
            }
        )
    }

    private func importTheme() {
        let panel = NSOpenPanel()
        panel.title = "导入 MorphCursor 主题"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        do {
            try model.importTheme(from: url)
        } catch {
            model.errorMessage = "无法导入这个主题文件。\n\n\(error.localizedDescription)"
        }
    }

    private func exportTheme() {
        let panel = NSSavePanel()
        panel.title = "导出 MorphCursor 主题"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "MorphCursor-\(model.settings.preset.rawValue).json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        do {
            try model.exportTheme(to: url)
        } catch {
            model.errorMessage = "无法保存主题文件。\n\n\(error.localizedDescription)"
        }
    }
}

private struct SectionHeading: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Warm.ink)
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(Warm.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SettingSlider: View {
    let title: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    let step: Double
    let valueText: String

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Warm.ink)
                .frame(width: 118, alignment: .leading)
            SteppedSlider(
                value: snappedValue,
                range: range,
                step: step
            )
            .frame(height: 20)
            Text(valueText)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Warm.muted)
                .frame(width: 68, alignment: .trailing)
        }
    }

    private var snappedValue: Binding<Double> {
        Binding(
            get: { value.wrappedValue },
            set: setSnapped
        )
    }

    private func setSnapped(_ rawValue: Double) {
        let clamped = min(max(rawValue, range.lowerBound), range.upperBound)
        let next: Double
        if step > 0 {
            let stepped = range.lowerBound
                + ((clamped - range.lowerBound) / step).rounded() * step
            next = (min(max(stepped, range.lowerBound), range.upperBound)
                * 1_000_000).rounded() / 1_000_000
        } else {
            next = clamped
        }
        guard abs(next - value.wrappedValue) > 0.000_000_1 else {
            return
        }
        value.wrappedValue = next
    }
}

private struct FinderZoomLabel: View {
    @ObservedObject var model: FinderPreviewModel

    var body: some View {
        Text("\(String(format: "%.1f", model.shownZoom))×")
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Warm.pineDeep)
    }
}

private final class SteppedNSSlider: NSSlider {
    var stepValue: Double = 1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        numberOfTickMarks = 0
        allowsTickMarkValuesOnly = false
        isContinuous = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123, 125:
            adjust(by: -stepValue)
        case 124, 126:
            adjust(by: stepValue)
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        adjust(by: stepValue)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        adjust(by: -stepValue)
        return true
    }

    private func adjust(by delta: Double) {
        let next = min(max(doubleValue + delta, minValue), maxValue)
        guard abs(next - doubleValue) > 0.000_000_1 else {
            return
        }
        doubleValue = next
        _ = sendAction(action, to: target)
    }
}

private struct SteppedSlider: NSViewRepresentable {
    let value: Binding<Double>
    let range: ClosedRange<Double>
    let step: Double

    final class Coordinator: NSObject {
        var value: Binding<Double>
        var step: Double

        init(value: Binding<Double>, step: Double) {
            self.value = value
            self.step = step
        }

        @objc func changed(_ sender: NSSlider) {
            let snapped: Double
            if step > 0 {
                let stepped = sender.minValue
                    + ((sender.doubleValue - sender.minValue) / step).rounded() * step
                snapped = (min(max(stepped, sender.minValue), sender.maxValue)
                    * 1_000_000).rounded() / 1_000_000
            } else {
                snapped = sender.doubleValue
            }
            if abs(snapped - value.wrappedValue) > 0.000_000_1 {
                value.wrappedValue = snapped
            }
            if abs(snapped - sender.doubleValue) > 0.000_000_1 {
                sender.doubleValue = snapped
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(value: value, step: step)
    }

    func makeNSView(context: Context) -> SteppedNSSlider {
        let slider = SteppedNSSlider(frame: .zero)
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.stepValue = step
        slider.altIncrementValue = step
        slider.trackFillColor = NSColor(Warm.pine)
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.changed(_:))
        slider.doubleValue = value.wrappedValue
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return slider
    }

    func updateNSView(_ nsView: SteppedNSSlider, context: Context) {
        context.coordinator.value = value
        context.coordinator.step = step
        nsView.minValue = range.lowerBound
        nsView.maxValue = range.upperBound
        nsView.stepValue = step
        nsView.altIncrementValue = step
        if abs(nsView.doubleValue - value.wrappedValue) > 0.000_000_1 {
            nsView.doubleValue = value.wrappedValue
        }
    }
}

private struct ToggleRow: View {
    let title: String
    let detail: String
    let isOn: Binding<Bool>

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Warm.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Warm.pine)
        }
        .padding(.vertical, 5)
    }
}

private struct PermissionStatusRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let tccGranted: Bool
    var checking = false
    let actionTitle: String
    let action: () -> Void

    private var statusText: String {
        if checking {
            return "正在检查…"
        }
        if granted {
            return "已授权"
        }
        return tccGranted ? "系统已开启 · 待重新确认" : "未授权"
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(checking ? Warm.muted : (granted ? Warm.pine : Warm.warning))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Warm.ink)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Warm.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(statusText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        checking
                            ? Warm.muted
                            : (granted ? Warm.pineDeep : Warm.warning)
                    )
                Button(actionTitle, action: action)
                    .buttonStyle(WarmSecondaryButtonStyle(compact: true))
            }
        }
    }
}

private final class HexColorFieldView: NSView {
    let textField = NSTextField()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor(
            calibratedRed: 1,
            green: 0.996,
            blue: 0.984,
            alpha: 1
        ).cgColor
        layer?.borderWidth = 1

        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textField.textColor = NSColor(
            calibratedRed: 0.161,
            green: 0.2,
            blue: 0.184,
            alpha: 1
        )
        textField.placeholderString = "#RRGGBB"
        textField.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textField)
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            textField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            textField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setValid(_ valid: Bool) {
        layer?.borderColor = (
            valid
                ? NSColor(calibratedRed: 0.886, green: 0.878, blue: 0.851, alpha: 1)
                : NSColor(calibratedRed: 0.72, green: 0.38, blue: 0.27, alpha: 1)
        ).cgColor
    }
}

private struct HexColorField: NSViewRepresentable {
    let hex: Binding<String>
    @Environment(\.isEnabled) private var isEnabled

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var binding: Binding<String>

        init(binding: Binding<String>) {
            self.binding = binding
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            commit(obj.object as? NSTextField)
        }

        @objc func commitAction(_ sender: NSTextField) {
            commit(sender)
            sender.window?.makeFirstResponder(nil)
        }

        private func commit(_ field: NSTextField?) {
            guard let field else {
                return
            }
            let normalized = field.stringValue
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            if CursorSettings.isHexColor(normalized) {
                binding.wrappedValue = normalized
                field.stringValue = normalized
            } else {
                field.stringValue = binding.wrappedValue
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(binding: hex)
    }

    func makeNSView(context: Context) -> HexColorFieldView {
        let view = HexColorFieldView(frame: .zero)
        view.textField.stringValue = hex.wrappedValue
        view.textField.delegate = context.coordinator
        view.textField.target = context.coordinator
        view.textField.action = #selector(Coordinator.commitAction(_:))
        view.textField.isEnabled = isEnabled
        view.setValid(CursorSettings.isHexColor(hex.wrappedValue))
        return view
    }

    func updateNSView(_ nsView: HexColorFieldView, context: Context) {
        context.coordinator.binding = hex
        nsView.textField.isEnabled = isEnabled
        if nsView.textField.currentEditor() == nil,
           nsView.textField.stringValue != hex.wrappedValue {
            nsView.textField.stringValue = hex.wrappedValue
        }
        nsView.setValid(CursorSettings.isHexColor(hex.wrappedValue))
    }
}

private struct ColorEditorRow: View {
    let title: String
    let hex: Binding<String>
    var enabled = true

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Warm.ink)
                .frame(width: 86, alignment: .leading)
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(hex: hex.wrappedValue) ?? .clear)
                .frame(width: 34, height: 34)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Warm.edge, lineWidth: 1)
                )
                .overlay(
                    Image(systemName: "eyedropper")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .shadow(radius: 1)
                )
            HexColorField(hex: hex)
                .frame(height: 34)
            ColorPicker(
                "",
                selection: Binding(
                    get: { Color(hex: hex.wrappedValue) ?? .white },
                    set: { newValue in
                        let color = NSColor(newValue)
                        if let converted = color.toHex(
                            preserveAlpha: hex.wrappedValue.count == 9
                        ) {
                            hex.wrappedValue = converted
                        }
                    }
                ),
                supportsOpacity: true
            )
            .labelsHidden()
            .frame(width: 38)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.56)
    }
}

private struct PlaygroundCell: View {
    let title: String
    let cursor: NSCursor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Warm.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(Warm.paper)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Warm.edge, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                cursor.set()
            } else {
                CursorPalette.resetToArrow()
            }
        }
    }
}
