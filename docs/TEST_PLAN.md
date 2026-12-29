# 测试与验收

## 自动化

```sh
swift run -c release CoreTests
swift run -c release RenderingTests
swift build -c release
./scripts/build-app.sh
dist/MorphCursor.app/Contents/MacOS/MorphCursor --self-test
dist/MorphCursor.app/Contents/MacOS/MorphCursor --diagnostics
```

`CoreTests` 包含 30 组断言：

- 设置默认值、夹取、旧版本迁移与持久化。
- 颜色模式与 Alpha 保留。
- 四预设目录、独立配置与恢复。
- 主题 schema v1 导入导出与错误处理。
- 弹簧、视觉惯性、锚定拖拽、径向拉伸与帧节流。
- 左/中/右键绑定、共享释放、按压与回弹。
- 摇晃检测、折返/画圈拒绝、果冻、星星时序、变帧与点击收回。
- 系统光标缩放与保护界面分类。模拟短暂揭示、持续揭示、探针缺失、恢复失败与重试，检查最多一次隐藏且恢复配对。
- SnowShot / SnowShot Mini 识别、选区移动光标指纹解析与未知光标回退。
- 共享光标快照二进制头、PID/尺寸/热点/Alpha 校验与往返编码。

`RenderingTests` 生成 `dist/previews/*.png` 并断言：

- 四预设均能绘制且视觉不同。
- 15 种状态与手型链接完整。
- 四预设的按键按压/回弹。
- 12 组语义过渡中途帧与折返。
- 摇晃放大、星星、点击收回。
- 五种颜色模式、Alpha 与诊断叠层。
- 锚定与径向惯性形变。
- 全屏静态帧以解析后的截图移动状态重置时，不再从未知状态退回箭头。
- 全部指针状态生成带有效热点与像素的共享光标位图。

## 本机实机验收

环境：macOS 27.2.1（26B131），Apple M5 Pro，ARM64，Swift 6.4.2。

已执行：

1. `./scripts/build-app.sh`：核心测试、渲染测试、release 构建、图标生成、嵌入更新器、ad-hoc 签名与 `codesign --verify --deep --strict` 通过。
2. `MorphCursor --self-test`：更新解析、下载白名单、设置与当前光标分类通过。
3. `MorphCursor --diagnostics`：识别 Arrow 光标指纹、ARM64、后台光标控制可用、会话交互状态正常。
4. 启动 `.app`：设置窗口、菜单栏图标、覆盖层与原生光标隐藏正常。
5. 截取窗口与全屏画面：五类设置页、四预设、实时预览、交互试验场、覆盖层主题箭头与文本工字梁正常。
6. 双显示器环境：正常退出、强制终止主进程后 guard 自动恢复、更新重启后均确认原生光标可见，无残留进程。
7. 真实线上升级：v1.0.0 设置页“检查更新 → 立即更新”成功安装 v1.0.1；版本、签名、备份与 `--updated-from` 重启参数正确。
8. UI 布局回归：设置侧栏预览与交互试验场边距完整，无左侧裁切；第四预设显示为“经典箭头”，主题内部 ID 仍为 `WindowsClassic`。
9. 权限回归：macOS 27「设备控制和数据访问」与「输入监控」两个直达 URL 分别打开对应页面；TCC 已开启但当前 ad-hoc 签名未生效时显示「系统已开启 · 待重新确认」，并明确提示仅重启无效、需关闭再开启或移除重加。运行态验证须用 LaunchServices 启动（而非 shell 直接执行 diagnostics，子进程可能继承终端 TCC）。
10. 截图回归：覆盖层 `sharingType = .none`，截图选区内外都持续显示主题指针；交互式框选 `1002×802` 捕获图不含主题指针；数字选窗阶段主题指针可见；退出应用后原生光标可见。
11. 全屏寻找回归：真实全屏画面下关闭 `finderInFullscreen` 时快速晃动保持普通尺寸；开启后放大并进入动画，停止晃动后回复普通尺寸；星星时序由 `RenderingTests` 覆盖，保护界面仍保持阻塞。
12. 性能回归：同一小窗前台与连续平滑测试轨迹下，v1.0.4 基线 CPU 约 `14–31%`、内存约 `122MB`；v1.0.5 最终包 CPU 约 `2.3–4.2%`、physical footprint `26.9MB`（peak `28.1MB`），采样中无 `CA::CG::Queue`、`CABackingStoreGetFrontTexture` 或 `copy_image` 热点。
13. 双屏回归：指针移入第二屏后全屏覆盖面板切换到对应 `NSScreen.frame`，子图层使用屏内局部坐标；第二屏截图确认主题指针位置与方向正确。
14. 新渲染路径截图回归：固定全屏面板设置 `sharingType = .none` 后，截屏裁剪区域不包含主题指针；临时开启 `sharingType = .readWrite` 时可见方向正常、Finder 放大与普通指针，并已恢复为 `.none`。
15. 设置页切换回归：修复前 `NSSliderTickMarks._rebuildTickMarkRectCache` 导致运动页采样约 271ms 卡顿；v1.0.6 连续 `NSSlider` + 常驻页面后 tick 热点为 0，五页 AXPress 约 `25–40ms`，真实鼠标逐页点击与截图正常；方向键与 AXIncrement/Decrement 均按原 step（刷新率 140↔141）、拖动手感正常；AX 树仅暴露当前页，Finder 预览延迟启动且停止后内存回落。
16. v1.0.7 截图选区回归：截图 App 激活后覆盖层面板保持 onscreen，选区内外移动不再出现原生指针闪现/消失；系统光标指纹未知时继续绘制主题箭头；完成区域截图后覆盖层保持显示，退出截图无原生光标闪烁。
17. v1.0.8 SnowShot 回归：SnowShot 1.9.4 选区 `(350,250)–(850,650)` 内，`cursorState=Unknown` 且指纹为 `16x16:4dd827…` 时覆盖层保持 onscreen，并解析为主题 `.move`；四边识别垂直/水平缩放、四角识别对角缩放，初始框选准星与工具栏箭头不受影响；全屏静态模式下解析后的 `.move` 不会重置回未知箭头。
18. v1.0.9 Dock 回归：指针进入自动隐藏 Dock 后，`CGCursorIsVisible` 翻为 1 时 Morph 覆盖层在约 40ms 内退出，Dock 悬停期间不再同时可见两个指针；离开 Dock 后覆盖层恢复且原生重新隐藏。共享光标快照在覆盖层退让期间仍保持可读。
19. v1.0.10 实机只核对了 SnowShot 1.9.9 截图选区分类及全屏误判。贴图拖动、缩放、穿透与跨屏切换尚未实测。

