# macOS 光标冲突排查

## 版本和证据

2026-12-29 核对本机 MorphCursor 1.0.10（build 11）、[GitHub 上的 v1.0.9](https://github.com/Libra-Jiang/MorphCursor-macOS/tree/c3f595a797646ab7232af67969a119b632604bae)、[SnowShot 分支](https://github.com/Libra-Jiang/snow-apps/tree/57cc411fcfb67ea815e4be03ac1b4b919809c401)和与安装版本匹配的 [SnowShot 1.9.9 源码](https://github.com/mg-chao/snow-apps/tree/bbf66653ddb71392b4af8788e684ef336acd1d98)。1.0.11 包含以下应用侧修复。下文的测试使用模拟事件和离线渲染，没有操纵系统指针。

在 14.78 秒的调度中心录屏中，按 120 Hz 对固定区域的原生黑箭头比对，约 0.98–3.54、4.51–5.83、6.51–10.05、10.54–11.66 秒可见。多次切换时箭头热点几乎未动。此后指针移离观察区域。视频可以证明原生箭头重现，但无法凭空白帧判断现场是否还有主题图层，也不能反推出每帧系统 API 的返回值。

## 为什么会切回原生

MorphCursor 从系统指针图像识别形态，用透明、穿透鼠标事件的 `NSPanel` 和 `CALayer` 绘制主题帧。窗口的 [stationary](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/stationary) 属性控制调度中心中的窗口位置，不控制系统箭头。系统箭头即使在窗口层级很高时仍可显示。

[NSCursor.current](https://developer.apple.com/documentation/appkit/nscursor/current) 对应应用自身的指针栈。公开的 [Quartz 光标接口](https://developer.apple.com/documentation/coregraphics/quartz-display-services) 提供隐藏、恢复和定位，没有面向所有应用、Dock 和调度中心持久替换系统指针资源的公开接口。[隐藏](https://developer.apple.com/documentation/coregraphics/cgdisplayhidecursor%28_%3A%29)和[恢复](https://developer.apple.com/documentation/coregraphics/cgdisplayshowcursor%28_%3A%29)要求计数配对，显示器参数不起作用，且多数场景要求前台应用。现有后台控制依赖未公开的 `SetsCursorInBackground`，可见性探针 `CGCursorIsVisible` 已弃用。主题图层、系统箭头和录屏成片必须分别验证。

私有的系统图像注册可能改变多应用共用的缓存，即使测试进程退出也可能残留。当前方案不触碰全局图像注册，不替换为透明系统资源。即便替换一张静态箭头，也不能覆盖由各应用实时设置的自定义光标和全部动画帧。

## 源码复核

| 场景 | 旧路径与影响 | 1.0.11 处理和剩余限制 |
|---|---|---|
| Dock、调度中心、切换空间 | 发现原生可见后先撤下主题 350 ms。再隐藏成功也会等 60 ms 才显示主题。静止时可能提前返回，留下双指针。 | 静止时检查原生可见性，短暂重现优先同帧接管。持续重现时退回单个原生，限制重试，切换表面可立即重试。无法保证系统持续允许隐藏。 |
| 其他应用的未知光标、关闭备用指针 | 已恢复原生后，静止 125 ms 的分支却再次隐藏它，可能两边都空。 | 移除空闲隐藏，普通未知光标让给应用，关闭隐藏选项只保留系统指针。 |
| 多屏、锁屏、休眠、登录、安全输入与崩溃 | 逐屏和重复隐藏使恢复次数累加，恢复事件可先于有效帧，安全输入未撤销快照。 | 仅持有一次成功隐藏，挂起状态分别解除，准备好帧后再接管。异常恢复程序只在有标记且探针确认隐藏时尝试一次。仍需真实多屏、休眠、崩溃回归。 |
| 截图、贴图、OCR、工具栏、编辑、录屏区与全局画布 | 选区、贴图、录屏、桌面工具栏分别位于不同层级。贴图关闭置顶后可回到普通层。拖动手型及 Qt 位图可能是未知状态。 | 按命中窗口解析，已知移动、文本、链接和缩放优先。未知贴图用移动，录屏与画布用准星，其余用箭头。取色器、序号和笔刷尺寸等自定义位图仍会失去细节。 |
| 点击穿透和多窗口遮挡 | 仅凭所属应用或全局截图层容易影响其他屏幕和下层窗口。旧同步查询可能阻塞渲染线程。 | 先查所在显示器、窗口边界和遮挡顺序。仅对 SnowShot 候选在后台检查辅助功能归属。无权限或超时时不能可靠辨认透明区域，同一 PID 下的重叠窗口也有歧义。 |
| 快捷键、滚动和鼠标手势 | 两应用的全局事件监听可同时运行。SnowShot 配置手势后可能消耗事件。 | 已核对的热键没有直接重合。没有证据表明事件监听是录屏中原生箭头出现的原因。 |

代码入口为 [帧循环](../Sources/MorphCursorMac/OverlayController.swift)、[隐藏和恢复](../Sources/MorphCursorCore/CursorHandoff.swift)、[窗口归属](../Sources/MorphCursorMac/Services/ProtectedSurfaceDetector.swift)和 [SnowShot 贴图手型](https://github.com/mg-chao/snow-apps/blob/bbf66653ddb71392b4af8788e684ef336acd1d98/snow_shot/src/presentation/pinned/screenshotpinnedinteraction.cpp#L626)。[SnowShot 的协调器](https://github.com/mg-chao/snow-apps/blob/bbf66653ddb71392b4af8788e684ef336acd1d98/snow_shot/src/platform/macos/windowcursorcoordinator.mm#L91)会重发 Qt 光标更新。此行为会改变形态，不能单凭这段代码认定它执行了系统显示操作。

## 早期问题复核

| 问题 | 已核对的实现 | 剩余边界 |
|---|---|---|
| 设置布局与命名 | 预览装饰在背景层，第四个预设显示为“经典箭头”。内部 WindowsClassic 仍用于主题文件兼容。 | 本次未操纵设置窗口，未重测所有窗口尺寸。 |
| 超链接手型 | 系统 pointingHand 映射为 Link，可显示灵动手型。拖动用的 openHand / closedHand 单独映射为 Move。 | 如果应用仍提供箭头，或提供无法识别的位图，不能仅凭链接文本转换成手型。 |
| 全屏寻找 | 主开关与全屏开关分别判断。全屏寻找默认关闭，和系统界面的主题指针选项独立。 | 是否全屏取决于前台窗口覆盖率，SnowShot 被单独排除。 |
| 切页与移动卡顿 | 五页常驻、连续滑杆关闭原生刻度。1.0.11移除了每次原生重现时在渲染线程同步查窗口和 AX 的路径。 | 仍有每 350 ms 一次的前台全屏检查和最多 20 Hz 的指纹识别。未做本轮现场性能采样，不能据此断言无卡顿。 |
| 权限 | 两个入口分别使用 Privacy_Accessibility 和 Privacy_ListenEvent，系统授权记录与进程实际信任分开探测。 | ad-hoc 签名每次构建可能变化。命令行单独运行诊断不能证明菜单栏进程已获信任。 |

## 原版 SnowShot 的成片路径

1. [普通截图、快速截图及重新捕获](https://github.com/mg-chao/snow-apps/blob/bbf66653ddb71392b4af8788e684ef336acd1d98/snow-crates/crates/snow-capture/src/cursor_snapshot.rs#L42)采样系统指针。若原生已经隐藏，可能没有可供反引号切换的图像。原生可见时获得的是系统位图。旧分支的本地读取补丁没有进入当前安装包。
2. [直接录屏](https://github.com/mg-chao/snow-apps/blob/bbf66653ddb71392b4af8788e684ef336acd1d98/snow-crates/crates/snow-recording-runtime/src/macos/direct.rs#L33)依赖 ScreenCaptureKit，单独合成与高亮另走[鼠标位置](https://github.com/mg-chao/snow-apps/blob/bbf66653ddb71392b4af8788e684ef336acd1d98/snow-crates/crates/snow-recording-runtime/src/mouse_position.rs#L265)和[特效采样](https://github.com/mg-chao/snow-apps/blob/bbf66653ddb71392b4af8788e684ef336acd1d98/snow-crates/crates/snow-recording-runtime/src/macos_effects.rs#L463)。只改静态截图无法修复录屏。
3. Apple 将 [sharingType.none](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none) 标为不再使用。覆盖层因捕获方式不同可能被录入底图。要精确控制成片，需要在 SnowShot 的显示器捕获过滤器中明确排除主题覆盖窗口，保留可正常截取的设置窗口。开启显示指针时，在一个合成路径使用有效主题图像和热点，关闭时不合成。需要另验裁切、缩放、滚动截图和实时贴图。
4. 只读诊断中的 `cursorState` 是系统指纹分类，`preferredCursor` 是当前设置和窗口推导的期望形态，`nativeCursorVisible` 是探针结果。独立诊断进程不能证明在运行的应用实际提交了哪一帧，也不能替代现场验收。
