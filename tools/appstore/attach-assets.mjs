// Attach the processed build and upload screenshots via the App Store Connect API.
//   node tools/appstore/attach-assets.mjs
import { readFileSync } from "node:fs";
import { api, get } from "./asc.mjs";

const APP = "6845349496";
const VERSION = "a67a1e0e-bfc2-417f-bee9-ed79c6c9d085";
const VERSION_LOC = "c0f9a1f5-1086-4de1-85b7-ec1d9e051c75";
const SHOTS = [
  "docs/appstore/01-menu.png",
  "docs/appstore/02-custom-resolution.png",
  "docs/appstore/03-hidpi.png",
  "docs/appstore/04-local-first.png",
];

// --- 1. Attach the newest valid build -------------------------------------
const builds = await get(
  `/v1/builds?filter[app]=${APP}&fields[builds]=version,processingState,uploadedDate&sort=-uploadedDate&limit=5`
);
const build = (builds.json?.data || []).find((b) => b.attributes?.processingState === "VALID");
if (!build) {
  console.error("no VALID build yet:", JSON.stringify(builds.json?.data));
  process.exit(1);
}
console.log(`build ${build.attributes.version} (${build.id}) processingState=${build.attributes.processingState}`);

const attached = await api("PATCH", `/v1/appStoreVersions/${VERSION}`, {
  data: {
    type: "appStoreVersions",
    id: VERSION,
    relationships: { build: { data: { type: "builds", id: build.id } } },
  },
});
console.log("attach build:", attached.status, attached.ok ? "ok" : JSON.stringify(attached.json).slice(0, 400));

// --- 2. Reuse or create the APP_DESKTOP screenshot set --------------------
let set;
const existing = await get(
  `/v1/appStoreVersionLocalizations/${VERSION_LOC}/appScreenshotSets?limit=20`
);
const found = (existing.json?.data || []).find(
  (s) => s.attributes?.screenshotDisplayType === "APP_DESKTOP"
);
if (found) {
  set = found;
  console.log("reusing screenshot set", set.id);
} else {
  const created = await api("POST", "/v1/appScreenshotSets", {
    data: {
      type: "appScreenshotSets",
      attributes: { screenshotDisplayType: "APP_DESKTOP" },
      relationships: {
        appStoreVersionLocalization: {
          data: { type: "appStoreVersionLocalizations", id: VERSION_LOC },
        },
      },
    },
  });
  if (!created.ok) {
    console.error("create set failed:", created.status, JSON.stringify(created.json).slice(0, 500));
    process.exit(1);
  }
  set = created.json.data;
  console.log("created screenshot set", set.id);
}

// Clear whatever is already there so the order is deterministic.
const current = await get(`/v1/appScreenshotSets/${set.id}/appScreenshots?limit=50`);
for (const s of current.json?.data || []) {
  const del = await api("DELETE", `/v1/appScreenshots/${s.id}`);
  console.log("removed old screenshot", s.id, del.status);
}

// --- 3. Upload each PNG ---------------------------------------------------
for (const [index, path] of SHOTS.entries()) {
  const bytes = readFileSync(path);
  const fileName = path.split("/").pop();

  const created = await api("POST", "/v1/appScreenshots", {
    data: {
      type: "appScreenshots",
      attributes: { fileName, fileSize: bytes.length },
      relationships: {
        appScreenshotSet: { data: { type: "appScreenshotSets", id: set.id } },
      },
    },
  });
  if (!created.ok) {
    console.error(`screenshot ${index + 1} create failed:`, created.status, JSON.stringify(created.json).slice(0, 600));
    process.exit(1);
  }
  const shot = created.json.data;
  const ops = shot.attributes?.uploadOperations || [];
  for (const op of ops) {
    const chunk = bytes.subarray(op.offset, op.offset + op.length);
    const headers = Object.fromEntries((op.requestHeaders || []).map((h) => [h.name, h.value]));
    const res = await fetch(op.url, { method: op.method || "PUT", headers, body: chunk });
    if (!res.ok) {
      console.error(`  upload failed ${res.status}`, await res.text().catch(() => ""));
      process.exit(1);
    }
  }
  const done = await api("PATCH", `/v1/appScreenshots/${shot.id}`, {
    data: { type: "appScreenshots", id: shot.id, attributes: { uploaded: true } },
  });
  const state = done.json?.data?.attributes?.assetDeliveryState?.state;
  console.log(
    `[${index + 1}/${SHOTS.length}] ${fileName} ${bytes.length}B -> ${state || done.status}`
  );
}

const final = await get(`/v1/appScreenshotSets/${set.id}/appScreenshots?limit=50`);
console.log(
  "set now:",
  (final.json?.data || [])
    .map((s) => `${s.attributes?.fileName}:${s.attributes?.assetDeliveryState?.state}`)
    .join(", ")
);
