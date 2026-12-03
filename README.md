# ResSwitch

<p align="center">
  <img src="docs/images/hero.png" width="960" alt="ResSwitch — macOS 菜单栏虚拟显示器切换工具">
</p>

<p align="center">
  <strong>macOS 菜单栏里的虚拟显示器分辨率切换工具</strong><br>
  一键创建 720p / 1080p / 2K / 4K / 5K / iPad Pro / MacBook Pro 15″ / MacBook Pro 16″ / 带鱼屏虚拟屏，<br>
  或保存任意命名自定义分辨率。不接管物理显示器，不改系统设置，不联网。
</p>

<p align="center">
  <a href="https://github.com/liumin1128/ResSwitch/releases/latest"><img src="https://img.shields.io/github/v/release/liumin1128/ResSwitch?label=download" alt="下载最新版"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-success" alt="Apple Silicon">
</p>

> A tiny macOS menu bar utility for switching virtual display resolutions — from 720p to 5K, plus named custom sizes.
>
> **最新版本 1.0.12**：自定义分辨率菜单标题精简为 `名称 · 像素宽高 · HiDPI`，不再显示 `2× → 1440×900` 的逻辑尺寸。详见 [CHANGELOG](CHANGELOG.md)。

## 为什么用它

远程桌面、串流和远程开发常常需要“屏幕分辨率和客户端一致”：

- 客户端是 4K，但 Mac 的物理屏只有 1080p；
- 物理屏不能改分辨率，或者改了会影响本地窗口布局；
- 临时需要 2K、带鱼屏或竖屏，系统设置里又没有合适的模式。

ResSwitch 只在需要时创建一块虚拟显示器，按客户端需要的像素工作，用完随时释放。它不会修改物理显示器的分辨率，也不会关闭物理屏。

典型例子是 15 英寸 MacBook Pro（2016–2019）：原生屏是 2880×1800，macOS 默认“看起来像 1440×900”。远程时如果虚拟屏设成 2880×1800 1×，像素对上了但 UI 只有一半大；设成 1440×900 1×，UI 正常但远程端要放大 2 倍，画面就糊了。只有 **2880×1800 的 2×** 能同时做到：输出给远程端 2880×1800 像素，桌面逻辑尺寸仍是 1440×900。

## 功能

- **9 个内置预设 + 命名自定义分辨率**：覆盖 720p 到 5K，以及 iPad Pro、MacBook Pro 15″/16″、Ultrawide。
- **自定义分辨率菜单**：`Custom Resolutions` 二级菜单保存名称、客户端像素和 HiDPI；点击即应用，支持编辑和删除。
- **两种缩放**：`2×` 原生 HiDPI（4K / 5K / iPad / MacBook Pro 15″ / MacBook Pro 16″ / 尺寸合适的自定义屏），或 `1×` 点对点。
- **菜单栏常驻**：无 Dock 图标；点击预设即可创建或切换。
- **安全释放**：退出 App 自动释放；虚拟屏是唯一在线屏时，关闭/退出前会二次确认。
- **只读诊断**：`--list` 查看当前显示器和模式；`--selftest` / `--selftest-custom` 创建测试屏并自动释放。
- **本地优先**：不联网、不请求辅助功能/屏幕录制、不收集任何数据。

## 界面

<p align="center">
  <img src="docs/images/menu.png" width="300" alt="菜单栏预设菜单">&nbsp;&nbsp;
  <img src="docs/images/custom-resolution.png" width="540" alt="自定义分辨率对话框">
</p>

## 预设

默认 `Scale › 2×`（作用于 4K / 5K / iPad / MacBook Pro 15″ / MacBook Pro 16″，以及尺寸合适的自定义屏；其余为 1×）：

