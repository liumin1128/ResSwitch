# ResSwitch 上架 App Store 实操记录（1.0.17 / build 19）

本文记录 **2026-12-10 首次把 ResSwitch 1.0.17 提审 App Store** 的完整过程：创建 App 记录、注册 Bundle ID、签发描述文件、沙盒构建与签名、通过 App Store Connect API 上传 pkg、填写元数据与商店素材、提交审核。照着做可以在没有 Xcode 图形界面的机器上重复一遍。

相关文档：[README](README.md) · [DETAILS](DETAILS.md) · [CHANGELOG](../CHANGELOG.md) · [隐私政策](../PRIVACY.md)

> 现状：版本状态 **等待审核（WAITING_FOR_REVIEW）**，发布方式为手动发布。

---

## 0. 关键结论

| 环节 | 做法 |
| --- | --- |
| Bundle ID | `com.liumin.resswitch`（显式 App ID，无任何 capability） |
| 构建 | `swift build -c release -Xswiftc -DAPP_STORE` |
| 签名 | Mac App Distribution + Mac Installer Distribution 两枚证书 |
| 打包 | `productbuild` + `productsign` → `dist/ResSwitch-1.0.17-appstore.pkg` |
| 上传 | App Store Connect REST API `buildUploads` → `buildUploadFiles` → `PUT` → `PATCH uploaded` |
| 元数据/截图 | API 写入文案、截图、分级、定价；隐私与合规走网页 |
| 提交 | ASC 网页「添加以供审核」→「提交以供审核」 |

---

## 1. 账号与证书

- 团队：`min liu (5JJTMSTZVG)`，个人开发者账号。
- 需要的两枚证书（App Store 分发才有）：

  | 用途 | 类型 | 本机显示名 |
  | --- | --- | --- |
  | 签 `.app` | Mac App Distribution | `3rd Party Mac Developer Application: min liu (5JJTMSTZVG)` |
  | 签 `.pkg` | Mac Installer Distribution | `3rd Party Mac Developer Installer: min liu (5JJTMSTZVG)` |

- 证书私钥放在独立钥匙串 `/tmp/asc/signing.keychain-db`（密码 `syspeek`），这样 `codesign` / `productsign` 不会弹授权框：

  ```bash
  security unlock-keychain -p syspeek /tmp/asc/signing.keychain-db
  security find-identity -v -p codesigning /tmp/asc/signing.keychain-db   # 应看到 2 valid identities
  ```

- 描述文件：门户 → Profiles → `+` → **Mac App Store Connect** → App ID `ResSwitch` → 勾选 Mac App Distribution 证书 → 命名 `ResSwitch Mac App Store`。
  下载后放到 `build/ResSwitch_Mac_App_Store.provisionprofile`（该目录与 `.pkg` 已在 `.gitignore` 中）。

## 2. 沙盒适配：只改一处

`CGVirtualDisplay` 在 App Sandbox 下**可以正常创建和切换虚拟屏**（本机 macOS 27.2.1 实测：1080p / 2K / 4K HiDPI 均通过，`--set-mode` 子进程也能工作）。

唯一不兼容的是「Clean Up Stale Display Data…」：它用 `NSAppleScript` 申请管理员权限、写 `/Library/ColorSync`、`killall` 系统守护进程，沙盒里做不到。因此加了编译开关：

```swift
static var isAvailable: Bool {
    #if APP_STORE
    return false
    #else
    return true
    #endif
}
```

菜单项与启动日志都按 `isAvailable` 开关，App Store 版本看不到这一项。1.0.17 起每个预设使用稳定身份，本来也不会再累积残留配置。

`Resources/Info.plist` 另外加了：

```xml
<key>ITSAppUsesNonExemptEncryption</key>
<false/>
```

免去每次上传都被问出口合规。

## 3. 构建与打包

一条命令（脚本见 `scripts/build-appstore.sh`）：

```bash
./scripts/build-appstore.sh
# → build/ResSwitch.app
# → dist/ResSwitch-1.0.17-appstore.pkg
```

脚本做的事：

