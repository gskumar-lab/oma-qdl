const PORTS = [38572, 38573, 38574, 38575, 38576];
const FILE_EXT_RE = /\.(zip|tar|gz|xz|bz2|zst|7z|rar|iso|img|dmg|exe|msi|deb|rpm|appimage|apk|pdf|epub|mp3|flac|wav|ogg|m4a|opus|mp4|mkv|webm|avi|mov|torrent)(\?.*)?$/i;

const connPill = document.getElementById("connPill");
const feedbackEl = document.getElementById("feedback");
const tabUrl = document.getElementById("tabUrl");
const tabFiles = document.getElementById("tabFiles");
const panelUrl = document.getElementById("panelUrl");
const panelFiles = document.getElementById("panelFiles");
const urlInput = document.getElementById("urlInput");
const useTabBtn = document.getElementById("useTabBtn");
const sendFileBtn = document.getElementById("sendFileBtn");
const sendMediaBestBtn = document.getElementById("sendMediaBestBtn");
const sendMediaOptionsBtn = document.getElementById("sendMediaOptionsBtn");
const fileCountEl = document.getElementById("fileCount");
const fileFilterInput = document.getElementById("fileFilterInput");
const fileListEl = document.getElementById("fileList");
const selectAllBtn = document.getElementById("selectAllBtn");
const clearSelBtn = document.getElementById("clearSelBtn");
const downloadSelectedBtn = document.getElementById("downloadSelectedBtn");

let bridgePort = null;
let currentTabUrl = "";
let pageFiles = [];
let selectedUrls = new Set();

function switchTab(which) {
  const isUrl = which === "url";
  tabUrl.classList.toggle("active", isUrl);
  tabFiles.classList.toggle("active", !isUrl);
  panelUrl.classList.toggle("active", isUrl);
  panelFiles.classList.toggle("active", !isUrl);
}

tabUrl.onclick = () => switchTab("url");
tabFiles.onclick = () => switchTab("files");

async function findBridge() {
  for (const port of PORTS) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/ping`, { signal: AbortSignal.timeout(600) });
      if (res.ok) {
        const data = await res.json();
        if (data && data.app === "simple-download-manager")
          return { port, version: data.version || "" };
      }
    } catch (_) {}
  }
  return null;
}

async function postAdd(payload) {
  if (!bridgePort) return false;
  feedbackEl.textContent = "Sending…";
  feedbackEl.className = "feedback";
  try {
    const res = await fetch(`http://127.0.0.1:${bridgePort}/add`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload)
    });
    const data = await res.json();
    if (res.ok && data && data.ok) {
      const count = data.count || 1;
      if (payload.mode === "media-options")
        feedbackEl.textContent = "Opened Media Options in app";
      else if (payload.mode === "media")
        feedbackEl.textContent = "Queued media (best quality)";
      else
        feedbackEl.textContent = count > 1 ? `Queued ${count} downloads` : "Queued download";
      feedbackEl.className = "feedback ok";
      return true;
    }
    feedbackEl.textContent = (data && data.error) || "Failed to queue URL";
    feedbackEl.className = "feedback err";
  } catch (_) {
    feedbackEl.textContent = "Could not reach Simple Download Manager";
    feedbackEl.className = "feedback err";
  }
  return false;
}

function updateSelectedButton() {
  const n = selectedUrls.size;
  downloadSelectedBtn.textContent = `Download Selected (${n})`;
  downloadSelectedBtn.disabled = !bridgePort || n === 0;
}

function renderFileList() {
  const query = fileFilterInput.value.trim().toLowerCase();
  const visible = pageFiles.filter((item) => {
    if (!query) return true;
    return item.name.toLowerCase().includes(query) || item.url.toLowerCase().includes(query);
  });

  fileCountEl.textContent = String(visible.length);
  fileListEl.innerHTML = "";
  if (visible.length === 0) {
    const empty = document.createElement("div");
    empty.className = "hint";
    empty.style.padding = "6px";
    empty.textContent = pageFiles.length === 0
      ? "No downloadable file links detected on this page."
      : "No files match your filter.";
    fileListEl.appendChild(empty);
    updateSelectedButton();
    return;
  }

  visible.forEach((item, idx) => {
    const row = document.createElement("div");
    row.className = "file-item";
    const cb = document.createElement("input");
    cb.type = "checkbox";
    cb.checked = selectedUrls.has(item.url);
    cb.id = "f_" + idx;
    cb.onchange = () => {
      if (cb.checked) selectedUrls.add(item.url);
      else selectedUrls.delete(item.url);
      updateSelectedButton();
    };
    const lbl = document.createElement("label");
    lbl.htmlFor = cb.id;
    lbl.textContent = item.name;
    lbl.title = item.url;
    row.appendChild(cb);
    row.appendChild(lbl);
    fileListEl.appendChild(row);
  });
  updateSelectedButton();
}

