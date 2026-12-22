import { page, sleep } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
await c.send("Page.navigate", { url: "https://appstoreconnect.apple.com/apps/6845349496/distribution/macos/version/inflight" });
for (let i=0;i<25;i++){ await sleep(1500); const t=await c.eval("document.body.innerText").catch(()=>""); if (t.includes("等待审核") || t.includes("可供审核")) break; }
const t = await c.eval("document.body.innerText");
console.log("state line:", (t.match(/1\.0\.17[^\n]*/g)||[]).slice(0,3).join(" | "));
console.log("has 等待审核:", t.includes("等待审核"));
const edits = await c.eval(`JSON.stringify([...document.querySelectorAll('button')].filter(b=>(b.innerText||'').trim()==='编辑').map(b=>({disabled:b.disabled})))`);
console.log("edit buttons:", edits);
await c.screenshot("/tmp/rs-final.png");
process.exit(0);
