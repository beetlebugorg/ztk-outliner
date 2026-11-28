// Checks that the web build loads the demo graph in headless Chromium.
// Usage: node tools/web-check.mjs ?folder? ?screenshot.png?
// It needs Node.js 22 or later (for WebSocket) and Chromium.
// SPDX-License-Identifier: AGPL-3.0-or-later
import { spawn, execSync } from "node:child_process";
import { createServer } from "node:http";
import { readFile, writeFile, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, extname, resolve } from "node:path";

const dir = resolve(process.argv[2] || "dist/web");
const shot = process.argv[3];
const types = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".json": "application/json", ".png": "image/png", ".tcl": "text/plain" };
const server = createServer(async (req, res) => {
  const path = join(dir, decodeURIComponent(req.url.split("?")[0]).replace(/^\/$/, "/index.html"));
  try {
    const data = await readFile(path);
    res.writeHead(200, { "content-type": types[extname(path)] || "application/octet-stream", "content-length": data.length });
    res.end(data);
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const url = `http://127.0.0.1:${server.address().port}/index.html`;

let browser = process.env.CHROMIUM;
for (const name of ["chromium", "chromium-browser", "google-chrome"]) {
  if (browser) break;
  try { browser = execSync(`command -v ${name}`, { shell: "/bin/sh" }).toString().trim(); } catch { /* next */ }
}
const profile = await mkdtemp(join(tmpdir(), "outliner-web-"));
const child = spawn(browser, ["--headless=new", "--no-sandbox", "--disable-gpu", `--user-data-dir=${profile}`,
  "--remote-debugging-port=0", "--window-size=1280,800", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const ws = await new Promise((done, bad) => {
  let text = "";
  child.stderr.on("data", (d) => {
    text += d;
    const m = text.match(/DevTools listening on (ws:\/\/\S+)/);
    if (m) done(m[1]);
  });
  setTimeout(() => bad(new Error("Chromium did not start")), 20000);
});
const port = new URL(ws).port;
const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
const sock = new WebSocket(targets.find((t) => t.type === "page").webSocketDebuggerUrl);
await new Promise((r) => (sock.onopen = r));
let next = 0;
const waiting = new Map();
const logs = [];
sock.onmessage = (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && waiting.has(msg.id)) { waiting.get(msg.id)(msg.result || msg); waiting.delete(msg.id); }
  if (msg.method === "Runtime.consoleAPICalled") logs.push(msg.params.args.map((a) => a.value ?? a.description).join(" "));
  if (msg.method === "Runtime.exceptionThrown") logs.push("exception: " + (msg.params.exceptionDetails.exception?.description || msg.params.exceptionDetails.text));
};
const send = (method, params = {}) => new Promise((r) => { const id = ++next; waiting.set(id, r); sock.send(JSON.stringify({ id, method, params })); });
const evaluate = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true })).result?.value;

let code = 1;
try {
  await send("Runtime.enable");
  await send("Page.enable");
  const t0 = Date.now();
  await send("Page.navigate", { url });
  let state = "";
  while (Date.now() - t0 < 90000) {
    state = await evaluate("document.documentElement.dataset.state || ''");
    if (state === "ready" || state === "error") break;
    await new Promise((r) => setTimeout(r, 250));
  }
  const ms = Date.now() - t0;
  const pages = Number(await evaluate("document.documentElement.dataset.pages || 0"));
  const renderer = await evaluate("document.documentElement.dataset.renderer || ''");
  const error = await evaluate("document.documentElement.dataset.error || ''");
  if (shot) {
    await new Promise((r) => setTimeout(r, 1500));
    const png = await send("Page.captureScreenshot", { format: "png" });
    await writeFile(shot, Buffer.from(png.data, "base64"));
  }
  // An edit goes to the file store of the browser.
  let saved = "";
  if (state === "ready") {
    await evaluate(`window.outlinerApp.eval("ol::graph::begin; ol::graph::set_content [lindex [ol::graph::blocks {start here}] 0] {Changed in the test}; ol::graph::commit; ol::graph::flush")`);
    await new Promise((r) => setTimeout(r, 1000));
    saved = (await send("Runtime.evaluate", { awaitPromise: true, returnByValue: true, expression: `(async () => {
      const root = await navigator.storage.getDirectory();
      const g = await root.getDirectoryHandle("outliner-graph");
      const p = await g.getDirectoryHandle("pages");
      const f = await p.getFileHandle("Start here.md");
      return (await (await f.getFile()).text()).split("\\n")[0];
    })()` })).result?.value;
    if (saved !== "- Changed in the test") {
      console.log('The edit did not reach the file store: "' + saved + '"');
      state = "nosave";
    }
  }
  if (state === "ready" && pages >= 10) {
    console.log(`The web build loads the demo graph: ${pages} pages, renderer ${renderer}, ${ms} ms.`);
    code = 0;
  } else {
    console.log(`The web build did not start: state "${state}", ${pages} pages. ${error}`);
    for (const l of logs.slice(-15)) console.log("  " + l);
  }
} finally {
  sock.close();
  child.kill();
  server.close();
  await rm(profile, { recursive: true, force: true }).catch(() => {});
}
process.exit(code);
