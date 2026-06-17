const HOST_NAME = "com.hamzah.transitdrop";
const pending = new Set();

chrome.runtime.onInstalled.addListener(() => {
  refreshBadge();
});

chrome.runtime.onStartup.addListener(() => {
  refreshBadge();
});

chrome.storage.onChanged.addListener((changes, area) => {
  if (area === "local" && changes.enabled) {
    refreshBadge();
  }
});

chrome.downloads.onChanged.addListener(async (delta) => {
  if (!delta.state || delta.state.current !== "complete") {
    return;
  }

  const { enabled } = await chrome.storage.local.get({ enabled: false });
  if (!enabled || pending.has(delta.id)) {
    return;
  }

  pending.add(delta.id);
  try {
    await captureDownload(delta.id, "completed download");
  } catch (error) {
    await setStatus("Capture failed.", error.message || String(error));
  } finally {
    pending.delete(delta.id);
  }
});

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  handleMessage(message)
    .then((response) => sendResponse(response))
    .catch(async (error) => {
      await setStatus("TransitDrop error.", error.message || String(error));
      sendResponse({ ok: false, error: error.message || String(error) });
    });
  return true;
});

async function handleMessage(message) {
  if (message.type === "enabledChanged") {
    await setStatus(message.enabled ? "Capture is on." : "Capture is off.", "");
    await refreshBadge();
    if (message.enabled) {
      await captureLatestCompleted();
    }
    return { ok: true };
  }

  if (message.type === "testNative") {
    const response = await sendNative({ type: "ping", sentAt: new Date().toISOString() });
    if (response && response.ok) {
      await setStatus("Mac connection works.", "Native host replied.");
    } else {
      await setStatus("Mac connection failed.", JSON.stringify(response));
    }
    return response || { ok: false };
  }

  if (message.type === "captureLatestCompleted") {
    return captureLatestCompleted();
  }

  if (message.type === "listCaptures") {
    // Ask the Mac app for its live, authoritative list of staged files.
    const response = await sendNative({ type: "listCaptures" });
    return response && response.ok
      ? { ok: true, captures: response.captures || [] }
      : { ok: false, captures: [], error: response?.error || "Mac app unavailable." };
  }

  return { ok: false, error: "Unknown message" };
}

async function captureLatestCompleted() {
  const items = await chrome.downloads.search({
    state: "complete",
    orderBy: ["-endTime"],
    limit: 1
  });

  if (!items.length) {
    await setStatus("No completed downloads found.", "");
    return { ok: false };
  }

  await captureDownload(items[0].id, "latest completed");
  return { ok: true };
}

async function captureDownload(downloadId, reason) {
  const item = await waitForFinalItem(downloadId);
  if (!item || !item.filename) {
    throw new Error("Chrome did not report a final filename.");
  }

  const response = await sendNative({
    type: "downloadCompleted",
    downloadId: item.id,
    path: item.filename,
    finalUrl: item.finalUrl || item.url || null,
    mime: item.mime || null,
    totalBytes: item.totalBytes ?? null,
    endedAt: new Date().toISOString()
  });

  if (!response || !response.ok) {
    throw new Error(response?.error || "Native host did not ACK.");
  }

  const name = item.filename.split("/").pop();
  await setStatus("Captured " + name, reason + ": " + item.filename);
  notifyCaptured(name);
  return item;
}

function notifyCaptured(name) {
  // Native Chrome notification confirming the file is staged, without
  // stealing focus from whatever the user is doing.
  chrome.notifications.create({
    type: "basic",
    iconUrl: "icons/icon128.png",
    title: "Captured by Transit",
    message: name + " is ready to drag from the Transit tray.",
    priority: 0,
    silent: true
  });
}

async function waitForFinalItem(downloadId) {
  let lastItem = null;
  for (let attempt = 0; attempt < 12; attempt += 1) {
    const [item] = await chrome.downloads.search({ id: downloadId });
    lastItem = item || lastItem;
    if (item && item.state === "complete" && item.filename) {
      return item;
    }
    await delay(125);
  }
  return lastItem;
}

function sendNative(message) {
  return new Promise((resolve, reject) => {
    chrome.runtime.sendNativeMessage(HOST_NAME, message, (response) => {
      const err = chrome.runtime.lastError;
      if (err) {
        reject(new Error(err.message));
        return;
      }
      resolve(response);
    });
  });
}

function delay(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function setStatus(lastStatus, lastDetail) {
  await chrome.storage.local.set({
    lastStatus,
    lastDetail,
    lastStatusAt: new Date().toISOString()
  });
}

async function refreshBadge() {
  const { enabled } = await chrome.storage.local.get({ enabled: false });
  await chrome.action.setBadgeText({ text: enabled ? "ON" : "" });
  await chrome.action.setBadgeBackgroundColor({ color: "#1fb86a" });
}
