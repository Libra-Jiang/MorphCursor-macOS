# MorphCursor for macOS

> 这是原生静态指针实验分支。用 `--hybrid` 启用，默认行为不变。[效果图、限制和复验步骤](docs/HYBRID-CURSOR.md)

[![CI](https://github.com/Libra-Jiang/MorphCursor-macOS/actions/workflows/ci.yml/badge.svg)](https://github.com/Libra-Jiang/MorphCursor-macOS/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Libra-Jiang/MorphCursor-macOS)](https://github.com/Libra-Jiang/MorphCursor-macOS/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-416458.svg)](LICENSE)

MorphCursor for macOS 是 [WinterKk2/MorphCursor v7.3.4](https://github.com/WinterKk2/MorphCursor/releases/tag/v7.3.4) 的原生 Swift / AppKit / CoreGraphics 移植版。它保留上游的四套预设、连续形变动画、独立按键反馈、物理惯性、摇晃寻找指针、主题 JSON 与完整设置体验，并把 Windows 专属系统集成替换为 macOS 原生实现。

> 当前发布面向 Apple Silicon（ARM64）与 macOS 13+，已在 macOS 27.2.1 实机验证。发布包采用 ad-hoc 签名，未经过 Developer ID 签名与 Apple 公证。

![MorphCursor 四套预设](docs/assets/presets.png)

## 功能

- **四套可调预设**：V 形指针（`VibeMinimal`）、切角箭头（`NeonTrail`）、柔和圆点（`SoftDot`）、经典箭头（界面名称；内部 ID `WindowsClassic` 沿用上游以兼容 v7.3.4 主题）。每套分别保存尺寸、配色、描边、链接样式和运动参数。
- **15 种指针形态**：箭头、链接圆环 / 手型、文本、准星、等待、后台启动、禁止、移动、水平 / 垂直 / 双向缩放、向上、帮助，并支持连续语义变形。
- **独立按键动效**：左 / 中 / 右键可分别绑定 `Primary`、`Squeeze`、`Secondary` 或 `None`；共享动作在最后一个按键松开后回弹；回弹势能 0–4×，点击热点吸附。
- **指针配色**：主色、描边色、按键动效色；支持原色、RGB 反色、内外互换、黑底白边、白底黑边，以及 `#AARRGGBB` Alpha 通道。
- **运动系统**：30–240 Hz 上限、柔和 / 均衡 / 灵敏三档跟随、锚定甩动 0–5×、回弹速度、形态过渡速度与锚定 / 径向等面积拉伸。
- **寻找指针**：快速左右或上下折返触发，2–7× 放大、三档果冻弹性、持续晃动星星、点击或按键约 150 ms 收回；单次扫动、画圈与拖动不会触发。全屏默认不触发，可独立开启“全屏时也允许摇晃寻找”。
- **macOS 集成**：点击穿透全屏透明覆盖层、三缓冲 IOSurface 图层、多屏定位、隐藏 / 恢复原生光标、⌃⌥M 暂停、菜单栏、登录启动、全屏避让、系统界面主题指针、性能诊断、单实例与异常恢复子进程。
- **主题与更新**：兼容上游 schema v1 主题 JSON；支持检查 GitHub 正式版、SHA-256 校验、原地更新、失败回滚，以及更新后离线显示本版变化。

![MorphCursor 设置界面](docs/assets/settings-appearance.png)

## 系统要求

- Apple Silicon Mac（ARM64）。
- macOS 13 Ventura 或更高版本。
- 建议将 `MorphCursor.app` 放在稳定的 `/Applications` 路径。

## 安装

1. 从 [Releases](https://github.com/Libra-Jiang/MorphCursor-macOS/releases/latest) 下载 `MorphCursor-<版本>-macos-arm64.zip` 与 `SHA256SUMS.txt`。
2. 校验压缩包：

   ```sh
   shasum -a 256 -c SHA256SUMS.txt
   ```

3. 解压后把 `MorphCursor.app` 拖入 `/Applications`，再打开。
4. 在 **系统设置 → 隐私与安全性** 中按需允许 **辅助功能** 与 **输入监控**。设置窗口的「系统设置」页会显示当前授权状态。

发布包未使用 Developer ID 签名或 Apple 公证，首次启动可能出现 Gatekeeper 提示。也可以直接使用公开源码本地构建。

macOS 27 的辅助功能页名为「设备控制和数据访问」。若系统设置中 MorphCursor 开关已开启，但应用显示「系统已开启 · 待重新确认」，这是 ad-hoc 签名更新后系统仍保留旧代码要求的常见状态；仅重启应用无效。请分别关闭再开启两个开关（需触控 ID/密码），或用列表左下角“−”移除后重新添加当前 MorphCursor；输入监控页未列出应用时，用“+”添加并开启。

## 权限与隐私

| 权限 | 用途 | 未授权时 |
| --- | --- | --- |
| 辅助功能 | AX 命中测试；可选的光标形态推断 | 基础覆盖层、预设、设置与菜单栏仍可用 |
| 输入监控 | 立即响应任意按键，结束「寻找指针」动画 | 可回退轮询；按键打断可能延迟 |
| 无管理员权限 | 不安装辅助组件、不添加根证书 | 全部功能均不需要管理员权限 |

应用不记录按键内容、输入文本、窗口标题或屏幕画面；网络访问仅用于用户主动检查更新或已开启的每日更新检查。

## 使用

- 启动后打开设置窗口；关闭设置后应用继续在菜单栏运行。
- **⌃⌥M**：暂停 / 继续动态指针。暂停时恢复原生指针。
- 菜单栏可切换预设、链接样式、系统界面备用指针、全屏避让与诊断，也可检查更新或退出。
- 设置左侧的实时预览可重播左 / 中 / 右键动效；「交互试验场」可体验链接、禁止、缩放、准星、帮助与文本指针。
- 设置右侧包含「指针外观 / 按键动效 / 运动手感 / 寻找指针 / 系统设置」五页。
- 完整说明见 [macOS 平台差异](docs/MACOS-LIMITATIONS.md) 与 [v7.3.4 功能对齐表](docs/FEATURE-PARITY.md)。

![MorphCursor 指针形态](docs/assets/states.png)

## 主题文件

主题格式与上游 v7.3.4 保持一致，使用 `schemaVersion: 1`、camelCase 字段，并兼容旧 `NeonTrail` ID 与 `#AARRGGBB` 颜色：

```json
{
  "schemaVersion": 1,
  "name": "Chevron with hand",
  "settings": {
    "preset": "VibeMinimal",
    "baseStyle": "Chevron",
    "linkStyle": "Hand"
  }
}
```

设置页底部可导入或导出主题；导入时只保留当前登录启动设置，不会开启自动安装更新。

## 构建

项目只使用 Swift Package Manager 与系统框架，无第三方依赖：

```sh
swift run -c release CoreTests
swift run -c release RenderingTests
swift build -c release
./scripts/build-app.sh
bash scripts/package-release.sh
```

本机安装：

```sh
ditto "dist/MorphCursor.app" "/Applications/MorphCursor.app"
open "/Applications/MorphCursor.app"
```

`scripts/build-app.sh` 会运行核心、渲染与 macOS 窗口路由测试（测试使用 Swift 6 和 Swift Testing）、生成图标、组装 `.app`、嵌入更新辅助程序并进行 ad-hoc 签名。

## 诊断与验证

```sh
"/Applications/MorphCursor.app/Contents/MacOS/MorphCursor" --diagnostics
"/Applications/MorphCursor.app/Contents/MacOS/MorphCursor" --self-test
"/Applications/MorphCursor.app/Contents/MacOS/MorphCursor" --start-minimized
```

- `--diagnostics` 输出系统、权限、当前光标分类、全屏 / 系统界面检测与配置路径，不修改设置。
- `--self-test` 验证更新解析、URL 白名单、配置与当前光标分类。
- `CoreTests` 覆盖 28 组核心断言；`RenderingTests` 覆盖四预设、全部状态、按压回弹、语义过渡、配色、摇晃寻找、星星、惯性与共享光标快照，并生成 PNG 到 `dist/previews/`。

更完整的测试矩阵见 [测试计划](docs/TEST_PLAN.md)。

## macOS 平台差异

macOS 没有 Windows 的 `SetSystemCursor`、UIAccess、注册表系统指针方案或安全桌面公开接口。本项目的处理方式：

- 通过 `NSCursor.currentSystem` 的图像指纹识别内置光标，用高层级透明覆盖层绘制主题指针，并用 `CGDisplayHideCursor` / `CGDisplayShowCursor` 隐藏与恢复原生光标。
- 程序坞和调度中心默认优先使用主题指针。若 macOS 持续显示系统箭头，MorphCursor 暂时撤下图层，避免双指针。关闭“隐藏 macOS 原生指针”仅显示系统指针。
- 未知或自定义光标、安全输入、锁屏 / 登录界面回退原生指针。
- Wait / AppStarting / Help / Up / 自定义对角缩放等无稳定公开常量的状态在预览与试验场中完整可用，实时识别采用公开光标与系统表面检测的最佳努力策略。
- 全屏检测使用前台应用窗口覆盖整屏的启发式；隐藏菜单栏的非全屏窗口可能被判定为全屏。
- 刷新率设置是上限，实际帧率受显示器刷新与系统合成限制。
- SnowShot 选区、贴图和工具栏按命中窗口处理。屏幕上的主题指针和最终导出的指针分别由两个应用决定。`sharingType = .none` 无法保证 ScreenCaptureKit 排除覆盖层，SnowShot 1.9.9 未内置主题快照读取。详见 [兼容性排查](docs/CURSOR-INTEROP.md)。

这些差异不涉及上游核心视觉、物理、主题和交互功能的删减，详见 [功能对齐表](docs/FEATURE-PARITY.md)。

## 更新

「系统设置」和菜单栏可检查 `Libra-Jiang/MorphCursor-macOS` 的最新正式版。更新器只接受 `v主.次.修订` 标签、`MorphCursor-<版本>-macos-arm64.zip`、GitHub 提供的 SHA-256 digest 与固定仓库地址；下载后验证大小、哈希、Bundle ID、版本与签名，再由独立辅助程序在旧进程退出后替换应用并保留 `MorphCursor.app.previous.bak`。失败时自动回滚并重新打开旧版本。

ad-hoc 签名的应用更新后可能需要重新授予辅助功能 / 输入监控权限。

## 来源与许可

本项目基于 [WinterKk2/MorphCursor v7.3.4](https://github.com/WinterKk2/MorphCursor/tree/v7.3.4)（提交 `dd0191e04771054b679ac56a312c10fbdd559650`）的 MIT 源码移植。上游版权与许可文本保留在 [LICENSE](LICENSE)，来源说明见 [NOTICE](NOTICE)。

上游与 macOS 移植版均采用 MIT License。
