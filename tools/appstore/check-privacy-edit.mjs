import { page, sleep } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
await c.send("Page.navigate", { url: "https://appstoreconnect.apple.com/apps/6845349496/distribution/privacy" });
for (let i=0;i<25;i++){ await sleep(1500); const t=await c.eval("document.body.innerText").catch(()=>""); if (t.includes("隐私政策网址")) break; }
const t = await c.eval("document.body.innerText");
const i = t.indexOf("隐私政策网址");
console.log("block:", JSON.stringify(t.slice(Math.max(0,i-120), i+160)));
console.log("edits:", await c.eval(`JSON.stringify([...document.querySelectorAll('button')].filter(b=>(b.innerText||'').trim()==='编辑').map(b=>({dis:b.disabled})))`));
process.exit(0);
