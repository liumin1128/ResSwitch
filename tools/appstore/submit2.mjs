import { page } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
console.log("buttons:", await c.eval(`JSON.stringify([...document.querySelectorAll('button,a')].map(e=>{const r=e.getBoundingClientRect();return (e.innerText||'').trim().slice(0,24)+'@'+Math.round(r.x)+','+Math.round(r.y)}).filter(s=>!/^@/.test(s) && !/^\\$/.test(s)).slice(0,30))`));
console.log("draft section:", await c.eval(`(() => { const t=document.body.innerText; const i=t.indexOf('草稿提交'); return JSON.stringify(t.slice(i-200, i+300)); })()`));
process.exit(0);