async function scanPageLinks(tabId) {
  try {
    const results = await chrome.scripting.executeScript({
      target: { tabId },
      func: () => {
        const seen = new Set();
        const links = [];
        for (const a of document.querySelectorAll("a[href]")) {
          const href = a.href || "";
          if (!href || seen.has(href)) continue;
          if (!/^(https?|ftp|magnet):/i.test(href)) continue;
          seen.add(href);
          const text = (a.textContent || "").trim();
          const tail = href.split("?")[0].split("/").pop() || href;
          links.push({ url: href, name: text && text.length < 80 ? `${text} (${tail})` : tail });
        }
        return links;
      }
    });
    const raw = (results && results[0] && results[0].result) || [];
    pageFiles = raw.filter((item) => FILE_EXT_RE.test(item.url) || item.url.startsWith("magnet:"));
    selectAllBtn.disabled = pageFiles.length === 0;
    clearSelBtn.disabled = pageFiles.length === 0;
    renderFileList();
  } catch (_) {
    fileListEl.innerHTML = '<div class="hint" style="padding:6px;">Cannot scan this page (restricted browser page).</div>';
  }
}

function isSupportedUrl(value) {
  return /^(https?|ftp|magnet):/i.test(value);
}

function effectiveMediaUrl() {
  const typed = urlInput.value.trim();
  return isSupportedUrl(typed) ? typed : currentTabUrl;
}

function updateUrlButtons() {
  const typed = urlInput.value.trim();
  sendFileBtn.disabled = !bridgePort || !isSupportedUrl(typed);
  const hasMedia = isSupportedUrl(effectiveMediaUrl());
  sendMediaBestBtn.disabled = !bridgePort || !hasMedia;
  sendMediaOptionsBtn.disabled = !bridgePort || !hasMedia;
  useTabBtn.disabled = !isSupportedUrl(currentTabUrl);
}

(async () => {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  const tabUrlStr = tab && tab.url ? tab.url : "";
  if (isSupportedUrl(tabUrlStr))
    currentTabUrl = tabUrlStr;

  const bridge = await findBridge();
  if (!bridge) {
    connPill.textContent = "Offline";
    connPill.className = "pill err";
    feedbackEl.textContent = "Open Simple Download Manager to queue downloads.";
    feedbackEl.className = "feedback err";
  } else {
    bridgePort = bridge.port;
    connPill.textContent = `v${bridge.version}`;
    connPill.className = "pill ok";
  }

  updateUrlButtons();
  urlInput.addEventListener("input", updateUrlButtons);
  fileFilterInput.addEventListener("input", renderFileList);
  useTabBtn.onclick = () => {
    if (currentTabUrl) {
      urlInput.value = currentTabUrl;
      updateUrlButtons();
    }
  };

  if (tab && tab.id && /^https?:/i.test(currentTabUrl))
    await scanPageLinks(tab.id);

  sendFileBtn.onclick = () => postAdd({ url: urlInput.value.trim(), mode: "standard" });
  sendMediaBestBtn.onclick = () => postAdd({ url: effectiveMediaUrl(), mode: "media" });
  sendMediaOptionsBtn.onclick = () => postAdd({ url: effectiveMediaUrl(), mode: "media-options" });

  selectAllBtn.onclick = () => {
    const query = fileFilterInput.value.trim().toLowerCase();
    for (const item of pageFiles) {
      if (!query || item.name.toLowerCase().includes(query) || item.url.toLowerCase().includes(query))
        selectedUrls.add(item.url);
    }
    renderFileList();
  };
  clearSelBtn.onclick = () => {
    selectedUrls.clear();
    renderFileList();
  };
  downloadSelectedBtn.onclick = () => {
    if (selectedUrls.size > 0)
      postAdd({ urls: Array.from(selectedUrls), mode: "standard" });
  };
})();
