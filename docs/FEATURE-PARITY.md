# MorphCursor v7.3.4 功能对齐表

基线：`WinterKk2/MorphCursor` v7.3.4，提交 `dd0191e04771054b679ac56a312c10fbdd559650`。

状态说明：

- **已对齐**：算法、默认值、界面入口或可观察行为按上游移植。
- **平台映射**：保留功能目标，但使用 macOS 原生机制实现。
- **受平台限制**：macOS 无对应公开接口，采用明确回退并保留可用体验。

## 视觉与运动

| 上游能力 | 状态 | macOS 实现与证据 |
| --- | --- | --- |
| 四套预设及每套独立参数 | 已对齐 | `PresetCatalog`、`PresetProfiles`；`CoreTests` 预设与恢复测试 |
| 15 种指针状态与手型链接 | 已对齐 | `CursorSurface` 全部状态；`RenderingTests` 15 状态 + Hand |
| 语义连续变形与可中断折返 | 已对齐 | 12 组语义过渡；`RenderingTests` 中途帧与折返测试 |
| 主色、描边、按键动效色 | 已对齐 | `CursorColors`、`RenderColor`；支持 `#RRGGBB` / `#AARRGGBB` |
| 反色、交换、黑底白边、白底黑边 | 已对齐 | `CursorColors.transform`；渲染测试覆盖五种模式与 Alpha |
| 左/中/右键独立动效与共享释放 | 已对齐 | `ClickFeedback`；26 项核心测试含全部按键组合 |
| 回弹势能 0–4× 与点击吸附 | 已对齐 | `ClickFeedback`、`SpringMotion.snapToward` |
| 锚定甩动 0–5×、等面积径向拉伸 | 已对齐 | `VisualInertia`；核心与渲染数值/形状测试 |
| 30–240 Hz 上限与三档跟随 | 已对齐 | `FramePacer`、`FollowProfile`；macOS 定时器 + 节流 |
| 形态过渡速度、回弹速度、尺寸、描边 | 已对齐 | 设置页与 `CursorSettings.normalize` |
| 诊断叠层 | 已对齐 | 帧率、更新耗时、状态与预设；字体以 Helvetica Neue 替代 Segoe UI |

> 上游预设 `WindowsClassic` / 基础形态 `WindowsArrow` 在 macOS 界面中显示为「经典箭头」，内部 ID 保持不变以兼容 v7.3.4 主题 JSON。

## 寻找指针

| 上游能力 | 状态 | macOS 实现与证据 |
| --- | --- | --- |
| 快速左右/上下折返触发 | 已对齐 | `PointerFinder.detect`；拒绝画圈、单次扫动、抖动 |
| 速度线性放大至 2–7× | 已对齐 | `PointerFinder.zoomAtSpeed`；线性缩放测试 |
| 三档果冻弹性与形变 | 已对齐 | `JellyMotion`、`JellyPose`；形状与回弹测试 |
| 持续晃动冒星星 | 已对齐 | `FinderStars`；发射时序、寿命、透明度测试 |
| 停止回弹与 150 ms 点击/按键收回 | 已对齐 | `PointerFinder.retract`；点击收回测试 |
| 轻甩/快甩预览与点击打断 | 已对齐 | 设置页 `FinderPreviewView` 复用同一检测与渲染代码 |
| 全屏、拖动不触发 | 已对齐 + macOS 选项 | 上游默认全屏阻塞；macOS 新增默认关闭的「全屏时也允许摇晃寻找」独立开关 |

## 桌面与系统

