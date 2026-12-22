import { page, sleep } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
await c.send("Page.navigate", { url: "https://appstoreconnect.apple.com/apps/6845349496/distribution/macos/version/inflight" });
for (let i=0;i<25;i++){ await sleep(1500); const t=await c.eval("document.body.innerText").catch(()=>""); if (t.length>1200) break; }
const t = await c.eval("document.body.innerText");
console.log("len", t.length);
const btn = await c.eval(`(() => { const b=[...document.querySelectorAll('button')].find(e=>(e.innerText||'').trim()==='添加以供审核'); return b ? {disabled:b.disabled} : 'missing'; })()`);
console.log("submit button:", JSON.stringify(btn));
const idx = t.indexOf("App 截屏");
console.log("shots:", idx >= 0 ? t.slice(idx-20, idx+10).replace(/\n/g," ") : "none");
process.exit(0);
