# 架构说明

## 模块

```text
Sources/
  MorphCursorCore/       纯 Swift：设置、主题、物理、摇晃检测、星星、点击反馈
  MorphCursorRendering/  CoreGraphics：指针几何、语义变形、颜色、惯性、诊断
  MorphCursorMac/        AppKit / SwiftUI：覆盖层、系统服务、设置、托盘、更新
  MorphCursorUpdater/    独立更新辅助程序：等待旧进程退出、替换、回滚、重启
Tests/
  CoreTests/             可执行核心断言套件
  RenderingTests/        可执行渲染验收与 PNG 预览生成
```

## 运行数据流

```text
NSCursor.currentSystem 指纹 + CGEventSource 按钮状态
                    |
                    v
              CursorTracker
                    |
         CursorSnapshot（位置/形态/按键）
                    |
      ProtectedSurfaceDetector + FullscreenDetector + SessionState
                    |
          PointerFinder（摇晃） + SpringMotion（跟随）
                    |
                    v
        CursorSurface（CoreGraphics 离屏绘制）
                    |
                    v
  三缓冲 CVPixelBuffer / IOSurface（BGRA8，按屏幕缩放）
                    |
                    v
  CursorOverlayPanel（当前屏全屏透明、根层无 backing store）
                    |
                    v
        子 CALayer（仅移动/更新指针图层的 position 与 contents）
                    |
     SystemCursorController（多屏隐藏 / 恢复 + 恢复 guard）
```

## 坐标与刷新

- `NSEvent.mouseLocation` 使用 AppKit 全局坐标（左下原点）；全屏覆盖面板对应当前指针所在屏幕，指针子图层使用屏内局部坐标。
- 系统窗口、AX 与 `CGWindowList` 使用 Quartz 坐标（左上原点）；`ProtectedSurfaceDetector` 负责转换。
- `PointerFinder` 在 macOS 上以逻辑点作为 DIP，DPI 参数固定为 `1.0`。
- 主循环 `DispatchSourceTimer` 按 `min(设置刷新率, 当前屏幕最大帧率, 240)` 调度（最低 30 Hz）；`FramePacer` 目标为实际刷新率 + 1；静止 125 ms 后降为 16 ms 环境轮询。
- 指针子图层按 `max(200, 32 × ceil(cursorSize × finderZoom × 1.70))` 扩展，最高 anchor 1200 点，覆盖 7× 指针与星星；仅 anchor 或屏幕缩放变化时重建三缓冲池。
- `SessionStateDetector` 只缓存 250 ms 的会话标志，安全输入标志每次直接读取；系统表面探测在串行后台队列节流至 150 ms，全屏检测为 350 ms；系统光标指纹最高 20 Hz。

## 光标隐藏与恢复

1. `SystemCursorController` 对所有活动显示器调用 `CGDisplayHideCursor`，记录成功次数；可选设置 `SetsCursorInBackground` 允许后台应用隐藏光标。
2. 隐藏状态切换时确认隐藏，运行期间最多每 500 ms 低频率重新确认；不再逐帧触发 SkyLight 查询。
3. 暂停、未知光标、系统界面关闭备用、全屏关闭备用、安全输入、锁屏、休眠、退出时恢复。
4. `CursorRecoveryGuard` 是同一可执行文件的 `--cursor-guard` 子进程。正常退出先 `restore()` 再写取消文件；主进程异常退出时 guard 检测父 PID 消失并调用 `CGDisplayShowCursor`。
5. 恢复顺序与隐藏计数严格配对，避免残留隐藏。

## 系统界面与全屏

- `ProtectedSurfaceDetector` 枚举屏幕上窗口，识别 Dock、SystemUIServer / 菜单栏、Control Center、Notification Center、Spotlight、应用切换器、Mission Control、截图与锁屏。截图界面不是遮挡表面：覆盖层继续显示，并以 `sharingType = .none` 避免进入截图。SnowShot / SnowShot Mini 的高层截图层使用共享策略识别；已知选区移动光标指纹解析为四向移动状态，其余未知截图光标回退主题箭头，并在全屏静态帧重置时沿用解析后的状态。
- Dock 等系统界面可能强制揭示原生光标；当检测到原生光标已可见时，覆盖层暂时退出，只保留原生指针，并在原生隐藏稳定后恢复，避免覆盖层与原生光标叠加。
- 覆盖层通过 `SharedCursorSnapshotProvider` 输出当前主题指针的静态 RGBA 快照与热点。SnowShot 可在原生光标被隐藏时读取该快照，供其截图指针显示功能使用。
- 系统界面且启用「系统界面使用备用指针」时继续由覆盖层绘制主题指针；关闭「备用指针保留弹性和按键动效」则强制静态帧。
- `FullscreenDetector` 检查前台非系统应用是否存在覆盖某块显示器 ≥99.5% 的窗口；启用全屏避让时进入静态主题指针。Finder 默认全屏阻塞，可由独立的 `finderInFullscreen` 开关覆盖静态避让；保护界面仍始终阻止 Finder。
- `SessionStateDetector` 使用缓存的 `CGSessionCopyCurrentDictionary` 会话标志与实时 `IsSecureEventInputEnabled` 判断锁屏 / 安全输入。
- 有 Input Monitoring 权限时使用只读键盘事件 tap；未授权时常态不轮询键盘，寻找指针激活期间才切换为完整键位轮询。

## 配置

- `~/Library/Application Support/MorphCursor/settings.json`
- `~/Library/Application Support/MorphCursor/preset-profiles.json`
- `~/Library/Application Support/MorphCursor/auto-update.enabled`
- 日志：`~/Library/Logs/MorphCursor/morphcursor.log`、`updater.log`

写入使用临时文件原子替换；设置变更 180 ms 去抖保存，退出时强制落盘。

## 更新

1. 请求本项目 `releases/latest`，校验标签、正式版标记、资产名、大小、GitHub SHA-256 digest 与固定下载地址。
2. 下载后再次校验大小与哈希，在私有临时目录用 `ditto` 解压。
3. 验证 Bundle ID、版本和 `codesign --verify --deep --strict`。
4. 启动 `Contents/Helpers/MorphCursorUpdater` 并退出主进程。
5. 辅助程序等待父 PID 退出，将旧 `.app` 移到 `.previous.bak`，复制新包、再次验证版本后 `open -na`；任一步失败则回滚。
6. 新进程通过 `--updated-from` 打开设置并显示离线发布说明。

## 渲染测试

`RenderingTests` 直接调用 `CursorSurface` 生成 PNG，断言像素存在、尺寸、颜色差异与动画阶段，输出至 `dist/previews/`。该测试不依赖屏幕录制或交互会话，可在 GitHub macOS runner 上运行。