1. `swift build -c release -Xswiftc -DAPP_STORE`；
2. 组装 `.app`，拷 `Info.plist`、`AppIcon.icns`，嵌入 `embedded.provisionprofile`；
3. 用 `appstore.entitlements` 签名（三项必需）：

   ```xml
   <key>com.apple.application-identifier</key><string>5JJTMSTZVG.com.liumin.resswitch</string>
   <key>com.apple.developer.team-identifier</key><string>5JJTMSTZVG</string>
   <key>com.apple.security.app-sandbox</key><true/>
   ```

4. `productbuild` 出未签名 pkg，再把钥匙串临时加进搜索列表后 `productsign`。

> `productbuild` / `productsign` 不认 `--keychain`，必须临时改搜索列表，脚本里用 `trap` 恢复了。

验证：

```bash
codesign -d --entitlements :- build/ResSwitch.app
pkgutil --check-signature dist/ResSwitch-1.0.17-appstore.pkg
```

用 Mac App Store 描述文件签出来的包**在本机启动会失败**（`RBSRequestErrorDomain Code=5`、`NSPOSIXErrorDomain 163`），这是正常的，不代表包坏了。要验证运行时行为，用 ad-hoc + 只带 `app-sandbox` 的临时签名：

```bash
codesign --force --sign - --options runtime --entitlements /tmp/sandbox.entitlements build/ResSwitch.app
open build/ResSwitch.app
```

## 4. 上传构建

App Store Connect API 密钥：`~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8`，环境变量 `ASC_KEY_ID` / `ASC_ISSUER` / `ASC_KEY_PATH` 由 `tools/appstore/asc.mjs` 读取。

```bash
node tools/appstore/upload-build.mjs \
  --pkg dist/ResSwitch-1.0.17-appstore.pkg \
  --app 6845349496 --version 1.0.17 --build 19 \
  --wait
```

四步与坑（与 SysPeek 文档一致，这里再确认一遍）：

1. `POST /v1/buildUploads`，`cfBundleShortVersionString` / `cfBundleVersion` / `platform` 三个字段必填；
2. `POST /v1/buildUploadFiles`，`uti` 用 `com.apple.pkg`，拿到 `uploadOperations`；
3. 对预签名 URL `PUT` 原始字节，**不要带 Authorization**；
4. `PATCH /v1/buildUploadFiles/<fileId>` `{uploaded:true}`——注意是 **file**，不是 `buildUploads`（后者返回 403）。

本次 20 秒内 `processingState` 变为 `VALID`（build 号必须递增，重复会报 ITMS-90189）。

## 5. 元数据（API）

```bash
node tools/appstore/fill-metadata.mjs
```

写入的内容：

| 字段 | 值 |
| --- | --- |
| 版本号 / 版权 / 发布方式 | `1.0.17` / `© 2026 liumin` / 手动发布 |
| 名称 / 副标题 | `ResSwitch` / `菜单栏虚拟显示器，一键切换` |
| 关键词 | `虚拟显示器,分辨率,菜单栏,远程桌面,HiDPI,扩展屏,4K,5K,带鱼屏,投屏,显示器,监视器` |
| 推广文本 | 菜单栏里的虚拟显示器……不联网、不收集任何数据。 |
| 描述 | 一键切换 / 自定义分辨率 / 轻安全 / 说明 四段 |
| 技术支持、营销网址 | `https://github.com/liumin1128/ResSwitch` |
| 主要类别 | 工具（`UTILITIES`） |
| 内容版权 | 否，不使用第三方内容 |
| 审核备注 | 纯菜单栏应用如何打开界面 + 沙盒裁剪说明，无需登录 |

审核联系人沿用团队已有信息（刘敏 / 邮箱 / 手机号）；`demoAccountRequired` 必须为 `false`，否则审核员会找你要测试账号。

## 6. 商店素材

4 张 2880×1800 截图（App Store 允许 2880×1800 / 2560×1600 / 1440×900 / 1280×800）：

| 文件 | 内容 |
| --- | --- |
| `docs/appstore/01-menu.png` | 菜单总览：5 个预设 + 自定义入口 |
| `docs/appstore/02-custom-resolution.png` | 新建自定义分辨率对话框 |
| `docs/appstore/03-hidpi.png` | 1× 与 HiDPI 2× 的像素 / 逻辑尺寸对比 |
| `docs/appstore/04-local-first.png` | 本地优先、唯一屏保护 |

