# ResSwitch 隐私政策 · Privacy Policy

最后更新：2026-12-10 · Last updated: 2026-12-10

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

ResSwitch 只在本机保存你创建的自定义分辨率（名称、像素宽高、是否 HiDPI）与少量界面偏好，存放在 macOS 的用户偏好存储（`UserDefaults`）中。卸载 App 即随之移除。

### 管理员权限

直发版提供一个可选的「清理 ColorSync 残留配置」维护功能，它会请求管理员密码来移动旧版本遗留的颜色配置文件。App Store 版本运行在 App Sandbox 中，不包含该功能，也不会请求任何管理员权限。

### App Store 版本说明

App Store 版本运行在 App Sandbox 中，仅使用系统接口创建虚拟显示器，不读取其他 App 的数据。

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

ResSwitch stores only the custom resolutions you create (name, pixel size, HiDPI flag) and a few UI preferences in macOS `UserDefaults`. Removing the app removes them.

### Administrator privileges

The direct-download build offers an optional ColorSync cleanup action that asks for an administrator password. The App Store build runs in the App Sandbox, does not include that action, and never requests administrator privileges.

### App Store build

The App Store build runs sandboxed and only uses system interfaces to create virtual displays. It does not read data from other apps.

### Contact

For privacy questions, please open an issue at [GitHub Issues](https://github.com/liumin1128/ResSwitch/issues).
