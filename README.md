# ResSwitch

<p align="center">
  <strong>macOS 菜单栏里的虚拟显示器分辨率切换工具</strong><br>
  一键创建 1080p / 2K / 4K / 5K / 带鱼屏虚拟屏，<br>
  或保存任意命名自定义分辨率（含 HiDPI）。不接管物理显示器，不改系统设置，不联网。
</p>

<p align="center">
  <a href="https://github.com/liumin1128/ResSwitch/releases/latest"><img src="https://img.shields.io/github/v/release/liumin1128/ResSwitch?label=download" alt="下载最新版"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-success" alt="Apple Silicon">
</p>

> A tiny macOS menu bar utility for switching virtual display resolutions — 1080p to 5K, named custom sizes, HiDPI.
>
> **最新版本 1.0.19**：修复自定义 1× 远程画面仍模糊的问题。1× 自定义分辨率改用非 Retina 面板密度，让目标原生模式成为 macOS 默认模式，UURemote 等远程工具从第一帧起按 3440×1348 等完整分辨率采集，不再绑定初始的 1720×674 半尺寸流。同时取消对「系统设置 › 显示器」手动选择模式的自动覆盖；需要恢复时再点一次当前预设。详见 [CHANGELOG](CHANGELOG.md)。

## 为什么用它

远程桌面、串流和远程开发常常需要“屏幕分辨率和客户端一致”：

- 客户端是 4K，但 Mac 的物理屏只有 1080p；
- 物理屏不能改分辨率，或者改了会影响本地窗口布局；
- 临时需要 2K、带鱼屏或竖屏，系统设置里又没有合适的模式。

ResSwitch 只在需要时创建一块虚拟显示器，按客户端需要的像素工作，用完随时释放。它不会修改物理显示器的分辨率，也不会关闭物理屏。

典型例子是 15 英寸 MacBook Pro（2016–2019）：原生屏是 2880×1800，macOS 默认“看起来像 1440×900”。远程时如果虚拟屏设成 2880×1800 1×，像素对上了但 UI 只有一半大；设成 1440×900 1×，UI 正常但远程端要放大 2 倍，画面就糊了。只有 **2880×1800 的 HiDPI** 能同时做到：输出给远程端 2880×1800 像素，桌面逻辑尺寸仍是 1440×900。

## 功能

- **5 个内置预设 + 命名自定义分辨率**：1080p、2K、4K、5K、Ultrawide；其余尺寸用自定义分辨率保存。
- **自定义分辨率菜单**：`Custom Resolutions` 二级菜单保存名称、客户端像素和 HiDPI；点击即应用，支持编辑和删除。
- **固定推荐模式 + 自定义 HiDPI**：4K / 5K 固定 HiDPI（菜单和状态行显示 `· HiDPI`），1080p / 2K / Ultrawide 为 1×；自定义项单独选择 HiDPI。
- **菜单栏常驻**：无 Dock 图标；点击预设即可创建或切换。
- **安全释放**：退出 App 自动释放；虚拟屏是唯一在线屏时，关闭/退出前会二次确认。
- **分辨率校验**：释放旧屏后确认目标模式稳定；发现模式异常时再次点击当前预设会重新应用，但不会覆盖你在「系统设置」里手动选择的缩放模式。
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

> 切换后约 3–5 秒内，虚拟屏可能先以 1× 或 macOS 默认缩放模式上线（菜单显示 `Switching…`）；ResSwitch 会等旧屏释放后的重配完成、目标模式稳定至少 0.6 秒，才勾选并显示 `· HiDPI`，系统设置里的「Looks like」也会变成 1920×1080（4K）或 2560×1440（5K）。

> ResSwitch 匹配的是“客户端像素”：远程端按表中的像素推流时，画面刚好铺满。

## 安装

