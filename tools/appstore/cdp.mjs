// Minimal Chrome DevTools Protocol client.
// Node 22+ (global WebSocket). Usage:
//   const cdp = await CDP.attach();          // first page target
//   const cdp = await CDP.attach(/appstoreconnect/);
//   await cdp.eval("document.title")
//   await cdp.screenshot("/tmp/shot.png")

import { writeFileSync } from "node:fs";

const HTTP = process.env.CDP_HTTP || "http://127.0.0.1:9222";

export async function json(path) {
  const res = await fetch(HTTP + path);
  if (!res.ok) throw new Error(`${path} -> ${res.status}`);
  return res.json();
}

export class CDP {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.listeners = new Map();
    this.closed = false;
    ws.addEventListener("message", (ev) => this.#onMessage(ev.data));
    ws.addEventListener("close", () => {
      this.closed = true;
      for (const { reject, timer } of this.pending.values()) {
        clearTimeout(timer);
        reject(new Error("CDP socket closed"));
      }
      this.pending.clear();
    });
  }

  #onMessage(data) {
    let msg;
    try {
      msg = JSON.parse(typeof data === "string" ? data : Buffer.from(data).toString());
    } catch {
      return;
    }
    if (msg.id) {
      const entry = this.pending.get(msg.id);
      if (!entry) return;
      this.pending.delete(msg.id);
      clearTimeout(entry.timer);
      if (msg.error) entry.reject(new Error(`${entry.method}: ${msg.error.message}`));
      else entry.resolve(msg.result);
      return;
    }
    const handlers = this.listeners.get(msg.method);
    if (handlers) for (const fn of handlers) fn(msg.params);
  }

  on(method, fn) {
    if (!this.listeners.has(method)) this.listeners.set(method, new Set());
    this.listeners.get(method).add(fn);
    return () => this.listeners.get(method)?.delete(fn);
  }

  send(method, params = {}, { timeout = 30000 } = {}) {
    if (this.closed) return Promise.reject(new Error("CDP socket closed"));
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`${method} timed out after ${timeout}ms`));
      }, timeout);
      this.pending.set(id, { resolve, reject, timer, method });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  async eval(expression, opts = {}) {
    const res = await this.send(
      "Runtime.evaluate",
      {
        expression,
        awaitPromise: opts.awaitPromise !== false,
        returnByValue: opts.returnByValue !== false,
        userGesture: true,
      },
      { timeout: opts.timeout || 30000 }
    );
    if (res.exceptionDetails) {
      const d = res.exceptionDetails;
      const text = d.exception?.description || d.text || "evaluation failed";
      throw new Error(text);
    }
    return res.result?.value;
  }

  async screenshot(path) {
    const { data } = await this.send("Page.captureScreenshot", { format: "png" }, { timeout: 30000 });
    const buf = Buffer.from(data, "base64");
    if (path) writeFileSync(path, buf);
    return path;
  }

  close() {
    try {
      this.ws.close();
    } catch {}
  }
}

export async function attach(match) {
  const targets = await json("/json/list");
  const pages = targets.filter((t) => t.type === "page" && !t.url.startsWith("devtools://"));
  const target = match
    ? pages.find((t) => (match instanceof RegExp ? match.test(t.url) || match.test(t.title) : t.url.includes(match)))
    : pages[0];
  if (!target) throw new Error("no matching page target; open tabs: " + pages.map((p) => p.url).join(", "));

  // Bring the tab to the foreground first: background tabs do not render,
  // which makes Page.captureScreenshot hang.
  try {
    const version = await json("/json/version");
    const b = new CDP(new WebSocket(version.webSocketDebuggerUrl));
    await b.send("Target.activateTarget", { targetId: target.id });
    b.close();
  } catch {}

  const cdp = new CDP(new WebSocket(target.webSocketDebuggerUrl));
  await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error("ws open timeout")), 10000);
    cdp.ws.addEventListener("open", () => {
      clearTimeout(t);
      resolve();
    });
    cdp.ws.addEventListener("error", (e) => {
      clearTimeout(t);
      reject(new Error("ws error: " + (e.message || "unknown")));
    });
  });
  // Auto-accept "leave site?" style dialogs, which block the renderer forever.
  let dialogHandlerOn = false;
  const enableDialogAutoAccept = () => {
    if (dialogHandlerOn) return;
    dialogHandlerOn = true;
    cdp.on("Page.javascriptDialogOpening", () => {
      cdp.send("Page.handleJavaScriptDialog", { accept: true }).catch(() => {});
    });
  };
  enableDialogAutoAccept();

  // A renderer blocked by a native dialog never answers Page.enable. Rescue it
  // by sending handleJavaScriptDialog from a fresh connection, then retry.
  for (const method of ["Page.enable", "Runtime.enable", "DOM.enable", "Page.bringToFront"]) {
    for (let attempt = 0; attempt < 3; attempt++) {
      try {
        await cdp.send(method, {}, { timeout: 8000 });
        break;
      } catch (err) {
        if (attempt === 2) throw err;
        cdp.send("Page.handleJavaScriptDialog", { accept: true }).catch(() => {});
        await rescueDialog(target.id).catch(() => {});
        await sleep(300);
      }
    }
  }
  return cdp;
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Open a throwaway connection to a target and accept whatever JS dialog is up.
export async function rescueDialog(targetId) {
  const targets = await json("/json/list");
  const t = targets.find((x) => x.id === targetId) || targets.find((x) => x.type === "page");
  if (!t) return;
  const ws = new WebSocket(t.webSocketDebuggerUrl);
  const cdp = new CDP(ws);
  await new Promise((res, rej) => {
    ws.addEventListener("open", res);
    ws.addEventListener("error", rej);
  });
  await cdp.send("Page.handleJavaScriptDialog", { accept: true }, { timeout: 3000 }).catch(() => {});
  cdp.close();
}
