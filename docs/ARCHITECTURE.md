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
  CursorOverlayPanel（320×320，Finder 时按需扩展，点击穿透）
                    |
     SystemCursorController（多屏隐藏 / 恢复 + 恢复 guard）
```

## 坐标与刷新

- `NSEvent.mouseLocation` 使用 AppKit 全局坐标（左下原点）；覆盖面板与窗口同坐标。
- 系统窗口、AX 与 `CGWindowList` 使用 Quartz 坐标（左上原点）；`ProtectedSurfaceDetector` 负责转换。
- `PointerFinder` 在 macOS 上以逻辑点作为 DIP，DPI 参数固定为 `1.0`。
- 主循环使用 2 ms 主队列 `DispatchSourceTimer`，由 `FramePacer` 按 `refreshRate + 2` 上限节流；静止 125 ms 后降为 16 ms 轮询。
- Finder 激活时面板按 `max(200, 32 × ceil(cursorSize × finderZoom × 1.70))` 扩展，最高 anchor 1200 点，覆盖 7× 指针与星星。

## 光标隐藏与恢复

1. `SystemCursorController` 对所有活动显示器调用 `CGDisplayHideCursor`，记录成功次数；可选设置 `SetsCursorInBackground` 允许后台应用隐藏光标。
2. 每帧绘制后确认隐藏；静止后低频重新确认。
3. 暂停、未知光标、系统界面关闭备用、全屏关闭备用、安全输入、锁屏、休眠、退出时恢复。
4. `CursorRecoveryGuard` 是同一可执行文件的 `--cursor-guard` 子进程。正常退出先 `restore()` 再写取消文件；主进程异常退出时 guard 检测父 PID 消失并调用 `CGDisplayShowCursor`。
5. 恢复顺序与隐藏计数严格配对，避免残留隐藏。

## 系统界面与全屏

- `ProtectedSurfaceDetector` 枚举屏幕上窗口，识别 Dock、SystemUIServer / 菜单栏、Control Center、Notification Center、Spotlight、应用切换器、Mission Control、截图与锁屏。
- 系统界面且启用「系统界面使用备用指针」时继续由覆盖层绘制主题指针；关闭「备用指针保留弹性和按键动效」则强制静态帧。
- `FullscreenDetector` 检查前台非系统应用是否存在覆盖某块显示器 ≥99.5% 的窗口；启用全屏避让时进入静态主题指针并阻止 Finder。
- `SessionStateDetector` 使用 `CGSessionCopyCurrentDictionary` 与 `IsSecureEventInputEnabled` 判断锁屏 / 安全输入。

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
