import { page, sleep } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
await c.send("Page.navigate", { url: "https://appstoreconnect.apple.com/apps/6845349496/distribution/info" });
for (let i=0;i<25;i++){ await sleep(1500); const t=await c.eval("document.body.innerText").catch(()=>""); if (t.includes("隐私政策")) break; }
const t = await c.eval("document.body.innerText");
const i = t.indexOf("隐私政策");
console.log("privacy block:", JSON.stringify(t.slice(Math.max(0,i-60), i+180)));
console.log("edit buttons:", await c.eval(`JSON.stringify([...document.querySelectorAll('button')].filter(b=>(b.innerText||'').trim()==='编辑').map(b=>({dis:b.disabled})))`));
await c.screenshot("/tmp/rs-info-final.png");
process.exit(0);
