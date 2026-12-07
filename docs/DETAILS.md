# 详细说明

本文是 [README](../README.md) 的补充，覆盖远程工具配合、常见问题、技术实现和已知限制。

## 配合远程工具

ResSwitch 创建的是标准的 macOS 虚拟显示器，远程工具（如 UU 远程、Sunshine、Moonlight 等）只要支持多显示器，就能在它的显示器列表里看到：

- `ResSwitch · 1080p`
- `ResSwitch · 2K`
- `ResSwitch · 4K`
- `ResSwitch · 5K`
- `ResSwitch · Ultrawide`
- `ResSwitch · 15-inch MacBook Pro`（示例；命名自定义分辨率显示为 `ResSwitch · <名称>`）

在远程端选择对应的虚拟屏即可。15 英寸 MacBook Pro 客户端需要 2880×1800 时，先在本机自定义里保存名称、`2880×1800`、勾选 HiDPI；它会按 2× 输出 2880×1800 像素、桌面逻辑尺寸 1440×900。

### 关于 UU 远程

UU 被控端自己也会维护一块虚拟屏。当 ResSwitch 新建虚拟屏时，UU 可能检测到显示拓扑变化并重建自己的虚拟屏，远程画面会短暂闪烁或重连，这是正常的。等 UU 恢复后，在它的显示器列表里选择 `ResSwitch · …` 即可。建议先切好分辨率，再开始远程会话，体验更稳。

如果 UU 的画面分辨率设置为 1080p，它会在约 0.3 秒内把主屏强制改回 1920×1080，即使 ResSwitch 刚把主屏设成 4K。日志中可以清楚看到 `3840×2160 → 1920×1080` 的回写：

```text
14:26:25.339  Display Mode 10  [3840 x 2160]
14:26:25.641  Display Mode 9   [1920 x 1080]   ← UU 回写
```

想让 4K 点对点生效，UU 的画质/分辨率也必须设为 4K（或“原画”），并且控制端本身是 4K。如果控制端是 2K，就用 2K 预设 + UU 2K；4K 不可能在 2K 控制端上点对点。如果 UU 只能推 1080p，那 4K 点对点无法实现，这是 UU 的限制，不是 ResSwitch 没设对。

## 常见问题

### 点预设后没有反应 / 提示“虚拟显示器未能上线”

1.0.5 已修复 4K 点对点的这个问题。如果仍遇到，先确认版本是 1.0.5 或更新。

1. 等 5 秒再试一次；
2. 完全退出 ResSwitch（菜单 › `Quit ResSwitch`），重新打开；
3. 打开「系统设置 › 显示器」，确认是否出现 `ResSwitch · …`；
4. 如果系统显示器设置卡住、所有显示操作都超时，请重启 Mac。不要连续反复点击切换。

### 切换分辨率时画面闪一下、窗口位置变了

正常。切换实现是“新建目标分辨率的虚拟屏 → 等它稳定 → 释放旧的虚拟屏”。显示拓扑变化时，macOS 会重新排列窗口，远程画面也可能闪一下。

### 虚拟屏没有变成主屏

ResSwitch 不会主动修改主屏，避免影响你本地的窗口布局。如果原来的主屏在创建虚拟屏时消失（例如 UU 重建自己的虚拟屏），macOS 可能自动把新虚拟屏设为主屏。你可以在「系统设置 › 显示器」里拖动排列，或把它设为主显示器。

### 休眠/唤醒后虚拟屏不见了

macOS 在睡眠/唤醒时可能重建显示拓扑。唤醒后打开菜单，如果状态显示“未启用”，重新点一次预设即可。当前版本不会在唤醒后自动重建。

### 打开「系统设置 › 显示器」很卡 / 一直转圈

先看是不是旧版本留下的 ColorSync 配置太多。1.0.16 及更早的版本每次切换都给虚拟屏随机序列号，macOS 会把每次切换当成新显示器，在 `/Library/ColorSync/Profiles/Displays` 写一个 `ResSwitch · ….icc`，并在 ColorSync 设备注册表里加一条记录。文件属于 root、不会自动删除；累积几百个后，ColorSync 重建 profile 缓存要十几到几十秒，而「显示器」面板正好在主线程上等这个缓存。

确认方法：

```bash
ls /Library/ColorSync/Profiles/Displays | grep -c '^ResSwitch'
```

数字明显大于「用过的预设数」就说明有残留。清理：

1. 菜单栏图标 › `Clean Up Stale Display Data… (N)`（需要管理员密码），或
2. `sudo scripts/cleanup-colorsync.sh`。

清理会把这些 ICC 移到桌面的备份文件夹，并删除 `/Library/Caches/ColorSync/com.apple.colorsync.devices`（ColorSync 会按当前真实显示器重建）。代价是各显示器的自定义色彩配置关联恢复系统默认。