| 上游能力 | 状态 | macOS 实现与说明 |
| --- | --- | --- |
| 点击穿透覆盖层 | 已对齐 | `NSPanel` 忽略鼠标事件，层级 `CGShieldingWindowLevel()+1` |
| 隐藏 / 恢复原生指针 | 平台映射 | `CGDisplayHideCursor/ShowCursor` 多屏平衡 + 可选 `SetsCursorInBackground` SPI |
| 异常退出恢复 | 平台映射 | `--cursor-guard` 子进程监控父 PID；正常退出先恢复再取消 guard |
| ⌃⌥M 暂停 / 继续 | 平台映射 | Carbon `RegisterEventHotKey`；无需辅助功能权限 |
| 托盘菜单与设置窗口 | 已对齐 | `NSStatusItem` 菜单、五页 SwiftUI 设置与实时预览 |
| 单实例唤醒 | 已对齐 | `flock` + `DistributedNotificationCenter` |
| 登录时自动启动 | 平台映射 | `SMAppService.mainApp`，需要用户批准时打开登录项设置 |
| 全屏游戏/视频避让 | 平台映射 | 前台窗口覆盖整屏检测；静态主题指针 |
| 系统界面备用指针 | 平台映射 | 检测 Dock、菜单栏、Control Center、通知中心、Spotlight、任务切换器、Mission Control |
| 系统界面动画与摇晃寻找 | 平台映射 | 覆盖层可跨系统表面继续绘制；可独立关闭动画 |
| 未知/自定义光标避让 | 平台映射 | `NSCursor.currentSystem` 指纹未知时恢复原生指针 |
| 安全桌面 / UAC | 平台映射 | 锁屏、非控制台会话、Secure Event Input 时恢复原生指针 |
| 高权限窗口（UIPI） | 不适用 | macOS 无 UIPI；安全输入场景按原生回退 |
| UIAccess 辅助组件与自签证书 | 不适用 | macOS 无等价需求；不安装组件、不写受信任根证书、不需管理员权限 |
| 输入法候选框专项识别 | 平台映射 | 系统输入法由系统层绘制；覆盖层在可用层级显示，安全输入时回退 |
| Windows 注册表指针替换与备份 | 不适用 | macOS 不替换系统指针资源；使用覆盖层与隐藏计数 |

## 配置、主题与更新

| 上游能力 | 状态 | macOS 实现与证据 |
| --- | --- | --- |
| `settings.json` 与旧配置迁移 | 已对齐 | `SettingsStore` 读取旧字段并补默认值；`~/Library/Application Support/MorphCursor/` |
| 每预设独立 `preset-profiles.json` | 已对齐 | 枚举名键 JSON，与上游兼容 |
| schema v1 主题导入/导出 | 已对齐 | `CursorThemeCodec`；大小写不敏感、旧 ID 兼容、错误类型测试 |
| 检查 GitHub 正式版 | 平台映射 | 检查本项目 `Libra-Jiang/MorphCursor-macOS` 的 `.zip` |
| SHA-256、大小、来源白名单校验 | 已对齐 | GitHub digest + 固定资产 URL + 下载主机白名单 |
| 原地更新、备份与失败回滚 | 平台映射 | `MorphCursorUpdater` 辅助程序原子替换 `.app`，保留 `.previous.bak` |
| 更新后显示本版变化 | 已对齐 | `--updated-from` 触发离线发布说明窗口 |
| 每日自动检查 | 已对齐 | 启动 15 秒后与每 24 小时；默认关闭，导入主题不会开启 |

## 已知限制

- `NSCursor.currentSystem` 已弃用；本机 macOS 27.2.1 上可用，未来系统若移除将退回 AX / 原生光标策略。
- Wait、AppStarting、Help、UpArrow 及部分自定义缩放没有稳定公开的 `NSCursor` 常量，实时分类可能回退原生；渲染、预览和试验场功能完整。
- 覆盖层无法显示在锁屏/登录窗口、系统安全提示或受保护视频/游戏中；这些场景按设计回退原生。
- 无 Developer ID 时只能 ad-hoc 签名；公开下载可能出现 Gatekeeper 提示，更新后 TCC 权限可能重置。
- 当前发布包仅 ARM64；源码可按需增加 x86_64 构建。
