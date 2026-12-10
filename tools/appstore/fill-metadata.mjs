// Fill ResSwitch's App Store metadata through the App Store Connect API.
//   node tools/appstore/fill-metadata.mjs [--privacy-url URL]
import { api, get } from "./asc.mjs";

const APP = "6845349496";
const APP_INFO = "c457adb1-8bf3-465c-972f-29571c5588cd";
const APP_INFO_LOC = "7d968a49-8c12-4d36-b136-87b7b2dd8d97";
const VERSION = "a67a1e0e-bfc2-417f-bee9-ed79c6c9d085";
const VERSION_LOC = "c0f9a1f5-1086-4de1-85b7-ec1d9e051c75";

const argv = process.argv.slice(2);
const privacyUrl =
  argv[argv.indexOf("--privacy-url") + 1] ||
  process.env.PRIVACY_URL ||
  "https://github.com/liumin1128/ResSwitch";

const subtitle = "菜单栏虚拟显示器，一键切换";
const promotionalText =
  "菜单栏里的虚拟显示器：1080p / 2K / 4K / 5K / 带鱼屏一键切换，支持任意命名自定义分辨率与 HiDPI。不接管物理屏、不改系统设置、不联网、不收集任何数据。";
const keywords =
  "虚拟显示器,分辨率,菜单栏,远程桌面,HiDPI,扩展屏,4K,5K,带鱼屏,投屏,显示器,监视器";

const description = `ResSwitch 是一个常驻菜单栏的小工具：需要时给 Mac 加一块虚拟显示器，让远程桌面、串流、远程开发时的画面分辨率和客户端对上。它不接管物理显示器，也不修改系统设置。

■ 一键切换
· 1080p · 1920×1080
· 2K · 2560×1440
· 4K · 3840×2160 · HiDPI
· 5K · 5120×2880 · HiDPI
· Ultrawide · 3440×1440
点一下菜单项即可创建或切换，当前使用的分辨率会打勾，菜单顶部显示当前状态。4K / 5K 固定使用 HiDPI，不需要再去系统设置里调缩放。

■ 自定义分辨率
需要 720p、iPad Pro、15 / 16 英寸 MacBook Pro，或者竖屏、带鱼屏时，把尺寸存成自定义项：
· 名称最长 40 个字符，显示在菜单和远程工具的显示器列表里
· 尺寸范围 1024×720 – 7680×4320
· 可勾选 HiDPI（2×）：像素给远程端，逻辑尺寸给桌面
例如名称 15-inch MacBook Pro、2880×1800、勾选 HiDPI：远程端收到 2880×1800 像素，桌面看起来像 1440×900，两边都对。

■ 轻、安全
· 原生 Swift + AppKit，零第三方依赖，包体不到 1 MB
· 只在需要时创建虚拟屏，启动 App 不会立刻建屏
· 退出 App 自动释放；虚拟屏是唯一在线屏时，关闭与退出前会二次确认
· 不接管物理屏、不关闭物理屏、不修改物理屏分辨率
· 不联网，不收集、不上传任何数据

■ 说明
· 要求 macOS 13 或更高版本，当前版本面向 Apple 芯片
· 切换会重建虚拟屏，属于一次显示拓扑变化，画面可能闪一下
· 首次启动不创建虚拟屏，也不申请任何权限
· 远程工具本身也要按相同像素采集，才能做到严格 1:1`;

const reviewNotes = `ResSwitch 是一个纯菜单栏应用（LSUIElement = true），没有 Dock 图标，也没有主窗口。

审核时如何打开界面：
1. 安装并启动后，在屏幕右上角菜单栏找到 ResSwitch 图标（一个显示器形状的图标）。
2. 左键点击图标：打开菜单，里面是 1080p / 2K / 4K / 5K / Ultrawide 五个预设，以及 Custom Resolutions 子菜单。
3. 点任意预设：创建一块对应分辨率的虚拟显示器，当前项会打勾。
4. Custom Resolutions › New Custom Resolution…：打开新建对话框（名称、宽高、HiDPI）。
5. 关闭与退出：菜单里的 Close Virtual Display / Quit ResSwitch。

说明：
· App Store 版本运行在 App Sandbox 中，按沙盒限制移除了「清理 ColorSync 残留配置」这一需要管理员权限的维护功能；核心的虚拟屏创建与切换不受影响。
· 应用不联网、不收集数据、无需登录，因此没有测试账号。
· 首次启动不弹窗、不申请任何权限。
· 图标与截图均来自本构建。`;

