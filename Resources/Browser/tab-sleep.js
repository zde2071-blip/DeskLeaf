function allowed(tab) {
  return (
    Number.isInteger(tab.id) &&
    !tab.incognito &&
    !tab.active &&
    !tab.pinned &&
    !tab.audible &&
    !tab.discarded &&
    !tab.pendingUrl &&
    tab.autoDiscardable === true &&
    tab.status === "complete"
  );
}

async function digest(salt, tabs) {
  if (
    !tabs.every(
      (tab) => typeof tab.url === "string" && /^https?:\/\//i.test(tab.url) && !tab.incognito,
    )
  )
    return null;
  const source = [salt, ...tabs.map((tab) => tab.url)].join("\n");
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(source));
  return Array.from(new Uint8Array(hash), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function verified(api, target, salt) {
  if (
    !Number.isSafeInteger(target.window) ||
    target.window <= 0 ||
    !Number.isInteger(target.count) ||
    target.count < 2 ||
    target.count > 128 ||
    !Number.isInteger(target.selected)
  )
    return null;
  const window = await api.windows.get(target.window, { populate: true });
  if (
    window.incognito ||
    window.focused ||
    window.type !== "normal" ||
    window.state !== "minimized" ||
    window.id !== target.window ||
    window.tabs?.length !== target.count ||
    window.tabs.findIndex((tab) => tab.active) !== target.selected ||
    window.tabs.some(
      (tab, index) => tab.windowId !== target.window || tab.index !== index || tab.pendingUrl,
    )
  )
    return null;
  return (await digest(salt, window.tabs)) === target.fingerprint ? window.tabs : null;
}

export async function sleepTabs(api, request, onReleased = () => {}) {
  const fresh = () =>
    Number.isFinite(request.until) &&
    request.until > Date.now() &&
    request.until < Date.now() + 21000;
  if (
    !fresh() ||
    !/^[A-Fa-f0-9-]{36}$/.test(request.id) ||
    !Array.isArray(request.targets) ||
    request.targets.length > 64 ||
    request.action !== "sleep"
  )
    return 0;
  let released = 0;
  for (const target of request.targets) {
    if (!fresh()) break;
    try {
      const candidates = await verified(api, target, request.id);
      if (!candidates) continue;
      for (const tab of candidates) {
        if (!allowed(tab) || !fresh()) continue;
        const current = await verified(api, target, request.id);
        if (!current || current[tab.index]?.id !== tab.id) break;
        if (!allowed(current[tab.index]) || !fresh()) continue;
        try {
          await api.tabs.discard(tab.id);
          const after = await api.tabs.get(tab.id);
          if (after.discarded && after.windowId === target.window && after.url === tab.url) {
            released++;
            onReleased(after);
          }
        } catch {
          // A protected tab can refuse discard. Only count verified releases.
        }
      }
    } catch {
      // A closed or moved window is no longer eligible.
    }
  }
  return released;
}
