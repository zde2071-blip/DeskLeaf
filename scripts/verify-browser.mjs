import { mkdtemp, mkdir, writeFile, readFile, rm, readdir } from "node:fs/promises";
import { once } from "node:events";
import { tmpdir } from "node:os";
import { createServer } from "node:http";
import { join, resolve } from "node:path";
import { spawn, execFile } from "node:child_process";
import { promisify } from "node:util";
import { setTimeout as wait } from "node:timers/promises";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
const exec = promisify(execFile);
assert.equal(process.env.ORCA_BACKGROUND_LAUNCH, "1");
assert(
  process.env.DESKLEAF_CHROME_FOR_TESTING?.endsWith(
    "/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
  ),
);
const tmp = await mkdtemp(join(tmpdir(), "leaf-testrun-"));
const lab = resolve(".build/browser-lab");
const testApp = process.env.DESKLEAF_CHROME_FOR_TESTING;
const profile = join(tmp, "Chrome");
const root = join(tmp, "test");
const env = { ...process.env, HOME: tmp, DESKLEAF_TEST_HOME: root, ORCA_BACKGROUND_LAUNCH: "1" };
const ext = process.env.DESKLEAF_NATIVE_PATH
  ? resolve(process.env.DESKLEAF_NATIVE_PATH, "../../Resources/Browser")
  : resolve("Resources/Browser");
const manifest = JSON.parse(await readFile(join(ext, "manifest.json"), "utf8"));
const id = createHash("sha256")
  .update(Buffer.from(manifest.key, "base64"))
  .digest("hex")
  .slice(0, 32)
  .replace(/./g, (c) => String.fromCharCode(97 + parseInt(c, 16)));
const origin = "chrome-extension://" + id + "/";
const host = {
  name: "io.deskleaf.tabs",
  description: "DeskLeaf test",
  type: "stdio",
  path: resolve(process.env.DESKLEAF_NATIVE_PATH || ".build/debug/deskleafctl"),
  allowed_origins: [origin],
};
for (const location of [
  profile,
  join(tmp, "Library/Application Support/Google/Chrome for Testing"),
]) {
  const registrations = join(location, "NativeMessagingHosts");
  await mkdir(registrations, { recursive: true });
  await writeFile(join(registrations, host.name + ".json"), JSON.stringify(host));
}
await mkdir(root, { recursive: true });
const hits = new Map();
const server = createServer((req, res) => {
  hits.set(req.url, (hits.get(req.url) || 0) + 1);
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("Content-Type", "text/html");
  res.end("<!DOCTYPE html><title>QA " + req.url + "</title><p>DeskLeaf synthetic fixture</p>");
});
server.listen(0, "127.0.0.1");
await once(server, "listening");
const base = "http://127.0.0.1:" + server.address().port + "/";
const browser = spawn(
  testApp,
  [
    "--headless",
    "--user-data-dir=" + profile,
    "--use-mock-keychain",
    "--password-store=basic",
    "--no-default-browser-check",
    "--no-first-run",
    "--disable-background-networking",
    "--disable-component-update",
    "--disable-sync",
    "--disable-default-apps",
    "--remote-debugging-pipe",
    "--disable-extensions-except=" + ext,
    "--load-extension=" + ext,
    "about:blank",
  ],
  { env, stdio: ["ignore", "ignore", "pipe", "pipe", "pipe"] },
);
let diagnostics = "";
browser.stderr.on("data", (d) => {
  diagnostics += d.toString();
});
let pending = new Map(),
  counter = 0,
  buffer = "";
