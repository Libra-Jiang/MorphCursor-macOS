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
     SystemCursorController（全局一次隐藏 / 恢复 + 恢复 guard）
```

## 坐标与刷新

- `NSEvent.mouseLocation` 使用 AppKit 全局坐标（左下原点）；全屏覆盖面板对应当前指针所在屏幕，指针子图层使用屏内局部坐标。
- 系统窗口、AX 与 `CGWindowList` 使用 Quartz 坐标（左上原点）；`ProtectedSurfaceDetector` 负责转换。
- `PointerFinder` 在 macOS 上以逻辑点作为 DIP，DPI 参数固定为 `1.0`。
- 主循环 `DispatchSourceTimer` 按 `min(设置刷新率, 当前屏幕最大帧率, 240)` 调度（最低 30 Hz）；`FramePacer` 目标为实际刷新率 + 1；静止 125 ms 后降为 16 ms 环境轮询。
- 指针子图层按 `max(200, 32 × ceil(cursorSize × finderZoom × 1.70))` 扩展，最高 anchor 1200 点，覆盖 7× 指针与星星；仅 anchor 或屏幕缩放变化时重建三缓冲池。
- `SessionStateDetector` 只缓存 250 ms 的会话标志，安全输入标志每次直接读取；系统表面探测在串行后台队列节流至 150 ms，全屏检测为 350 ms；系统光标指纹最高 20 Hz。

## 光标隐藏与恢复

1. 在活动空间渲染出可用帧后，`CursorHandoff` 尝试取得一次原生隐藏。Quartz 忽略显示器参数。控制器仅在持有隐藏时启用后台光标控制，释放失败会保留待恢复状态。
2. 静止时检测原生指针是否重现，进入空闲不触发隐藏。系统临时揭示指针时先配对释放，再立即尝试一次隐藏。系统持续要求显示原生指针时，撤下覆盖层，同一表面限制重试频率。
3. 暂停、安全输入与挂起状态解除隐藏。锁屏、屏幕休眠、系统休眠、会话失焦分别计数为独立条件，唤醒后等待下一可用帧。
4. `CursorRecoveryGuard` 在私有临时目录记录隐藏标记。父进程异常退出时，仅在有标记且探针报告不可见时尝试一次恢复。

## 系统界面与全屏

- `ProtectedSurfaceDetector` 在后台按当前显示器、指针位置和遮挡顺序检测。仅 SnowShot 候选需要检查辅助功能归属。系统窗口归类仍为启发式。
- `MacCursorRouting` 统一判断主题状态与用户设置。命中普通应用的未知指纹时交还原生指针。系统备用开启时，普通系统界面的未知形态使用主题箭头，登录和锁屏除外。
- `SharedCursorSnapshotProvider` 输出静态 RGBA 快照与热点。MORPHCUR v1 标志位 0 代表有效，位 1 代表系统暂时显示原生时仍允许捕获主题，只用于程序坞、调度中心或切换器。登录、暂停或安全输入时撤销快照。未改造的 SnowShot 1.9.9 不消费该文件。详见 [兼容性排查](CURSOR-INTEROP.md)。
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