1. 从 [Releases](https://github.com/liumin1128/ResSwitch/releases/latest) 下载最新的 `ResSwitch-1.0.19.zip`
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
5. 再点其他预设即可切换；如果发现当前模式异常，直接再点当前已勾选的预设即可触发自动修复；`Edit Custom Resolution` / `Remove Custom Resolution` 可修改或删除已保存项；点 `Close Virtual Display` 释放。
6. 如果虚拟屏是当前唯一的屏幕，关闭或退出前会先弹出确认。

启动 App 本身**不会**立刻创建虚拟屏；第一次点预设时才创建。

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
Close Virtual Display
────────────────────────
Clean Up Stale Display Data… (N)
────────────────────────
Quit ResSwitch
```

</details>

## 自定义分辨率

<p align="center">
  <img src="docs/images/custom-resolution.png" width="500" alt="新建自定义分辨率对话框">
</p>

`Custom Resolutions` 二级菜单保存用户命名的客户端分辨率。菜单里点击一项会直接应用；`New Custom Resolution…` 新建，`Edit Custom Resolution` 修改，`Remove Custom Resolution` 删除。

新建/编辑对话框填写：

- **Name**：在菜单和远程工具显示器列表中显示的名称；
- **Width / Height**：客户端像素，宽 **1024–7680**、高 **720–4320**；
- **HiDPI (2×)**：逻辑尺寸 = 像素尺寸 ÷ 2，UI 按半尺寸渲染；最小 2048×1440，且宽高必须是偶数。

例如名称 `15-inch MacBook Pro`、2880×1800、勾选 HiDPI → 远程端收到 2880×1800 像素，桌面看起来像 1440×900。对话框会实时预览 `Looks like 1440×900 pt · 2880×1800 px backing`。

- **1×**：逻辑尺寸 = 像素尺寸，最直接的点对点；最小 1024×720；
- 菜单标题只显示 `名称 · 像素宽高 · HiDPI`（2×）或 `名称 · 像素宽高`（1×），不再显示 `2× → 1440×900` 这类逻辑尺寸；
- 名称不能为空、最长 40 个字符，且不能与已有自定义分辨率重名；
- 自定义项保存在偏好设置中，重启后仍在；删除只移除菜单项，不会关闭当前虚拟屏；
- 新建或编辑保存后会立即应用该分辨率；之后在菜单里点击该项可再次切换；
- 每个自定义项自己保存 1×/HiDPI，应用时严格按该项；没有全局 `Scale` 开关。同一尺寸的另一种模式需要再建一个自定义项；
- 适合带鱼屏、竖屏或远程端特殊分辨率；远程端选择 `ResSwitch · <name>` 即可。

## 配合远程工具

ResSwitch 创建的是标准 macOS 虚拟显示器。远程工具（如 UU 远程、Sunshine、Moonlight）只要支持多显示器，就能在它的显示器列表里看到：

```text
ResSwitch · 1080p
ResSwitch · 4K
ResSwitch · 15-inch MacBook Pro
```

在远程端选择对应的虚拟屏即可。若远程工具自己也会维护虚拟屏，创建或切换时画面可能闪一下、短暂重连，属于正常现象。

完整的远程使用说明、常见问题和技术细节见 **[docs/DETAILS.md](docs/DETAILS.md)**。

## 命令行

```bash
./ResSwitch.app/Contents/MacOS/ResSwitch --version
./ResSwitch.app/Contents/MacOS/ResSwitch --list
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest 4k
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800 --1x
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-switch
./ResSwitch.app/Contents/MacOS/ResSwitch --identity-report
```

`--list` 与 `--identity-report` 只读，不会创建虚拟屏；`--selftest` / `--selftest-custom` 会短暂创建一块测试屏，然后自动释放；`--selftest-switch` 会连续切换 1080p → 4K → 1080×900 1× → 3440×1348 1× → 1080p，确认每次释放旧屏后模式仍然正确，再注入一次手动模式切换，确认不会被自动覆盖，并验证再次点击当前预设能恢复目标模式。自检会改变显示拓扑，运行前请保存工作并准备备用显示通道。`--selftest-custom` 默认在尺寸支持时使用 2×，加 `--1x` 可测试点对点模式。

## 清理遗留的色彩配置文件

1.0.16 及更早的版本每次切换都会给虚拟屏生成一个随机序列号。macOS 因此把每次切换都当成一块新显示器，在 `/Library/ColorSync/Profiles/Displays` 里写一个 `ResSwitch · ….icc`，并在 ColorSync 设备注册表里加一条记录。这些文件属于 root、不会自动删除；积累到几百个之后，ColorSync 重建缓存会变得非常慢，典型症状是**打开「系统设置 › 显示器」卡十几到几十秒**，同时 `colorsync.useragent` / `colorsyncd` 持续吃满一个 CPU 核。

1.0.17 起虚拟屏改用**稳定身份**：序列号按预设确定性生成，同一预设始终复用同一个 ICC（每个预设最多 4 个槽位，用于极短时间内的连续切换），不再产生新的残留。命令行 `--identity-report` 可以查看每个预设的稳定身份。

已经产生的残留可以这样清理：

- 菜单栏图标 › `Clean Up Stale Display Data… (N)`：把 ResSwitch 的 ICC 移到桌面的 `ResSwitch-Cleanup-<时间>` 文件夹，删除 ColorSync 设备注册表缓存并重启相关进程；需要管理员密码。
- 或直接运行：`sudo scripts/cleanup-colorsync.sh`。

> 清空 ColorSync 设备注册表缓存后，所有显示器上自定义的色彩配置文件关联会恢复为系统默认；默认配置下无感。清理前如果虚拟屏正在使用，先点 `Close Virtual Display`。

## 构建

需要 macOS 13+、Command Line Tools（Swift 5.9+），不需要完整 Xcode。

```bash
./scripts/build-app.sh
```

产物：

```text
dist/ResSwitch.app
dist/ResSwitch-1.0.19.zip
dist/ResSwitch-1.0.19.zip.sha256
```

## 已知限制

- 依赖 macOS 私有 `CGVirtualDisplay` 接口，未来系统更新可能失效；
- 切换是“新建目标屏 → 等待稳定 → 释放旧屏”，会有一次显示拓扑变化；
- 每块虚拟屏只创建一个主模式；连续快速切换会排队或提示“正在切换”；
- 4K / 5K 的 1× 变体需要用自定义分辨率保存，内置预设不再提供全局 1× 切换；
- 宽度 ≥3840 的自定义 1× 仍可能先以半尺寸默认模式上线（例如 3840×2160 1× 先显示 1920×1080），远程采集工具可能绑定这个初始分辨率；远程 4K 请优先使用内置 4K HiDPI 或自定义 HiDPI；
- 自定义 1× 在 1.0.19 起以目标模式作为 macOS 默认模式，显示器休眠/唤醒后不会再回退到半尺寸；如果系统重建拓扑导致虚拟屏离线，仍需重新点一次预设重建。ResSwitch 不会自动覆盖你在「系统设置 › 显示器」里手动选择的缩放模式；
- 旧版本留下的 ICC 需要一次性清理（见「清理遗留的色彩配置文件」）；1.0.17 起不再产生新的残留；
- **无头部署风险**：如果这台 Mac 没有物理屏，ResSwitch 的虚拟屏就是唯一屏幕。退出/关闭后系统将没有画面，请确保有物理屏、远程工具自身虚拟屏或 SSH 等恢复手段。

更多限制和设计说明见 [docs/DETAILS.md](docs/DETAILS.md)；版本历史见 [CHANGELOG.md](CHANGELOG.md)。

## 项目结构

```text
ResSwitch/
├── Package.swift
├── Sources/
│   ├── CGVirtualDisplayBridge/      # 私有 Objective-C 类声明
│   └── ResSwitch/                   # App、菜单、控制器、预设、显示身份与清理
├── Resources/                       # Info.plist、AppIcon
├── scripts/                         # 构建与图标生成
├── docs/
│   ├── images/                      # README 截图
│   └── DETAILS.md                   # 远程使用、FAQ、技术说明
├── CHANGELOG.md
└── README.md
```

## 参考

实现时参考了这些公开项目对 `CGVirtualDisplay` 私有接口的用法：

- [displayoverride-mac](https://github.com/domdomegg/displayoverride-mac)：菜单栏 + 多分辨率虚拟屏
- [hidpify DESIGN.md](https://github.com/raeseoklee/hidpify/blob/main/DESIGN.md)：`CGVirtualDisplay` / HiDPI 行为说明
- [DeskPad](https://github.com/Stengo/DeskPad)：多模式虚拟屏与 `CGDisplayStream`

## License

个人使用项目，未附开源许可证。使用私有 API 的风险由使用者自行承担。