browser.stdio[4].setEncoding("utf8");
browser.stdio[4].on("data", (data) => {
  buffer += data;
  while (buffer.includes("\0")) {
    const end = buffer.indexOf("\0"),
      packet = JSON.parse(buffer.slice(0, end));
    buffer = buffer.slice(end + 1);
    if (pending.has(packet.id)) {
      const resolve = pending.get(packet.id);
      pending.delete(packet.id);
      resolve(packet);
    }
  }
});
async function cdp(method, params = {}, sessionId) {
  const id = ++counter;
  const result = new Promise((resolve) => pending.set(id, resolve));
  browser.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + "\0");
  let timer;
  try {
    const reply = await Promise.race([
      result,
      new Promise((_, rej) => {
        timer = setTimeout(() => rej(Error("CDP timeout " + method)), 12000);
      }),
    ]);
    if (reply.error) throw Error(JSON.stringify(reply.error));
    return reply.result;
  } finally {
    clearTimeout(timer);
  }
}
try {
  console.log("Chrome isolated", (await cdp("Browser.getVersion")).product);
  let target;
  for (let i = 0; i < 50 && !target; i++) {
    const { targetInfos } = await cdp("Target.getTargets");
    target = targetInfos.find((t) => t.type === "service_worker" && t.url === origin + "worker.js");
    if (!target) await wait(100);
  }
  assert(target, "DeskLeaf worker did not load");
  const { sessionId } = await cdp("Target.attachToTarget", {
    targetId: target.targetId,
    flatten: true,
  });
  async function run(expression) {
    const result = await cdp(
      "Runtime.evaluate",
      { expression, returnByValue: true, awaitPromise: true },
      sessionId,
    );
    if (result.exceptionDetails) throw Error(JSON.stringify(result.exceptionDetails).slice(0, 450));
    return result.result.value;
  }
  const started = Date.now();
  let linked = false;
  for (let i = 0; i < 225; i++) {
    const folders = await readdir(join(root, "BrowserLinks/com.google.Chrome")).catch(() => []);
    if (folders.length > 0) {
      linked = true;
      break;
    }
    await wait(90);
  }
  if (!linked)
    console.error(
      "Channel",
      await run("chrome.action.getTitle({})"),
      "link root",
      await readdir(root),
    );
  assert(linked, "Native messaging unavailable");
  console.log("Native host reachable after", Date.now() - started, "ms");
  const urls = Array.from({ length: 10 }, (_, i) => base + (i === 7 ? 2 : i + 1));
  const source = await run(
    "chrome.windows.create({url:" + JSON.stringify(urls) + ",focused:false}).then(w=>w.id)",
  );
  const chosen = [1, 2, 4, 6, 7, 8].map((i) => urls[i]);
  const number = await run(
    "chrome.windows.create({url:" + JSON.stringify(chosen) + ",focused:false}).then(w=>w.id)",
  );
  const snapshot = (id) =>
    run(
      "chrome.windows.get(" +
        id +
        ",{populate:true}).then(w=>({state:w.state,focused:w.focused,tabs:w.tabs.map(({id,url,active,discarded,pinned,status,autoDiscardable})=>({id,url,active,discarded,pinned,status,autoDiscardable}))}))",
    );
  let scene;
  for (let i = 0; i < 45; i++) {
    scene = await snapshot(number);
    if (scene.tabs.every((t) => t.status === "complete") && scene.tabs.length === 6) break;
    await wait(80);
  }
  assert.deepEqual(
    scene.tabs.map((t) => t.url),
    chosen,
  );
  assert.deepEqual(
    (await snapshot(source)).tabs.map((t) => t.url),
    urls,
  );
  await run("chrome.tabs.update(" + scene.tabs[0].id + ",{pinned:true})");
  await run("chrome.tabs.update(" + scene.tabs[4].id + ",{active:true})");
  await run("chrome.tabs.update(" + scene.tabs[1].id + ",{autoDiscardable:false})");
  await run("chrome.windows.update(" + number + ",{state:'minimized'})");
  scene = await snapshot(number);
  console.log(
    "10 original tabs and 6 selected tabs, active index",
    scene.tabs.findIndex((t) => t.active),
    "window",
    scene.state,
  );
  assert.equal(
    scene.tabs.findIndex((t) => t.active),
    4,
  );
  assert.equal(scene.state, "minimized");
  assert.equal(scene.focused, false);
  async function release(urls) {
    const result = await exec(join(lab, "verify-sleep"), [String(number), "4", ...urls], {
      env,
      timeout: 25000,
    });
    return Number(result.stdout.trim());
  }
  assert.equal(await release([...chosen].reverse()), 0);
  assert.equal((await snapshot(number)).tabs.filter((t) => t.discarded).length, 0);
  const released = await release(chosen);
  scene = await snapshot(number);
  console.log(
    "Verified discarded tabs",
    released,
    scene.tabs.map((t) => t.discarded),
  );
  assert.equal(released, 3);
  assert.deepEqual(
    scene.tabs.map((t) => t.discarded),
    [false, false, true, true, false, true],
  );
  assert.deepEqual(
    (await snapshot(source)).tabs.map((t) => t.url),
    urls,
  );
  assert.equal(await release(chosen), 0);
  const before = hits.get("/5");
  await run("chrome.windows.update(" + number + ",{state:'normal'})");
  await run("chrome.tabs.update(" + scene.tabs[2].id + ",{active:true})");
  for (
    let i = 0;
    i < 60 && (hits.get("/5") === before || (await snapshot(number)).tabs[2].status !== "complete");
    i++
  )
    await wait(50);
  const waking = await snapshot(number);
  console.log(
    "Returned to scene",
    waking.state,
    "active/loaded",
    waking.tabs[2].active,
    waking.tabs[2].status,
  );
  assert.equal(waking.tabs[2].discarded, false);
  assert.equal(waking.tabs[2].status, "complete");
  assert(hits.get("/5") > before);
  assert.deepEqual(
    waking.tabs.map((t) => t.url),
    chosen,
  );
  console.log("Verified real HTTP re-fetch", before, "→", hits.get("/5"));
  console.log(
    "PASS native acknowledgement, wrong order, pinned, active, protected, repeat and wake",
  );
} catch (error) {
  console.error(
    diagnostics
      .split("\n")
      .filter((x) => /native |extension|host |fatal/i.test(x))
      .slice(-5)
      .join("\n"),
  );
  console.error(error);
  process.exitCode = 1;
} finally {
  if (browser.exitCode === null) {
    await cdp("Browser.close").catch(() => {});
    if (browser.exitCode === null)
      await Promise.race([
        once(browser, "exit"),
        wait(1800).then(() => {
          if (browser.exitCode === null) browser.kill("SIGTERM");
        }),
      ]);
  }
  server.close();
  await rm(tmp, { recursive: true, force: true, maxRetries: 2 });
}
