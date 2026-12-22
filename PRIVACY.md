# ResSwitch 隐私政策 · Privacy Policy

最后更新：2026-12-22 · Last updated: 2026-12-22

## 简体中文

ResSwitch 是一款运行在 macOS 菜单栏的虚拟显示器工具。隐私原则只有一句话：**你的数据留在你的 Mac 上。**

### 我们不收集任何数据

- 不收集个人身份信息（姓名、邮箱、电话号码、设备标识符等）。
- 不收集使用行为、崩溃日志或诊断数据。
- 不使用任何第三方分析、广告或跟踪 SDK。
- App 没有账号系统，无需注册或登录。

### App 不发起网络请求

ResSwitch 通过 macOS 的 CoreGraphics 接口在本机创建与管理虚拟显示器，不访问任何服务器。App 内不包含联网代码，也不会上传屏幕内容、窗口标题或显示器信息。

### 屏幕内容

虚拟显示器由系统（WindowServer）渲染。ResSwitch 不截屏、不录屏、不读取窗口内容，也不请求「屏幕录制」或「辅助功能」权限。

### 本地保存的内容

ResSwitch 在本机的 `UserDefaults` 中保存自定义分辨率、上次成功应用的预设、虚拟屏标识的选择和少量界面偏好。主动关闭虚拟屏会清除用于下次启动的预设记录。登录自启由 macOS 管理，可在应用菜单或系统设置中关闭。

使用「仅保留虚拟屏」时，应用会在本机应用支持目录用同一份临时文件记录待恢复屏幕的编号、厂商和型号代码、桌面尺寸、排列坐标、随机生成的操作标识和可用的系统启动会话标识。恢复成功或确认系统已重启后清除。恢复快捷键使用系统快捷键注册接口，不记录输入内容。

### 管理员权限

从 1.0.21 起，直发版和 App Store 版均不请求管理员权限。

### App Store 版本说明

App Store 版本运行在 App Sandbox 中，使用系统接口管理显示器，不读取其他 App 的数据。

### 联系我们

如有隐私相关疑问，请通过 [GitHub Issues](https://github.com/liumin1128/ResSwitch/issues) 联系我们。

---

## English

ResSwitch is a virtual display utility that lives in your macOS menu bar. Our privacy principle is simple: **your data stays on your Mac.**

### We collect nothing

- No personal data (name, email, phone number, device identifiers).
- No usage data, crash logs or diagnostics.
- No third-party analytics, advertising or tracking SDKs.
- No accounts, no sign-up, no sign-in.

### No network access

ResSwitch creates and manages virtual displays locally through CoreGraphics. The app contains no networking code, and never uploads screen contents, window titles or display information.

### Screen contents

Virtual displays are rendered by the system (WindowServer). ResSwitch does not take screenshots, record the screen, read window contents, or request Screen Recording or Accessibility permissions.

### Data stored on your Mac

ResSwitch stores your custom resolutions, last successful preset, virtual display identity preferences and a few interface settings locally in macOS `UserDefaults`. Closing the virtual display clears the preset used for startup. macOS manages the optional login item. You can turn it off in the app menu or in System Settings.

When you choose Virtual Display Only, ResSwitch saves the display numbers, vendor and model codes, desktop sizes, positions, a random recovery token and the current boot session ID (if available) in local Application Support. It clears this record after recovery or when it detects a reboot. The restore shortcut uses system hotkey registration and does not log keystrokes.

### Administrator privileges

Starting with version 1.0.21, neither the direct-download build nor the App Store build requests administrator privileges.

### App Store build

The App Store build runs sandboxed and uses system interfaces to manage displays. It does not read data from other apps.

### Contact

For privacy questions, please open an issue at [GitHub Issues](https://github.com/liumin1128/ResSwitch/issues).
