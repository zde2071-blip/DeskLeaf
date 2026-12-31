import assert from "node:assert/strict";
import { test } from "node:test";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

const source = await readFile(new URL("../Resources/Browser/tab-sleep.js", import.meta.url));
const { sleepTabs } = await import("data:text/javascript;base64," + source.toString("base64"));

function fixture() {
  const id = "47F34FCF-3C6D-4FBE-BA86-1D5DA648DAB7";
  const tabs = Array.from({ length: 8 }, (_, index) => ({
    id: 100 + index,
    index,
    windowId: 44,
    url: "https://example.org/" + index,
    status: "complete",
    active: index === 0,
    autoDiscardable: index !== 4,
    pinned: index === 1,
    audible: index === 2,
    discarded: index === 3,
  }));
  const scene = {
    type: "normal",
    state: "minimized",
    focused: false,
    incognito: false,
    id: 44,
    tabs,
  };
  const fingerprint = createHash("sha256")
    .update([id, ...tabs.map((t) => t.url)].join("\n"))
    .digest("hex");
  const job = {
    id,
    action: "sleep",
    targets: [{ window: 44, count: 8, selected: 0, fingerprint }],
    until: Date.now() + 5000,
  };
  const api = {
    windows: { get: async () => structuredClone(scene) },
    tabs: {
      discard: async (number) => {
        tabs.find((t) => t.id === number).discarded = true;
      },
      get: async (number) => structuredClone(tabs.find((t) => t.id === number)),
    },
  };
  return { api, scene, job, tabs };
}

test("Only eligible sleeping tabs count and repeating the action releases none", async () => {
  const { api, job, tabs } = fixture();
  assert.equal(await sleepTabs(api, job), 3);
  assert.deepEqual(
    tabs.map((t) => t.discarded),
    [false, false, false, true, false, true, true, true],
  );
  assert.equal(await sleepTabs(api, job), 0);
});

test("Never discard in private, foreground, stale or changing windows", async () => {
  for (const change of [
    (f) => (f.scene.incognito = true),
    (f) => (f.scene.focused = true),
    (f) => (f.scene.state = "normal"),
    (f) => (f.tabs[2].pendingUrl = "https://example.org/new"),
    (f) => (f.job.until = Date.now() - 1),
    (f) => (f.job.targets[0].selected = 1),
    (f) => (f.tabs[1].url = "https://example.org/different"),
  ]) {
    const f = fixture();
    change(f);
    assert.equal(await sleepTabs(f.api, f.job), 0);
    assert.equal(f.tabs.filter((t) => t.discarded).length, 1);
  }
});

test("A mid-operation navigation invalidates all remaining releases", async () => {
  const { api, scene, job, tabs } = fixture();
  assert.equal(
    await sleepTabs(api, job, () => {
      scene.tabs[7].url = "https://example.org/new";
    }),
    1,
  );
  assert.equal(tabs[6].discarded, false);
  assert.equal(tabs[7].discarded, false);
});
