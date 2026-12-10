// Upload a Mac App Store .pkg through the App Store Connect API.
//
//   node tools/appstore/upload-build.mjs --pkg dist/ResSwitch-1.0.17-appstore.pkg \
//     --app 6845349496 --version 1.0.17 --build 19 [--wait]
//
// Credentials: ASC_KEY_ID / ASC_ISSUER / ASC_KEY_PATH (same defaults as asc.mjs).
import { readFileSync, statSync } from "node:fs";
import { createHash } from "node:crypto";
import { api, get, patch } from "./asc.mjs";

const argv = process.argv.slice(2);
const arg = (name, fallback) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 && argv[i + 1] ? argv[i + 1] : fallback;
};

const pkgPath = arg("pkg");
const appId = arg("app");
const version = arg("version");
const build = arg("build");
const wait = argv.includes("--wait");
const platform = arg("platform", "MAC_OS");

if (!pkgPath || !appId || !version || !build) {
  console.error("usage: upload-build.mjs --pkg <file> --app <id> --version <v> --build <b> [--wait]");
  process.exit(2);
}

const bytes = readFileSync(pkgPath);
const fileName = pkgPath.split("/").pop();
const md5 = createHash("md5").update(bytes).digest("hex");
console.log(`pkg: ${fileName}  ${bytes.length} bytes  md5=${md5}`);

// 1. Reserve the upload slot.
const created = await api("POST", "/v1/buildUploads", {
  data: {
    type: "buildUploads",
    attributes: {
      cfBundleShortVersionString: version,
      cfBundleVersion: build,
      platform,
    },
    relationships: { app: { data: { type: "apps", id: appId } } },
  },
});
if (!created.ok) {
  console.error("buildUploads failed:", created.status, JSON.stringify(created.json));
  process.exit(1);
}
const uploadId = created.json.data.id;
console.log(`buildUpload: ${uploadId} state=${created.json.data.attributes?.state?.state}`);

// 2. Declare the file and get the upload operations.
const fileRes = await api("POST", "/v1/buildUploadFiles", {
  data: {
    type: "buildUploadFiles",
    attributes: {
      fileName,
      fileSize: bytes.length,
      assetType: "ASSET",
      uti: "com.apple.pkg",
    },
    relationships: { buildUpload: { data: { type: "buildUploads", id: uploadId } } },
  },
});
if (!fileRes.ok) {
  console.error("buildUploadFiles failed:", fileRes.status, JSON.stringify(fileRes.json));
  process.exit(1);
}
const fileId = fileRes.json.data.id;
const ops = fileRes.json.data.attributes.uploadOperations || [];
console.log(`file: ${fileId}  operations=${ops.length}`);

// 3. PUT each chunk to its pre-signed URL (no Authorization header!).
for (const [i, op] of ops.entries()) {
  const chunk = bytes.subarray(op.offset, op.offset + op.length);
  const headers = Object.fromEntries((op.requestHeaders || []).map((h) => [h.name, h.value]));
  const res = await fetch(op.url, { method: op.method || "PUT", headers, body: chunk });
  console.log(`  chunk ${i + 1}/${ops.length} ${op.offset}+${op.length} -> ${res.status}`);
  if (!res.ok) {
    console.error("chunk upload failed:", res.status, await res.text().catch(() => ""));
    process.exit(1);
  }
}

// 4. Mark the file uploaded.
const done = await patch(`/v1/buildUploadFiles/${fileId}`, {
  data: { type: "buildUploadFiles", id: fileId, attributes: { uploaded: true } },
});
console.log("uploaded flag:", done.status, done.json?.data?.attributes?.assetDeliveryState?.state);

if (!wait) process.exit(0);

// 5. Poll until App Store Connect is done processing.
const deadline = Date.now() + 20 * 60 * 1000;
let last = "";
while (Date.now() < deadline) {
  const status = await get(`/v1/buildUploads/${uploadId}`);
  const state = status.json?.data?.attributes?.state?.state;
  if (state !== last) {
    last = state;
    console.log(`buildUpload state: ${state}`);
  }
  if (state === "COMPLETE" || state === "FAILED") break;
  await new Promise((r) => setTimeout(r, 15000));
}

const builds = await get(
  `/v1/builds?filter[app]=${appId}&fields[builds]=version,processingState,uploadedDate&sort=-uploadedDate&limit=5`
);
for (const b of builds.json?.data || []) {
  console.log(
    `build ${b.attributes?.version}  processingState=${b.attributes?.processingState}  uploaded=${b.attributes?.uploadedDate}`
  );
}