| 预设 | 客户端像素 | 2× 逻辑尺寸 |
| --- | ---: | ---: |
| 720p | 1280×720 | —（1×） |
| 1080p | 1920×1080 | —（1×） |
| 2K | 2560×1440 | —（1×） |
| 4K | 3840×2160 | 1920×1080 |
| 5K | 5120×2880 | 2560×1440 |
| iPad Pro 2018 | 2732×2048 | 1366×1024 |
| MacBook Pro 15″ | 2880×1800 | 1440×900 |
| MacBook Pro 16″ | 3456×2234 | 1728×1117 |
| Ultrawide | 3440×1440 | —（1×） |
| 自定义（命名保存） | 1024–7680 × 720–4320 | 1024×720 起（像素需 ≥2048×1440） |

`MacBook Pro 15″` 预设的 2× 逻辑尺寸正好是 15 英寸面板的默认观感 1440×900。远程端是 2880×1800 的 MacBook Pro 时选它，画面 1:1，UI 大小也正常。

切换到 `Scale › 1×` 后，所有预设都按帧缓冲 1:1 运行。4K 还可以在「系统设置 › 显示器」里调整为 1680×945、1600×900、1440×810、1280×720 等 2× 观感尺寸。

> ResSwitch 匹配的是“客户端像素”：远程端按表中的像素推流时，画面刚好铺满。

## 安装

