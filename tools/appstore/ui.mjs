// Higher-level helpers on top of cdp.mjs for App Store Connect / developer portal.
import { attach, sleep } from "./cdp.mjs";

export async function page(match) {
  const c = await attach(match);
  await c.send("Page.handleJavaScriptDialog", { accept: true }).catch(() => {});
  return c;
}

export async function waitText(c, minLen = 200, tries = 30, ms = 1000) {
  let txt = "";
  for (let i = 0; i < tries; i++) {
    txt = await c.eval("document.body ? document.body.innerText : ''").catch(() => "");
    if (txt.length >= minLen) return txt;
    await sleep(ms);
  }
  return txt;
}

export async function setValue(c, selector, value) {
  return c.eval(`(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return 'missing';
    const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    const setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
    el.focus();
    setter.call(el, ${JSON.stringify(value)});
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return el.value === ${JSON.stringify(value)} ? 'ok' : 'mismatch';
  })()`);
}

export async function realClickSel(c, selector) {
  const box = await c.eval(`(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return null;
    el.scrollIntoView({ block: 'center' });
    const r = el.getBoundingClientRect();
    if (!r.width && !r.height) return { missing: true };
    return { x: r.x + r.width / 2, y: r.y + r.height / 2 };
  })()`);
  if (!box || box.missing) return "missing";
  const base = { x: box.x, y: box.y, button: "left", clickCount: 1 };
  await c.send("Input.dispatchMouseEvent", { type: "mousePressed", ...base });
  await c.send("Input.dispatchMouseEvent", { type: "mouseReleased", ...base });
  await sleep(200);
  return "ok";
}

export async function realClickText(c, text, tag = "button,a") {
  const box = await c.eval(`(() => {
    const els = [...document.querySelectorAll(${JSON.stringify(tag)})]
      .filter(e => (e.innerText || '').trim() === ${JSON.stringify(text)});
    if (!els.length) return null;
    const el = els[els.length - 1];
    el.scrollIntoView({ block: 'center' });
    const r = el.getBoundingClientRect();
    if (!r.width && !r.height) return { missing: true };
    return { x: r.x + r.width / 2, y: r.y + r.height / 2 };
  })()`);
  if (!box || box.missing) return "missing";
  const base = { x: box.x, y: box.y, button: "left", clickCount: 1 };
  await c.send("Input.dispatchMouseEvent", { type: "mousePressed", ...base });
  await c.send("Input.dispatchMouseEvent", { type: "mouseReleased", ...base });
  await sleep(200);
  return "ok";
}

export async function setCheckbox(c, selector, on = true) {
  return c.eval(`(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return 'missing';
    if (el.checked !== ${on}) el.click();
    return el.checked;
  })()`);
}

export async function uploadFiles(c, selector, files) {
  await c.send("DOM.enable").catch(() => {});
  const { root } = await c.send("DOM.getDocument", { depth: 0 });
  const { nodeId } = await c.send("DOM.querySelector", { nodeId: root.nodeId, selector });
  if (!nodeId) return "missing";
  await c.send("DOM.setFileInputFiles", { files, nodeId });
  return "ok";
}

export { sleep };
