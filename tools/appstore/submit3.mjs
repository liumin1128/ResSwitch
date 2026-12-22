import { page, sleep } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
async function clickAt(x,y){ const b={x,y,button:'left',clickCount:1};
  await c.send('Input.dispatchMouseEvent',{type:'mousePressed',...b});
  await c.send('Input.dispatchMouseEvent',{type:'mouseReleased',...b}); }
const box = await c.eval(`(() => {
  const b=[...document.querySelectorAll('button')].find(e=>(e.innerText||'').trim()==='提交以供审核');
  if(!b) return null; b.scrollIntoView({block:'center'});
  const r=b.getBoundingClientRect(); return {x:r.x+r.width/2,y:r.y+r.height/2};
})()`);
console.log("submit btn:", box);
if (box) await clickAt(box.x, box.y);
await sleep(5000);
console.log("URL:", await c.eval("location.href"));
const t = await c.eval("document.body.innerText");
console.log("TEXT:\n", t.slice(0, 1800));
console.log("dialogs:", await c.eval(`JSON.stringify([...document.querySelectorAll('dialog[open]')].map(d=>d.innerText.slice(0,400)))`));
await c.screenshot("/tmp/rs-submit3.png");
process.exit(0);
