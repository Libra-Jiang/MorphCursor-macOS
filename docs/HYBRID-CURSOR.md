# 实验分支 · 原生静态指针与动态效果

在 `feature/native-cursor-hybrid` 分支使用 `--hybrid` 启用。默认启动仍沿用 1.0.11 的渲染方式。实验路径不创建共享快照提供器，不写入或删除快照文件，也不需要截图应用读取 MorphCursor 的文件。

![四种状态的离线合成预览](assets/hybrid-comparison.png)

这是实际静态位图与独立特效层的离线组合，不是屏幕捕获。静止和链接两栏只包含原生指针图像。点击用圆环，移动用短尾迹，摇晃寻找用扩张环和星星。动画层不再画第二枚指针。原先的指针本体弹性、连续变形和放大在该路径中没有保留。

## 工作方式与风险

1. 已识别形态通过 `NativeCursorAssets` 生成 1× / 2× AppKit 图像及点单位热点。缓存以设置和状态为准，拒绝透明、接近透明、越界和未知形态。
2. `NativeCursorSession` 先核对当前系统图像，再通过 `NSCursor.set()` 临时设置非透明指针。沿用应用已有的未公开连接属性 `SetsCursorInBackground`。不注册系统图像、不改全局光标资源、不对原生光标调用隐藏。系统不接受设置时保留原生并退避。
3. 只有读回图像和热点匹配才判定接管。切换应用、桌面空间或系统窗口时刷新检测并允许立即重试，不主动写回旧箭头。若其他应用已改动图像或热点，MorphCursor 会放弃旧指针的控制权。暂停、退出、锁屏时，仅在读回的图像与热点都仍匹配时恢复先前的形态。
4. 背景控制和 `NSCursor.currentSystem` 的行为可能随 macOS 改变。不能保证每个第三方应用都允许更改，也不能要求所有录屏软件都录入该形态。开启“显示指针”的软件若采样实际系统指针，有机会直接获得主题位图。覆盖层效果是否进入底图仍取决于采集接口。

## 复验

已安装正式版且正在运行时，先运行本分支的 `./scripts/build-app.sh`，再执行 `bash scripts/try-hybrid.sh`。仅校验两个包可加 `--preflight`。试用脚本会暂时退出正式版，出现 `HYBRID_READY` 后可自行移动到程序坞、打开调度中心、测试截图选区。最多约 60 秒，进入锁屏或安全输入会提前结束。脚本退出时重新启动原来的正式版，不替换已安装的应用。

试用仅输出窗口类型、指针可见性与形态计数，不保存坐标、窗口名或屏幕图像。试用模式不启用全局输入监听，不修改登录项，不自动更新。

在程序坞、调度中心和截图界面各停留几秒。工具首次确认一类窗口的样本时输出 `HYBRID_OBSERVED dock`、`HYBRID_OBSERVED missionControl` 或 `HYBRID_OBSERVED snowShotUI`，仅代表采到了该类窗口，不保证指针正确。SnowShot 这个标签还包括贴图和普通窗口，成片需要另验。

每次探测都按所在屏幕和鼠标位置检查遮挡。只有样本前后的探测指向同一个窗口号、窗口类型和范围，且间隔不超过 400 毫秒，才按该窗口归类。越界、切换、挂起和结束时没有后续确认的样本记为 `unclassified`。短暂停留可能无法确认，不能用其他窗口的成功率代替。

| 统计标签 | 读法 |
|---|---|
| `theme-Arrow`、`theme-Link` 等 | 读回的图案和热点均与本次设置的主题指针一致 |
| `system-Arrow`、`system-Text` 等 | 读回的是已识别的系统图案 |
| `transparent`、`hidden` | 分别代表图像无不透明像素、系统报告隐藏 |
| `other`、`unreadable` | 其他图案或无法判定，不能按原生箭头计算 |
| `unclassified`、`not-observed` | 窗口归属不明或没有该场景样本，不能算验证通过 |

### 原生图像离线验收