## v1.0.11 兼容性验收

- `scripts/build-app.sh` 包含 MacTests。用合成的屏幕、窗口与命中 PID 检查跨屏、穿透、遮挡、系统界面开关、锁屏与睡眠交错，不操作桌面。
- 实机验收需区分“持续显示单个 Morph”“单个原生指针”“双指针”“两者都没有”。分别观察静止时切换调度中心、进入及离开自动隐藏的 Dock、贴图拖动和点击穿透。录屏中未出现箭头不能单独证明屏幕上没有指针。
- 另验普通截图、重新捕获、反引号切换和录屏高亮，记录导出结果与现场可见指针各自的状态。

## 发布前检查

- `git status` 仅含预期文件，无构建缓存、日志、个人配置或临时截图。
- `Resources/Info.plist` 版本与标签 `v<版本>` 一致。
- `dist/MorphCursor-<版本>-macos-arm64.zip` 通过 `unzip -tq` 与 `SHA256SUMS.txt` 校验。
- `dist/MorphCursor.app` 与内嵌 `MorphCursorUpdater` 均为 ARM64 且签名有效。
- GitHub Actions CI 与 Release 工作流在 macOS ARM64 runner 上通过。
- 更新器至少完成一次本地替换/回滚测试；发布后验证 `releases/latest` 能被 `UpdateService` 解析。

## 手工探索项

- 连续移动、急停、快速换向与点击时热点是否准确。
- 链接 / 文本 / 禁止 / 缩放 / 帮助状态切换是否连续。
- 摇晃 1.2 秒后星星与收回；点击或任意按键立即打断。
- 关闭设置后继续在后台运行；⌃⌥M 暂停与继续。
- Dock、菜单栏、Spotlight、Control Center、Mission Control 与应用切换器上的主题指针。
- 全屏视频或游戏自动避让；关闭开关后恢复动画。
- 「寻找指针」全屏独立开关打开后，在全屏视频/游戏中快速晃动可放大，关闭后恢复全屏阻塞。
- 多显示器不同缩放、跨屏移动与休眠唤醒。
- 连续切换五个设置页、拖动全部滑杆，以及用方向键/VoiceOver 调整数值。
- 主题导入导出、登录启动、单实例唤醒、退出恢复与异常退出恢复。
