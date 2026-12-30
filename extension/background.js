const PORTS = [38572, 38573, 38574, 38575, 38576];

async function findBridgePort() {
  for (const port of PORTS) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/ping`, { signal: AbortSignal.timeout(500) });
      if (res.ok) {
        const data = await res.json();
        if (data && data.app === "simple-download-manager")
          return port;
      }
    } catch (_) {}
  }
  return null;
}

async function sendToBridge(url, mode) {
  const port = await findBridgePort();
  if (!port || !url)
    return false;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/add`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ url, mode })
    });
    return res.ok;
  } catch (_) {
    return false;
  }
}

function registerMenus() {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: "sdm-root",
      title: "Simple Download Manager",
      contexts: ["page", "link", "video", "audio"]
    });
    chrome.contextMenus.create({
      id: "sdm-file",
      parentId: "sdm-root",
      title: "Download File",
      contexts: ["link"]
    });
    chrome.contextMenus.create({
      id: "sdm-media-best",
      parentId: "sdm-root",
      title: "Download Media (Best)",
      contexts: ["page", "link", "video", "audio"]
    });
    chrome.contextMenus.create({
      id: "sdm-media-options",
      parentId: "sdm-root",
      title: "Select Media Options…",
      contexts: ["page", "link", "video", "audio"]
    });
  });
}

chrome.runtime.onInstalled.addListener(registerMenus);
chrome.runtime.onStartup.addListener(registerMenus);

chrome.contextMenus.onClicked.addListener((info, tab) => {
  const targetUrl = info.linkUrl || info.srcUrl || info.pageUrl || (tab && tab.url) || "";
  if (!targetUrl)
    return;
  if (info.menuItemId === "sdm-file")
    sendToBridge(targetUrl, "standard");
  else if (info.menuItemId === "sdm-media-best")
    sendToBridge(targetUrl, "media");
  else if (info.menuItemId === "sdm-media-options")
    sendToBridge(targetUrl, "media-options");
});