生成方式：`tools/appstore/make-shots.py`，以 `docs/images/` 里真实的 2× 界面截图为素材，画在深色渐变背景上（Pillow 画半透明必须先在独立图层画再 `alpha_composite`，否则会把 alpha 覆盖成不透明白块）。

上传走 API（`tools/appstore/attach-assets.mjs`）：`appScreenshotSets` 选 `APP_DESKTOP` → `appScreenshots` → `PUT` → `PATCH uploaded:true`。

## 7. 网页里点掉的部分

这些没有 API，只能点：

- **年龄分级**：7 步问卷，全部选「否 / 无」→ 4+（172 个国家或地区）。注意每步的「下一步」在答题前是灰的，要逐题点「否」。
- **App 隐私**：开始 →「否，我们不会从此 App 中收集数据」→ 保存 → 发布（弹窗里再确认一次）。
- **App 合规**：安全评估「否」、AIGC「否」；DSA 继承账号的「非交易商」。
- **价格**：添加定价 → 价格点 `$0.00` → 下一步（全部地区 0.00）→ 确认；供应范围保持「所有 175 个国家或地区」。

## 8. 提交

1. 版本页 →「添加以供审核」→ 版本变成「可供审核」，页面底部出现草稿提交；
2. 「提交以供审核」→ 确认 → 状态变 **等待审核**，最多 48 小时出结果（节假日更久）；
3. 发布方式为**手动发布**，通过后需要到 ASC 点发布。

## 9. 风险与待办

- **私有 API**：虚拟屏依赖 `CGVirtualDisplay`，属于非公开接口。审核可能以 2.5.1 为由拒绝；若被拒，可尝试申诉说明用途（与 BetterDisplay 等同类工具一致），或改为不依赖私有接口的方案。
- **隐私政策 URL**：当前指向仓库首页，仓库里已写好 `PRIVACY.md`；push 之后应改成
  `https://github.com/liumin1128/ResSwitch/blob/main/PRIVACY.md`。
- **Apple 芯片限定**：当前只出 arm64 包，描述里已说明。

## 10. 检查表

```text
□ Bundle ID 已注册（显式，无 capability）
□ Mac App Distribution / Mac Installer Distribution 证书有效
□ Mac App Store Connect 描述文件已下载到 build/
□ ./scripts/build-appstore.sh 通过，pkgutil --check-signature 正常
□ upload-build.mjs 上传并等到 processingState = VALID
□ 版本页选中构建版本
□ 文案 / 关键词 / 支持网址 / 版权 已填
□ 4 张 2880×1800 截图已上传且顺序正确
□ 年龄分级 4+、App 隐私「未收集数据」已发布
□ 中国大陆安全评估 / AIGC 均为「否」，DSA 非交易商
□ 价格免费、供应范围全部地区
□ 审核备注 + 联系人，需要登录 = 否
□ 添加以供审核 → 提交以供审核 → 等待审核
□ 通过后手动发布
```

## 11. 工具清单

| 文件 | 作用 |
| --- | --- |
| `tools/appstore/cdp.mjs` | 极简 CDP 客户端（自动处理「离开此网站」对话框、超时重连、截图） |
| `tools/appstore/ui.mjs` | 按文本点击、真实鼠标事件、填 React 输入框、上传文件 |
| `tools/appstore/asc.mjs` | App Store Connect API 客户端（ES256 JWT + GET/POST/PATCH） |
| `tools/appstore/upload-build.mjs` | buildUploads → 上传 → 标记完成 → 轮询 |
| `tools/appstore/fill-metadata.mjs` | 一次写入版本信息、文案、类别、审核备注 |
| `tools/appstore/attach-assets.mjs` | 关联构建 + 上传截图 |
| `tools/appstore/make-shots.py` | 把界面截图排版成 2880×1800 商店截图 |
| `scripts/build-appstore.sh` | 沙盒构建、签名、打 pkg |