1.0.17 起每个预设使用稳定身份，同一预设复用同一个 ICC，不再增长；`--identity-report` 可查看。

### 为什么 15 英寸 MacBook Pro（2880×1800）远程要用 HiDPI？

15 英寸 MacBook Pro（2016–2019）的原生面板是 2880×1800，macOS 默认逻辑尺寸是 1440×900，也就是每个逻辑点由 2×2 个物理像素渲染。

- 虚拟屏是 **2880×1800 @ 1×**：远程端确实收到 2880×1800，像素点对点，但 macOS 会按 2880×1800 个点来排 UI，UI 只有正常大小的一半，菜单和文字非常小。
- 虚拟屏是 **1440×900 @ 1×**：UI 大小正常，但远程端只有 1440×900 个像素，要放大到 2880×1800 才能铺满，画面变糊。
- 虚拟屏是 **2880×1800 @ HiDPI（2×）**：帧缓冲仍是 2880×1800（远程端 1:1），桌面逻辑尺寸是 1440×900（UI 正常），两个问题同时解决。

ResSwitch 不再内置 15 英寸 MBP 预设。在 `Custom Resolutions › New Custom Resolution…` 里新建名称 `15-inch MacBook Pro`、输入 2880×1800 并勾选 `HiDPI (2×)` 即可。

注意：远程工具本身也要按 2880×1800（或“原画”/“原始分辨率”）采集和显示；如果远程工具固定推 1080p，或对画面做了缩放，host 端设对也无法做到严格 1:1。

### 为什么没有全局 Scale 菜单了？

内置预设本身就决定了推荐模式：4K / 5K 是 HiDPI（2× 渲染），1080p / 2K / Ultrawide 是 1×。继续保留一个全局 1×/2× 开关会和当前预设的实际模式不一致，还会在应用自定义项时改变之后内置预设的缩放。现在每个自定义项保存自己的 HiDPI；需要 4K / 5K 等 1× 变体时，新建一个不勾 HiDPI 的自定义项即可。

菜单里 4K / 5K 会显示 `· HiDPI`，状态行也会带上 `· HiDPI`，不需要再靠猜测判断当前是不是 HiDPI。

### 刚切到 4K / 5K 时看起来不是 HiDPI？

切换会先创建一块新虚拟屏并让它上线；macOS 可能先按 1× 的默认模式显示。此时菜单显示 `Switching…`，属于 2–3 秒的过渡状态。等 `--set-mode` 子进程把目标模式应用完成，菜单会勾选并显示 `· HiDPI`，系统设置里的「Looks like」会变成 1920×1080（4K）或 2560×1440（5K）。

如果菜单已经显示 `· HiDPI`，但系统设置里仍然是 3840×2160 / 5120×2880，说明模式应用失败，可以重新点一次预设，或用 `--list` 确认当前模式。

### 自定义分辨率为什么不能低于 1024×720？

macOS 本身能驱动更小的兼容模式（例如 1024×576、800×600、640×480），但菜单栏和大多数窗口至少需要 1024 宽、720 高。比 1024×720 更窄或更矮时，System Settings、确认框和菜单栏可能放不下，远程端会很难恢复，所以 ResSwitch 把自定义下限设为 1024×720：自定义输入 1280×720（720p）或 1024×768 都可以，再小就拒绝。

2× 模式保持同样的逻辑下限（1024×720），所以像素下限是 2048×1440；并且宽高必须是偶数，2× 才能精确地一对一渲染。1× 自定义尺寸没有偶数要求。

### 怎么修改或删除已保存的自定义分辨率？

在 `Custom Resolutions` 二级菜单底部：

- `Edit Custom Resolution`：打开同一个编辑对话框，名称、宽高、HiDPI 都可以改。保存后沿用原条目 ID 和菜单位置，并立即应用更新后的分辨率；正在使用的条目不会丢失勾选。
- `Remove Custom Resolution`：确认后删除保存项。只移除菜单条目，不会关闭当前虚拟屏。

名称不能为空、最长 40 个字符，且不能与其他已保存条目重名（不区分大小写）。删除后名称即可重新使用。

### 支持 Intel Mac 吗？

代码使用公开的 AppKit/CoreGraphics 接口和 macOS 私有 `CGVirtualDisplay` 类，理论上 Intel 也可用，但只在 Apple Silicon + macOS 27.2.1 上实测。构建产物是 arm64。

### 会上传数据吗？

不会。App 不联网、不请求辅助功能/屏幕录制权限、不收集任何信息。

### 如何卸载？

1. 菜单里点 `Quit ResSwitch`；
2. 把 `ResSwitch.app` 从「应用程序」移到废纸篓；
3. 可选：删除偏好设置。

```bash
defaults delete com.liumin.resswitch 2>/dev/null || true
```

