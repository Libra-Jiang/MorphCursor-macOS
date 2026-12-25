# macOS 平台差异与限制

本移植版以 MorphCursor v7.3.4 的功能与体验为基线，但 macOS 的公开系统能力与 Windows 不同。以下差异是平台边界，不是视觉或交互功能的删减。

## 光标识别

- macOS 不公开 `GetCursorInfo` 等价 API。项目通过已弃用的 `NSCursor.currentSystem` 获取当前系统光标，并对规范化 RGBA 像素与尺寸计算 SHA-256 指纹。
- Arrow、Link、Text、Crosshair、Forbidden、Move、水平/垂直/对角缩放与部分拖动光标可识别。
- Wait、AppStarting、Help、UpArrow 及部分第三方自定义光标没有稳定公开常量；未知指纹会恢复原生指针，避免覆盖设计软件画笔、放大镜等工具。
- 上述状态仍可在设置预览、交互试验场和 `RenderingTests` 中完整渲染。
- 若未来 macOS 移除 `currentSystem`，应用将退回原生光标与安全输入策略。

## 系统指针与覆盖层

- macOS 不允许后台应用像 Windows `SetSystemCursor` 那样永久替换系统指针资源。
- 本项目使用 `CGDisplayHideCursor` 隐藏原生指针，并以 `CGShieldingWindowLevel()+1` 的透明点击穿透面板绘制主题指针；后台隐藏依赖当前 macOS 可用的 `SetsCursorInBackground` SkyLight 连接属性。
- 锁屏、登录窗口、系统安全提示、DRM 视频与部分全屏游戏位于独立安全会话或受保护合成层，应用会恢复原生指针或保持静态主题。
- 单窗口录屏通常不包含覆盖层；全屏录屏会包含。
- 屏幕录制权限不是必需项，应用不读取屏幕画面。

## 权限

- **辅助功能**用于 AX 命中测试和全局键盘监听，未授权时基础覆盖层与设置仍工作。
- **输入监控**用于立即响应任意按键结束寻找指针；未授权时可回退轮询，但响应可能延迟。
- 首次授权或更新 ad-hoc 签名后，TCC 可能要求重新授权。将应用放在稳定 `/Applications` 路径可减少路径变化导致的授权重置。

## 系统界面

- 对应的 macOS 系统表面包括 Dock、菜单栏、Control Center、通知中心、Spotlight、应用切换器、Mission Control 与截图界面。
- 覆盖层可以跨桌面空间和多数系统界面显示；部分系统浮层由独立进程或安全合成器绘制，可能无法覆盖。
- 输入法候选框由输入法进程绘制，无法像 Windows 那样通过窗口类精确替换；安全输入场景会主动让出。
- Windows UIAccess 辅助组件、自签代码签名证书与受信任根证书安装没有 macOS 等价需求，本项目不安装这些内容。

## 全屏

- 全屏检测基于前台非系统应用窗口覆盖显示器 ≥99.5% 的启发式。
- 自动隐藏菜单栏或无边界的非全屏窗口可能被误判为全屏；可在设置中关闭「全屏游戏与视频时自动避让」。

## 刷新率

- 设置范围 30–240 Hz 是重绘上限；实际帧率由显示器刷新、系统合成、电源状态和主线程负载决定。

## 签名与更新

- 本机没有 Developer ID 证书，发布包为 ad-hoc 签名，未公证；首次运行可能出现 Gatekeeper 提示。
- 自动更新只接受本项目 GitHub 正式版，校验 GitHub digest、大小、Bundle ID、版本与签名；更新辅助程序在失败时回滚。
- 更新后签名身份或应用路径变化可能重置 TCC 权限。
