# MorphCursor macOS v1.0.3

## v1.0.3

- **修复设置页左栏布局溢出** 将预览卡片的装饰背景移入独立 background 层，避免 360pt 固定宽度撑开 346pt 侧栏；交互试验场、按钮与文本框不再被左侧裁切。
- **适配 macOS 命名** 预设显示名由“Windows 经典”改为“经典箭头”；内部 `WindowsClassic` 与 `WindowsArrow` 保持不变，继续兼容 MorphCursor v7.3.4 主题。
- **UI 回归** 重新检查五类设置页、预设卡片、配色编辑器与底部操作栏。

## v1.0.2

- **修复多显示器退出后光标隐藏** 隐藏状态按活动显示器分别计数，正常退出与异常恢复对所有显示器逐一配对调用 `CGDisplayShowCursor`。
- **异常恢复 guard 覆盖多屏** 父进程异常退出时恢复子进程处理全部活动显示器，并验证光标可见性。
- **双屏回归** 本机双显示器实测正常退出、强制终止与更新重启后均恢复原生光标。

## v1.0.1

- **更新验证与安装链路** 抽取统一的下载、大小与 SHA-256 校验、解压、Bundle ID/版本与签名验证；新增 `--verify-update-download` 与 `--install-update` 自动化验证入口。
- **自检兼容自定义光标** `--self-test` 不再把未知/自定义系统光标视为失败，改为输出观测状态与指纹。
- **失败清理** 校验或解压失败时自动清理临时暂存目录。
- **线上验证** 已用本机从 v1.0.0 界面检查、下载、校验并安装 v1.0.1；失败路径回滚到原版本。

## v1.0.0

首个公开版本，基于 MorphCursor v7.3.4 的 MIT 源码以 Swift、AppKit、SwiftUI 与 CoreGraphics 原生重写。

- 四套可调预设：V 形指针、切角箭头、柔和圆点、经典箭头。
- 15 种指针状态（含未知）与连续语义变形；极简圆环 / 灵动手型链接样式。
- 主色、描边色、按键动效色；原色、反色、内外互换、黑底白边、白底黑边。
- 左/中/右键独立动效与共享回弹，回弹势能 0–4×，点击热点吸附。
- 30–240 Hz 上限、三档跟随手感、锚定甩动强度、回弹速度与形态过渡速度。
- 摇晃寻找指针：2–7× 放大、三档果冻弹性、星星、150 ms 收回、轻甩/快甩预览。
- 菜单栏、设置窗口、交互试验场、⌃⌥M 暂停、登录启动、全屏避让、多屏支持、性能诊断。
- schema v1 主题 JSON 导入/导出；检查并安装 GitHub 正式版更新，SHA-256 校验与失败回滚。
- 系统界面（Dock、菜单栏、Control Center、Spotlight、应用切换器）使用同主题指针。

## macOS 实现边界

macOS 没有 Win32 `SetSystemCursor`、UIAccess 或安全桌面的公开等价机制。本应用通过 `NSCursor.currentSystem` 图像指纹识别内置光标，用高层级透明覆盖层与 `CGDisplayHideCursor` 完成替换；未知自定义光标、锁屏/登录窗口、受保护视频与部分游戏会回退原生指针。Wait/Help/AppStarting 等无公开常量的状态在设置试验场和预览中完整可用，实时识别采用最佳努力策略。

## 安装

1. 下载 `MorphCursor-1.0.3-macos-arm64.zip` 并解压。
2. 将 `MorphCursor.app` 移到 `/Applications`。
3. 首次打开后，在菜单栏图标中选择“辅助功能与输入监控…”，按提示授权。
4. 使用 `⌃⌥M` 随时暂停或继续动画；退出菜单项会恢复原生指针。

## 签名与验证

本版本采用 ad-hoc 签名，未经过 Apple Developer ID 签名与公证。首次启动可能显示 Gatekeeper 提示。请核对 `SHA256SUMS.txt`，或使用公开源码在本地构建。

系统要求：Apple Silicon（ARM64），macOS 13 或更高版本。当前发布构建在本机 macOS 27.2.1 上验证。

MIT License · https://github.com/Libra-Jiang/MorphCursor-macOS