## 技术说明

- 使用私有 `CGVirtualDisplay` 系列类创建虚拟显示器，和 BetterDisplay、DeskPad、SideScreen、FluffyDisplay 使用的是同一套接口。
- `hiDPI=true` 时：`maxPixels = 客户端像素`，mode 设为 `客户端像素 / 2`。
- `hiDPI=false` 时：mode 等于客户端像素。
- 自定义 1× 面板按 163 PPI 声明；若 macOS 先以半尺寸模式上线，仍在 72 DPI 激活下限之上。自定义 2× 也用 163 PPI，要求像素宽高为偶数且至少 2048×1440，逻辑尺寸为像素的一半（例如 2880×1800 → 1440×900）。
- 命名自定义分辨率以 JSON 保存在 `UserDefaults` 的 `customResolutions` 键；每项包含稳定 UUID、名称、客户端像素和 HiDPI。加载时过滤非法项，编辑保留 UUID 与菜单位置，删除只移除保存项、不释放虚拟屏。
- 内置预设的缩放由 `supportsHiDPI` 固定决定，自定义项由保存的 `hiDPI` 固定决定；控制器不再读写 `scaleMode`，也没有全局 1×/2× 切换。
- 每次切换先创建新虚拟屏，等待上线并稳定至少 2.5 秒，再显式应用目标模式并回读确认，最后释放旧虚拟屏。
- 虚拟屏身份（`vendorID 0x5253` + `productID` + 序列号）由 `DisplayIdentity` 按预设确定性生成：同一预设永远是同一身份，因此 macOS 始终复用同一个 ICC 与同一条 ColorSync 设备记录。每个预设保留 4 个槽位，仅在“上一个同预设实例尚未销毁”的极短窗口内顺延，保证快速来回切换不会因身份重复而创建失败，同时把残留上限钉死在 4 个/预设。
- 目标模式由短生命周期子进程（`--set-mode`）应用；这是为了绕开 macOS 26/27 “主进程读不到自己新建虚拟屏模式列表”的限制。4K 点对点、5K 和自定义 2× 都走这条路径。
- 释放过早可能让 WindowServer 的显示配置卡死，所以代码里做了最小存活时间保护。
- 退出 App 时会等新屏稳定后再释放，但等待有上限（普通退出 8 秒、系统关机 3 秒），不会无限挂起。
- 系统关机/注销时不弹确认（避免阻塞关机），最多等待 3 秒；菜单/Cmd+Q 的普通退出仍会确认。
- 唯一屏保护：关闭虚拟屏、退出、以及掉线确认都会检查是否还有其他在线显示器；唯一屏不会被静默释放。
- 唯一屏瞬时掉线只保留状态、不释放对象；如果它真的消失，重新点一次预设即可重建。
- 不调用 `CGSConfigureDisplayEnabled`，不碰物理屏开关，避免显示链路风险。

### 诊断命令

只读列出当前显示器与模式，不会创建任何虚拟屏：

```bash
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --version
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --list
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --identity-report
```

创建一块指定预设的虚拟屏，等待稳定后自动释放（不带 id 时使用默认的 1080p）：

```bash
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest 1080p
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest 2k
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest 4k
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest 5k
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest 3440
```

创建一块自定义测试屏；默认在尺寸支持时使用 2×，加 `--1x` 测试点对点模式（2× 需要偶数尺寸且至少 2048×1440）：

```bash
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800 --1x
```

连续切换 1080p → 4K 再释放（会改变显示拓扑，谨慎使用）：

```bash
./dist/ResSwitch.app/Contents/MacOS/ResSwitch --selftest-switch
```

> 自检命令适合排查问题。运行前保存工作，并确保旁边有人可以恢复显示。不要在显示链路已经不稳定时反复执行。

## 已知限制

- 依赖 macOS 私有 API，未来系统更新可能失效。
- 切换是重建虚拟屏，不是原地改 mode，因此会有一次显示拓扑变化。
- 每块虚拟屏只创建一个主模式；连续快速切换会排队/提示“正在切换”。
- 每个预设/自定义项的缩放固定为 `1×` 或 `2×`，不支持 1.5× 等非整数缩放，也没有全局缩放开关；4K / 5K 等 1× 变体需保存为自定义项。
- 不处理睡眠唤醒后的自动恢复。
- 不设置主屏、不关闭物理屏、不修改物理屏分辨率。
- 没有登录时自动启动（v1 保持简单）。
- **无头部署风险**：如果这台 Mac 没有物理屏，ResSwitch 的虚拟屏就是唯一屏幕。退出/关闭后系统将没有画面，App 无法在进程退出后保持虚拟屏。请确保有物理屏、UU 自身虚拟屏或 SSH 等恢复手段；安装新版本前也请先准备好备用显示通道。