async function patch(path, body) {
  const r = await api("PATCH", path, body);
  console.log(r.status, path.split("?")[0]);
  if (!r.ok) console.log("   ", JSON.stringify(r.json?.errors || r.json).slice(0, 500));
  return r;
}

// 1. Version: number, copyright, manual release.
await patch(`/v1/appStoreVersions/${VERSION}`, {
  data: {
    type: "appStoreVersions",
    id: VERSION,
    attributes: {
      versionString: "1.0.17",
      copyright: "© 2026 liumin",
      releaseType: "MANUAL",
    },
  },
});

// 2. Version localization: listing copy.
await patch(`/v1/appStoreVersionLocalizations/${VERSION_LOC}`, {
  data: {
    type: "appStoreVersionLocalizations",
    id: VERSION_LOC,
    attributes: {
      description,
      keywords,
      promotionalText,
      supportUrl: "https://github.com/liumin1128/ResSwitch",
      marketingUrl: "https://github.com/liumin1128/ResSwitch",
    },
  },
});

// 3. App info localization: name, subtitle, privacy policy.
await patch(`/v1/appInfoLocalizations/${APP_INFO_LOC}`, {
  data: {
    type: "appInfoLocalizations",
    id: APP_INFO_LOC,
    attributes: {
      name: "ResSwitch",
      subtitle,
      privacyPolicyUrl: privacyUrl,
    },
  },
});

// 4. Content rights.
await patch(`/v1/apps/${APP}`, {
  data: {
    type: "apps",
    id: APP,
    attributes: { contentRightsDeclaration: "DOES_NOT_USE_THIRD_PARTY_CONTENT" },
  },
});

// 5. Primary category: Utilities.
await patch(`/v1/appInfos/${APP_INFO}`, {
  data: {
    type: "appInfos",
    id: APP_INFO,
    relationships: {
      primaryCategory: { data: { type: "appCategories", id: "UTILITIES" } },
    },
  },
});

// 6. Review details (contact + notes + no demo account).
const existing = await get(`/v1/appStoreVersions/${VERSION}/appStoreReviewDetail`);
if (existing.status === 200 && existing.json?.data?.id) {
  const id = existing.json.data.id;
  await patch(`/v1/appStoreReviewDetails/${id}`, {
    data: {
      type: "appStoreReviewDetails",
      id,
      attributes: {
        contactFirstName: "敏",
        contactLastName: "刘",
        contactPhone: "+86 18629974148",
        contactEmail: "970568830@qq.com",
        demoAccountRequired: false,
        notes: reviewNotes,
      },
    },
  });
} else {
  const r = await api("POST", "/v1/appStoreReviewDetails", {
    data: {
      type: "appStoreReviewDetails",
      attributes: {
        contactFirstName: "敏",
        contactLastName: "刘",
        contactPhone: "+86 18629974148",
        contactEmail: "970568830@qq.com",
        demoAccountRequired: false,
        notes: reviewNotes,
      },
      relationships: {
        appStoreVersion: { data: { type: "appStoreVersions", id: VERSION } },
      },
    },
  });
  console.log(r.status, "create appStoreReviewDetails");
  if (!r.ok) console.log("   ", JSON.stringify(r.json?.errors || r.json).slice(0, 500));
}

// 7. Read back.
const check = await get(
  `/v1/appStoreVersions/${VERSION}?include=appStoreVersionLocalizations,appStoreReviewDetail`
);
const loc = (check.json?.included || []).find((x) => x.type === "appStoreVersionLocalizations");
console.log("\nversion:", check.json?.data?.attributes?.versionString,
  "| releaseType:", check.json?.data?.attributes?.releaseType);
console.log("keywords len:", [...(loc?.attributes?.keywords || "")].length);
console.log("description len:", [...(loc?.attributes?.description || "")].length);
console.log("supportUrl:", loc?.attributes?.supportUrl);
