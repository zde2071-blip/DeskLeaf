import { sleepTabs } from "./tab-sleep.js";

const sleeping = new Map();
chrome.tabs.onRemoved.addListener((id) => sleeping.delete(id));
chrome.tabs.onUpdated.addListener((id, changes) => {
  if (changes.status === "loading" || changes.status === "complete" || changes.url)
    sleeping.delete(id);
});
chrome.tabs.onActivated.addListener(({ tabId, windowId }) => {
  const previous = sleeping.get(tabId);
  if (!previous || previous.windowId !== windowId) return;
  setTimeout(async () => {
    if (sleeping.get(tabId) !== previous) return;
    try {
      const tab = await chrome.tabs.get(tabId);
      if (
        !tab.active ||
        tab.incognito ||
        tab.url !== previous.url ||
        tab.pendingUrl ||
        tab.windowId !== windowId
      )
        return;
      const scene = await chrome.windows.get(windowId);
      if (scene.state === "minimized" || tab.status !== "unloaded") return;
      sleeping.delete(tabId);
      await chrome.tabs.reload(tabId);
    } catch {
      sleeping.delete(tabId);
    }
  }, 450);
});

let channel;
let retries = 0;
let connected = false;
function status(ok) {
  connected = ok;
  chrome.action.setBadgeText({ text: ok ? "" : "!" });
  chrome.action.setTitle({ title: ok ? "DeskLeaf · Connected" : "DeskLeaf · Click to reconnect" });
}

async function connect() {
  if (channel) return;
  const isBrave = await navigator.brave?.isBrave?.();
  const browser = isBrave
    ? "com.brave.Browser"
    : /\bEdg\//.test(navigator.userAgent)
      ? "com.microsoft.edgemac"
      : "com.google.Chrome";
  if (channel) return;
  const port = chrome.runtime.connectNative("io.deskleaf.tabs");
  channel = port;
  port.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    channel = undefined;
    status(false);
    if (retries < 3) {
      retries++;
      setTimeout(connect, 800 * retries * retries);
    }
  });
  port.onMessage.addListener(async (message) => {
    if (message.ready === true) {
      retries = 0;
      return status(true);
    }
    if (!connected || message.action !== "sleep") return;
    const released = await sleepTabs(chrome, message, (tab) => {
      sleeping.set(tab.id, { windowId: tab.windowId, url: tab.url });
    });
    if (channel === port) port.postMessage({ id: message.id, released });
  });
  port.postMessage({ version: 1, browser });
}

chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
chrome.action.onClicked.addListener(() => {
  retries = 0;
  connect();
});
connect();
