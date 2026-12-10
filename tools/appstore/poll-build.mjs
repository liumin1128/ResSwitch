import { get } from "./asc.mjs";
const appId = process.argv[2] || "6845349496";
const deadline = Date.now() + 25 * 60 * 1000;
let last = "";
while (Date.now() < deadline) {
  const r = await get(`/v1/builds?filter[app]=${appId}&fields[builds]=version,processingState,uploadedDate,expired&sort=-uploadedDate&limit=5`);
  const rows = (r.json?.data || []).map(b => `build ${b.attributes.version} ${b.attributes.processingState} ${b.attributes.uploadedDate || ""}`);
  const line = rows.join(" | ") || "(no builds yet)";
  if (line !== last) { console.log(new Date().toISOString().slice(11,19), line); last = line; }
  if (rows.some(x => x.includes("VALID") || x.includes("INVALID") || x.includes("FAILED"))) break;
  await new Promise(r => setTimeout(r, 15000));
}
