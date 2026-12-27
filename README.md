# ResSwitch

<p align="center">
  <strong>macOS 菜单栏里的虚拟显示器分辨率切换工具</strong><br>
  一键创建 1080p / 2K / 4K / 5K / 带鱼屏虚拟屏，<br>
  支持自定义分辨率、HiDPI 和远程时临时关闭物理屏。全程离线。
</p>

<p align="center">
  <a href="https://github.com/liumin1128/ResSwitch/releases/latest"><img src="https://img.shields.io/github/v/release/liumin1128/ResSwitch?label=download" alt="下载最新版"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-success" alt="Apple Silicon">
</p>

> A tiny macOS menu bar utility for switching virtual display resolutions — 1080p to 5K, named custom sizes, HiDPI.
>
> **1.0.26** 修复 UU 远程切换分辨率后持续闪烁，改善 3440×1440 超宽屏启动时四周留黑的问题。推荐以控制端的实际分辨率启动虚拟屏。
>
> 1.0.25 起在同一块虚拟屏上切换分辨率和 HiDPI，避免释放旧屏导致 UU 远程失声。远程端统一选择 `ResSwitch`。已断开的音频采集需要重连 UU。
>
> 1.0.24 限制虚拟显示器的身份数量，退出时核对原来的主屏和排列。
>
> 1.0.23 新增 [仅保留虚拟屏](#仅保留虚拟屏)。开启后可从菜单或用快捷键恢复物理屏。
>
> 1.0.22 新增 `Launch at Login`。登录自启或手动打开时，默认恢复上次成功应用的分辨率和 HiDPI 设置。
>
> 版本历史见 [CHANGELOG](CHANGELOG.md)。

## 为什么用它

远程桌面、串流和远程开发常常需要“屏幕分辨率和客户端一致”：

- 客户端是 4K，但 Mac 的物理屏只有 1080p；
- 物理屏不能改分辨率，或者改了会影响本地窗口布局；
- 临时需要 2K、带鱼屏或竖屏，系统设置里又没有合适的模式。

ResSwitch 创建一块虚拟显示器，按客户端需要的像素工作，用完随时释放。默认保留物理屏，只有手动选择 `Virtual Display Only…` 才会临时停用内建和外接显示器。ResSwitch 不修改物理屏分辨率。

典型例子是 15 英寸 MacBook Pro（2016–2019）：原生屏是 2880×1800，macOS 默认“看起来像 1440×900”。远程时如果虚拟屏设成 2880×1800 1×，像素对上了但 UI 只有一半大；设成 1440×900 1×，UI 正常但远程端要放大 2 倍，画面就糊了。只有 **2880×1800 的 HiDPI** 能同时做到：输出给远程端 2880×1800 像素，桌面逻辑尺寸仍是 1440×900。

## 功能

- **5 个内置预设 + 命名自定义分辨率**：1080p、2K、4K、5K、Ultrawide；其余尺寸用自定义分辨率保存。
- **自定义分辨率菜单**：`Custom Resolutions` 二级菜单保存名称、客户端像素和 HiDPI；点击即应用，支持编辑和删除。
- **固定推荐模式 + 自定义 HiDPI**：4K / 5K 固定 HiDPI（菜单和状态行显示 `· HiDPI`），1080p / 2K / Ultrawide 为 1×；自定义项单独选择 HiDPI。
- **菜单栏常驻**：无 Dock 图标；点击预设即可创建或切换。
- **仅保留虚拟屏** 可临时关闭物理屏，保留 ResSwitch 和其他应用的虚拟屏。恢复物理屏后仍可继续使用虚拟屏。
- **安全释放**：退出 App 自动释放；虚拟屏是唯一在线屏时，关闭/退出前会二次确认。
- **分辨率校验**：同时检查逻辑尺寸和像素尺寸。菜单只勾选已验证的预设。普通显示重配保留用户手选的缩放，唤醒时仅恢复睡前仍符合预设的屏幕。
- **诊断与自检**：`--list` 查看当前显示器和模式；`--selftest` / `--selftest-custom` 创建测试屏并自动释放；`--selftest-switch` 回归验证切换后的模式稳定性、手动选择不被覆盖以及再次点击当前预设能恢复。
- **本地优先**：不联网、不请求辅助功能/屏幕录制、不收集任何数据。

## 界面

<p align="center">
  <img src="docs/images/menu.png" width="320" alt="菜单里的 4K / 5K HiDPI 标记">
</p>

菜单里 4K / 5K 会显示 `· HiDPI`；`Custom Resolutions` 二级菜单用于保存自定义分辨率。

## 预设

内置预设固定使用推荐模式，不需要手动切换全局缩放：

| 预设 | 客户端像素 | HiDPI 逻辑尺寸 |
| --- | ---: | ---: |
| 1080p | 1920×1080 | —（1×） |
| 2K | 2560×1440 | —（1×） |
| 4K | 3840×2160 | 1920×1080 |
| 5K | 5120×2880 | 2560×1440 |
| Ultrawide | 3440×1440 | —（1×） |
| 自定义（命名保存） | 1024–7680 × 720–4320 | 1024×720 起（像素需 ≥2048×1440） |

需要 720p、iPad Pro（2732×2048）、MacBook Pro 15″（2880×1800）或 MacBook Pro 16″（3456×2234）时，在 `Custom Resolutions › New Custom Resolution…` 里保存为命名项；HiDPI 的尺寸填写对应客户端像素并勾选 HiDPI。

4K / 5K 的 1× 变体也可以保存为自定义分辨率（例如 `4K 1× · 3840×2160 · 不勾 HiDPI`）。4K HiDPI 还可以在「系统设置 › 显示器」里调整为 1680×945、1600×900、1440×810、1280×720 等 HiDPI 观感尺寸。

> 菜单在验证期间显示 `Switching…`。原地切换失败时，应用会尝试恢复之前的实际分辨率和缩放。只有手动确认重建才会更换屏幕。

> 要让远程画面点对点铺满，请按控制端实际可用的画面区域填写像素宽高，并让远程工具使用相同的采集和输出尺寸。

## 安装

1. 从 [Releases](https://github.com/liumin1128/ResSwitch/releases/latest) 下载已发布的 zip，或按下方「构建」生成本地版本
2. 解压，把 `ResSwitch.app` 拖进「应用程序」
3. 双击打开

App 使用 ad-hoc 签名，没有经过 Apple 公证。首次打开若提示“无法验证开发者”或“已损坏”，任选一种方式放行：

- **系统设置**：先双击一次，看到提示后点「完成」，再到「系统设置 › 隐私与安全性」点「仍要打开」。
- **终端**：

  ```bash
  xattr -dr com.apple.quarantine "/Applications/ResSwitch.app"
  ```

要求 macOS 13+，当前构建为 Apple Silicon（arm64）。

> GitHub Release 的 zip 是 ad-hoc 签名版本。仓库里的 App Store 分发 `.pkg`/带商店描述文件的 `.app` 需要由 App Store 安装验证，**不能**在 App Store 外直接拖进「应用程序」运行；本地联调请按 [App Store 发布记录](docs/appstore-release.md) 使用 ad-hoc 临时重签。

## 使用

1. 打开 ResSwitch，菜单栏会出现一个显示器图标。
2. 点图标，选择内置预设；或打开 `Custom Resolutions` 二级菜单，点击已保存的自定义分辨率。2880×1800 的 15 英寸 MacBook Pro 客户端先在自定义里保存 `2880×1800 + HiDPI`。
3. 点 `New Custom Resolution…` 可新建：填写名称、客户端像素宽高，按需勾选 `HiDPI (2×)`。
4. 等待约 3–5 秒，虚拟屏创建完成且目标模式稳定后，当前预设或自定义分辨率打勾。
5. 选择其他预设即可原地切换。如果状态显示 `Changed`，点原预设可恢复目标模式。重选已打勾的预设会再次核对分辨率。用 `Edit Custom Resolution` / `Remove Custom Resolution` 修改或删除保存项，点 `Close Virtual Display` 释放虚拟屏。
6. 如果虚拟屏是当前唯一的屏幕，关闭或退出前会先弹出确认。

### 仅保留虚拟屏

1. 选好分辨率，等菜单打勾。在远程工具中切到 `ResSwitch`，确认能看到并操作这块桌面。
2. 选择 `Virtual Display Only…`，记下提示中的恢复快捷键，点 `Turn Off Displays`。macOS 会暂时停用当前在线的内建屏和外接物理屏。显示器可能进入待机，电源状态由硬件决定。
3. 在 ResSwitch 虚拟屏上点 `Keep Off`。**15 秒内没有确认，应用会尝试恢复物理屏**。切换预设可以继续使用此模式。
4. 如果开启后 UU 有画面却没有声音，请保持 `Keep Off` 状态，在控制端断开并重连一次 UU。让 UU 在虚拟屏上重新建立音频采集。无需关闭或重建虚拟屏。
5. 结束远程使用、需要恢复本地显示时，点 `Restore Physical Displays` 或按 **⌃⌥⌘9**（Control + Option + Command + 9）。如果组合键被占用，应用会尝试 **⌃⌥⌘0**，以提示和菜单显示为准。

关闭虚拟屏和退出时会先恢复物理屏。虚拟屏掉线或检测到新接入的物理屏时也会尝试恢复。重新打开应用时只恢复上次分辨率，关屏需要再次手动开启。ResSwitch 不监听远程工具的连接状态，断开 UU 不会触发恢复。

选项变灰时，确认 ResSwitch 预设已打勾，系统支持关屏且有可识别的物理屏。`--list` 可只读查看候选屏幕。已有虚拟屏、无线屏及无法确认类型的屏幕不会被关闭。若本地仍黑屏，可重新打开 ResSwitch，或从备用终端运行下方的 `--restore-displays`。详细说明见 [恢复与限制](docs/DETAILS.md#物理屏如何恢复)。

### 退出后会保留什么？

- 选择 `Quit ResSwitch` 会先恢复被停用的物理屏，再释放虚拟屏。在原有物理屏仍连接、型号和桌面尺寸匹配且未启用镜像时，应用会核对原主屏和排列，只在发现偏移时调整。物理屏恢复失败时会取消普通退出，接回屏幕后可重试。
- 仅保留虚拟屏期间使用一份临时恢复记录。恢复成功后会删除记录、移除空目录、注销快捷键并结束临时助手。异常退出或恢复未完成时会保留记录供恢复使用。
- 自定义预设、上次选择和你设置的登录项会保留。macOS 可能保留显示器缓存和色彩文件。应用不清空系统缓存，不修改物理屏分辨率，也不重启显示服务。窗口位置由 macOS 管理。

### 登录时启动和恢复分辨率

把 `ResSwitch.app` 放到「应用程序」并打开，在菜单里勾选 **Launch at Login**。这个选项默认关闭。开启后，Mac 重启并登录当前用户时会自动打开 ResSwitch。若菜单提示 `Open System Settings…`，点击后在系统登录项中允许 ResSwitch 运行。

首次使用或从 1.0.21 及更早版本升级后，先选一次预设，等菜单打勾。以后每次打开应用，都会自动恢复上次在 ResSwitch 中成功应用的预设，包括命名自定义分辨率及其 HiDPI 设置。

- 直接点 `Quit ResSwitch`、注销或关机，下一次启动会重建虚拟屏。
- 点 `Close Virtual Display` 成功关闭后，下次只显示菜单栏图标。删除对应的自定义项也会停止恢复该项。
- 切换失败会保留上次成功的配置。命令行自检不会改写这个选择。

登录前的解锁界面无法使用这块虚拟屏。只有虚拟屏的 Mac 请保留备用远程连接方式。

<details>
<summary>菜单结构</summary>

```text
On · 15-inch MacBook Pro · 2880×1800 · HiDPI
────────────────────────
    1080p · 1920×1080
    2K · 2560×1440
    4K · 3840×2160 · HiDPI
    5K · 5120×2880 · HiDPI
    Ultrawide · 3440×1440
Custom Resolutions  ▸
  ✓ 15-inch MacBook Pro · 2880×1800 · HiDPI
    ────────────────────
    New Custom Resolution…
    Edit Custom Resolution ▸
    Remove Custom Resolution ▸
────────────────────────
Virtual Display Only…
Rebuild Virtual Display…
Close Virtual Display
────────────────────────
Launch at Login
Quit ResSwitch
```

</details>

## 自定义分辨率

<p align="center">
  <img src="docs/images/custom-resolution.png" width="500" alt="新建自定义分辨率对话框">
</p>

`Custom Resolutions` 二级菜单保存用户命名的客户端分辨率。菜单里点击一项会直接应用；`New Custom Resolution…` 新建，`Edit Custom Resolution` 修改，`Remove Custom Resolution` 删除。

新建/编辑对话框填写：

- **Name**：在自定义分辨率菜单里显示的名称；
- **Width / Height**：客户端像素，宽 **1024–7680**、高 **720–4320**；
- **HiDPI (2×)**：逻辑尺寸 = 像素尺寸 ÷ 2，UI 按半尺寸渲染；最小 2048×1440，且宽高必须是偶数。

例如名称 `15-inch MacBook Pro`、2880×1800、勾选 HiDPI → 远程端收到 2880×1800 像素，桌面看起来像 1440×900。对话框会实时预览 `Looks like 1440×900 pt · 2880×1800 px backing`。

- **1×**：逻辑尺寸 = 像素尺寸，最直接的点对点；最小 1024×720；
- 菜单标题只显示 `名称 · 像素宽高 · HiDPI`（2×）或 `名称 · 像素宽高`（1×），不再显示 `2× → 1440×900` 这类逻辑尺寸；
- 名称不能为空、最长 40 个字符，且不能与已有自定义分辨率重名；
- 自定义项保存在偏好设置中。删除后该项不会在下次启动时恢复，当前虚拟屏会保持开启。
- 新建或编辑保存后会尝试应用该分辨率。如果当前屏幕没有对应的模式，应用会先询问是否重建。取消后原画面保持不变，保存项仍可在下次创建虚拟屏时载入。
- 每个自定义项自己保存 1×/HiDPI，应用时严格按该项；没有全局 `Scale` 开关。同一尺寸的另一种模式需要再建一个自定义项；
- 适合带鱼屏、竖屏或远程端特殊分辨率。

## 配合远程工具

在 UU 远程、Sunshine 或 Moonlight 的显示器列表里选择 `ResSwitch`。当前尺寸以菜单勾选项为准。切换时保留同一块虚拟屏，窗口仍可能随桌面尺寸调整。

**UU 有画面但没有声音**时，确认控制端启用了「播放被控端声音」。停用物理屏或重建虚拟屏都可能使 UU 失去原来绑定的音频采集。等目标屏幕和分辨率稳定后，保持 ResSwitch 运行，在控制端断开并重新连接 UU。详见 [UU 音频恢复说明](docs/DETAILS.md#关于-uu-远程)。

**UU 远程的黑边或模糊**可以按下面的顺序排查。

1. 核对控制端画面区域和虚拟屏的宽高比。比如 3440×1348 和 3440×1440 高度不同，等比显示可能留边。窗口模式还要扣掉标题栏和工具栏占用的空间。
2. 查看菜单状态。显示 `Changed` 时点原预设，恢复系统分辨率。检查远程工具是否选中了 `ResSwitch`，以及画质、输出尺寸和缩放设置。
3. 如果 UU 开始采集时是 1080p，切换到 3440×1440 后仍可能沿用旧画幅。保持 `Ultrawide · 3440×1440` 已勾选，重连 UU。下次启动 ResSwitch 会自动恢复该预设。
4. 重连后仍卡在旧尺寸时，可手动选 `Rebuild Virtual Display…`。它会释放旧屏，可能需要重连 UU 才能恢复音频。只有这一块屏时，请勿直接关闭或退出 ResSwitch。

完整的远程使用说明、常见问题和技术细节见 **[docs/DETAILS.md](docs/DETAILS.md)**。

## 命令行

```bash
./ResSwitch.app/Contents/MacOS/ResSwitch --version
./ResSwitch.app/Contents/MacOS/ResSwitch --list
./ResSwitch.app/Contents/MacOS/ResSwitch --restore-displays
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest 4k
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800 --1x
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-switch --hold 30
./ResSwitch.app/Contents/MacOS/ResSwitch --identity-report
```

`--list` 与 `--identity-report` 是只读操作。自检会创建临时屏幕，运行前请保存工作并准备备用显示通道。`--selftest-switch` 在同一块测试屏上切换内置和自定义模式，加入 `--hold 30` 会在 1080p 切到 3440×1440 后停留 30 秒。它校验显示器 ID、序列号、逻辑点和像素，并检查手动缩放和重复点击。详细步骤见 [诊断命令](docs/DETAILS.md#诊断命令)。

## 构建

需要 macOS 13+、Command Line Tools（Swift 5.9+），不需要完整 Xcode。

```bash
./scripts/build-app.sh
```

产物：

```text
dist/ResSwitch.app
dist/ResSwitch-1.0.26.zip
dist/ResSwitch-1.0.26.zip.sha256
```

运行不改变显示拓扑的自动测试需要带 Swift Testing 的工具链（Swift 6+）。

```bash
swift test
```

## 已知限制

- 虚拟屏和物理屏开关依赖 macOS 私有接口，未来系统更新可能失效。首次试用前请保存工作，并准备备用连接。
- 原地修改模式依赖系统支持。手动重建、关闭屏幕或退出时会释放显示器，远程连接可能中断。
- 切换期间菜单会暂时锁定，新的切换请求会被拒绝。
- 4K / 5K 的 1× 变体需要用自定义分辨率保存，内置预设不再提供全局 1× 切换；
- 宽度 ≥3840 的自定义 1× 在能够精确提供 2× 模式时，会先使用完整像素的帧缓冲，再切到目标 1× 桌面。奇数尺寸或高度低于 1440 的大屏仍可能以低分辨率启动。
- ResSwitch 无法控制第三方编码器的输出、压缩和客户端缩放。若虚拟屏已离线，请确认有备用显示通道，再尝试手动重建。
- **无头部署风险**：如果这台 Mac 没有物理屏，ResSwitch 的虚拟屏就是唯一屏幕。退出/关闭后系统将没有画面，请确保有物理屏、远程工具自身虚拟屏或 SSH 等恢复手段。

更多限制和设计说明见 [docs/DETAILS.md](docs/DETAILS.md)；版本历史见 [CHANGELOG.md](CHANGELOG.md)。

## 项目结构

```text
ResSwitch/
├── Package.swift
├── Sources/
│   ├── CGVirtualDisplayBridge/      # 私有 Objective-C 类声明
│   └── ResSwitch/                   # App、菜单、控制器、预设与显示身份
├── Resources/                       # Info.plist、AppIcon
├── scripts/                         # 构建与图标生成
├── docs/
│   ├── images/                      # README 截图
│   └── DETAILS.md                   # 远程使用、FAQ、技术说明
├── CHANGELOG.md
└── README.md
```

## 参考

物理屏开关参考了 [UUyc-companion](https://github.com/aoyamashou/UUyc-companion) 的会话级显示器配置、关屏前记录和恢复思路。

实现时参考了这些公开项目对 `CGVirtualDisplay` 私有接口的用法：

- [displayoverride-mac](https://github.com/domdomegg/displayoverride-mac)：菜单栏 + 多分辨率虚拟屏
- [hidpify DESIGN.md](https://github.com/raeseoklee/hidpify/blob/main/DESIGN.md)：`CGVirtualDisplay` / HiDPI 行为说明
- [DeskPad](https://github.com/Stengo/DeskPad)：多模式虚拟屏与 `CGDisplayStream`

## License

个人使用项目，未附开源许可证。使用私有 API 的风险由使用者自行承担。
