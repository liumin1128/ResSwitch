import { page, sleep } from "./ui.mjs";
const c = await page("appstoreconnect.apple.com");
const y = await c.eval(`(() => { const t=document.body.innerText; const i=t.indexOf('App 截屏'); return i; })()`);
// scroll to screenshots area and screenshot
await c.eval(`(() => {
  const imgs=[...document.querySelectorAll('img')].filter(i=>/png|jpe?g/i.test(i.src));
  if (imgs.length) imgs[0].scrollIntoView({block:'center'});
})()`);
await sleep(1500);
console.log("img count:", await c.eval(`[...document.querySelectorAll('img')].filter(i=>/png|jpe?g/i.test(i.src)).length`));
console.log("natural sizes:", await c.eval(`JSON.stringify([...document.querySelectorAll('img')].filter(i=>/png|jpe?g/i.test(i.src)).map(i=>i.naturalWidth+'x'+i.naturalHeight).slice(0,6))`));
await c.screenshot("/tmp/rs-shots.png");
process.exit(0);