`NativeCaptureTests` 直接读取内存中构建的 `NSCursor.image`，检查默认采样是否对应实际图像表示，并与原始绘制结果逐像素比较。整个过程不设置系统指针，也不采集屏幕。通过以下命令可额外导出测试位图。

```sh
export MORPH_NATIVE_FIXTURES="$(mktemp -d)"
./scripts/build-app.sh
wc -l "$MORPH_NATIVE_FIXTURES/manifest.tsv"
```

清单的七列分别是文件名、像素宽高、逻辑宽高、热点横纵坐标。图像为首行在上、预乘 Alpha 的 sRGB RGBA。4 个预设 × 6 个形态（箭头、手型链接、移动、文本、水平缩放、准星）× 2 个倍率，共 48 份。

2026-12-29 使用 [SnowShot 1.9.9 对应版本](https://github.com/mg-chao/snow-apps/tree/bbf66653ddb71392b4af8788e684ef336acd1d98) 的 `cursor_snapshot.rs`、`cursor_compositor.rs` 和 `macos_effects.rs` 中的 `draw_cursor` 在独立测试程序里复核。把这 48 份图像作为采样输入，模拟系统可见性和画面，在 1×、2× 两种输出倍率的中心、左上和右下分别合成。288 个用例中 192 个测试边缘裁切。隐藏时底图不变，显示时截图补丁与直接合成一致，录屏独立合成与截图的最大通道差为 0。默认箭头的 1× 图像指纹也和此前另一个进程读到的指纹一致。

此处仅验证图像和合成算法。未启动原版 SnowShot 做桌面采集，也未验证系统实际交付哪一帧、ScreenCaptureKit 嵌入式录屏、动效层排除或真实导出。

### 独立读回检查

在测试会话退出已有 MorphCursor 实例后使用。不要同时运行正式版和实验版。独立观察工具不链接 MorphCursor，只读当前原生指针的图像指纹和可见性，不读取屏幕、按键或文件。只在已解锁的桌面执行验证。

```sh
mkdir -p dist/previews
MORPH_HYBRID_PREVIEW="$PWD/dist/previews/hybrid.png" ./scripts/build-app.sh
swiftc scripts/observe-native-cursor.swift -o dist/observe-native-cursor
dist/observe-native-cursor &
observer=$!
dist/MorphCursor.app/Contents/MacOS/MorphCursor --hybrid-check
wait "$observer"
open dist/MorphCursor.app --args --hybrid
```

`--hybrid-check` 是显式的短时原生检查，要求系统指针可见、会话可交互且没有按键拖动。它在约 250 毫秒内读取系统光标，不移动鼠标、不采集屏幕。成功条件包括主题图像读回、稳定匹配、恢复原始图像以及恢复后光标可见。另需核对观察工具的 Consumer 行中至少一个可见指纹与 Theme fingerprints 完整匹配，才算跨进程采样通过。使用菜单栏退出实验版，重新打开正式版即可回到常规路径。

2026-12-29，macOS 27.2.1，Apple Silicon。最初在设置后立即关闭背景控制，系统即时接受，但 120 毫秒后图像不匹配。修订版持有背景控制至交还指针，普通桌面静止时共匹配 21/21 次，检查后原生图像与可见性恢复。两次观察的环境不完全相同，不能据此证明差异仅由背景控制引起。移动中、Dock、调度中心、跨屏、SnowShot 成片和持续录屏仍需独立验证。

后续独立读回检查中，250 毫秒内应用自身 19/19 次匹配，另一个未链接 MorphCursor 的进程读到 13 次一致的可见主题指针。60 秒试用中，1,252 次采样有 1,245 次匹配主题箭头，7 次未匹配。该次采样未单独识别出程序坞和调度中心，旧版将未分类场景也计入 ordinary，不能据此判断系统界面已经通过。

上述现场观测在切换逻辑和统计标签调整之前完成。后续切换、热点归属和透明指针判断以注入的模拟光标做离线回归，未重做现场试用。原版 SnowShot 最终成片中的指针还需单独核对。