1. 从 [Releases](https://github.com/liumin1128/ResSwitch/releases/latest) 下载最新的 `ResSwitch-1.0.12.zip`
2. 解压，把 `ResSwitch.app` 拖进「应用程序」
3. 双击打开

App 使用 ad-hoc 签名，没有经过 Apple 公证。首次打开若提示“无法验证开发者”或“已损坏”，任选一种方式放行：

- **系统设置**：先双击一次，看到提示后点「完成」，再到「系统设置 › 隐私与安全性」点「仍要打开」。
- **终端**：

  ```bash
  xattr -dr com.apple.quarantine "/Applications/ResSwitch.app"
  ```

要求 macOS 13+，当前构建为 Apple Silicon（arm64）。

## 使用

1. 打开 ResSwitch，菜单栏会出现一个显示器图标。
2. 点图标，选择内置预设；或打开 `Custom Resolutions` 二级菜单，点击已保存的自定义分辨率。2880×1800 的 15 英寸 MacBook Pro 客户端直接选 `MacBook Pro 15″`。
3. 点 `New Custom Resolution…` 可新建：填写名称、客户端像素宽高，按需勾选 `HiDPI (2×)`。
4. 等待 2–4 秒，虚拟屏创建完成，当前预设或自定义分辨率打勾。
5. 再点其他预设即可切换；`Edit Custom Resolution` / `Remove Custom Resolution` 可修改或删除已保存项；点 `Close Virtual Display` 释放。
6. 如果虚拟屏是当前唯一的屏幕，关闭或退出前会先弹出确认。

启动 App 本身**不会**立刻创建虚拟屏；第一次点预设时才创建。

<details>
<summary>菜单结构</summary>

```text
On · 15-inch MacBook Pro · 2880×1800
────────────────────────
    720p · 1280×720
    1080p · 1920×1080
    2K · 2560×1440
    4K · 3840×2160
    5K · 5120×2880
    iPad Pro 2018 · 2732×2048
    MacBook Pro 15″ · 2880×1800
    MacBook Pro 16″ · 3456×2234
    Ultrawide · 3440×1440
Custom Resolutions  ▸
  ✓ 15-inch MacBook Pro · 2880×1800 · HiDPI
    ────────────────────
    New Custom Resolution…
    Edit Custom Resolution ▸
    Remove Custom Resolution ▸
────────────────────────
Scale
    1×
  ✓ 2×
────────────────────────
Close Virtual Display
────────────────────────
Quit ResSwitch
```

</details>

## 自定义分辨率

`Custom Resolutions` 二级菜单保存用户命名的客户端分辨率。菜单里点击一项会直接应用；`New Custom Resolution…` 新建，`Edit Custom Resolution` 修改，`Remove Custom Resolution` 删除。

新建/编辑对话框填写：

- **Name**：在菜单和远程工具显示器列表中显示的名称；
- **Width / Height**：客户端像素，宽 **1024–7680**、高 **720–4320**；
- **HiDPI (2×)**：逻辑尺寸 = 像素尺寸 ÷ 2，UI 按半尺寸渲染；最小 2048×1440，且宽高必须是偶数。

例如名称 `15-inch MacBook Pro`、2880×1800、勾选 2× → 远程端收到 2880×1800 像素，桌面看起来像 1440×900。对话框会实时预览 `Looks like 1440×900 pt · 2880×1800 px backing`。

- **1×**：逻辑尺寸 = 像素尺寸，最直接的点对点；最小 1024×720；
- 菜单标题只显示 `名称 · 像素宽高 · HiDPI`（2×）或 `名称 · 像素宽高`（1×），不再显示 `2× → 1440×900` 这类逻辑尺寸；
- 名称不能为空、最长 40 个字符，且不能与已有自定义分辨率重名；
- 自定义项保存在偏好设置中，重启后仍在；删除只移除菜单项，不会关闭当前虚拟屏；
- 新建或编辑保存后会立即应用该分辨率；之后在菜单里点击该项可再次切换；
- 应用自定义分辨率时会把全局 `Scale` 切到该项保存的 1×/2×；之后仍可用 `Scale` 菜单在 1×/2× 间切换，尺寸不支持 2× 时会提示；
- 适合带鱼屏、竖屏或远程端特殊分辨率；远程端选择 `ResSwitch · <name>` 即可。

## 配合远程工具

ResSwitch 创建的是标准 macOS 虚拟显示器。远程工具（如 UU 远程、Sunshine、Moonlight）只要支持多显示器，就能在它的显示器列表里看到：

```text
ResSwitch · 1080p
ResSwitch · 4K
ResSwitch · MacBook Pro 15″
ResSwitch · 15-inch MacBook Pro
```

在远程端选择对应的虚拟屏即可。若远程工具自己也会维护虚拟屏，创建或切换时画面可能闪一下、短暂重连，属于正常现象。

完整的远程使用说明、常见问题和技术细节见 **[docs/DETAILS.md](docs/DETAILS.md)**。

## 命令行

```bash
./ResSwitch.app/Contents/MacOS/ResSwitch --version
./ResSwitch.app/Contents/MacOS/ResSwitch --list
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest mbp15
./ResSwitch.app/Contents/MacOS/ResSwitch --selftest-custom 2880 1800
```

`--list` 只读，不会创建虚拟屏；`--selftest` / `--selftest-custom` 会短暂创建一块测试屏，然后自动释放。自定义自检使用当前保存的 `Scale` 设置。

## 构建

需要 macOS 13+、Command Line Tools（Swift 5.9+），不需要完整 Xcode。

```bash
./scripts/build-app.sh
```

产物：

```text
dist/ResSwitch.app
dist/ResSwitch-1.0.12.zip
```

## 已知限制

- 依赖 macOS 私有 `CGVirtualDisplay` 接口，未来系统更新可能失效；
- 切换是“新建目标屏 → 等待稳定 → 释放旧屏”，会有一次显示拓扑变化；
- 每块虚拟屏只创建一个主模式；连续快速切换会排队或提示“正在切换”；
- 不处理睡眠唤醒后的自动恢复，唤醒后重新点一次预设即可；
- **无头部署风险**：如果这台 Mac 没有物理屏，ResSwitch 的虚拟屏就是唯一屏幕。退出/关闭后系统将没有画面，请确保有物理屏、远程工具自身虚拟屏或 SSH 等恢复手段。

更多限制和设计说明见 [docs/DETAILS.md](docs/DETAILS.md)；版本历史见 [CHANGELOG.md](CHANGELOG.md)。

## 项目结构

```text
ResSwitch/
├── Package.swift
├── Sources/
│   ├── CGVirtualDisplayBridge/      # 私有 Objective-C 类声明
│   └── ResSwitch/                   # App、菜单、控制器、预设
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
