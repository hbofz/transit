const enabled = document.getElementById("enabled");
const state = document.getElementById("state");
const list = document.getElementById("list");
const empty = document.getElementById("empty");
const count = document.getElementById("count");
const hostWarning = document.getElementById("hostWarning");
const retry = document.getElementById("retry");

async function refreshToggle() {
  const { enabled: isEnabled } = await chrome.storage.local.get({ enabled: false });
  enabled.checked = isEnabled;
  state.textContent = isEnabled ? "Capturing" : "Off";
}

enabled.addEventListener("change", async () => {
  await chrome.storage.local.set({ enabled: enabled.checked });
  await safeSend({ type: "enabledChanged", enabled: enabled.checked });
  await refreshToggle();
  await loadCaptures();
});

retry.addEventListener("click", loadCaptures);

chrome.storage.onChanged.addListener((changes, area) => {
  if (area === "local" && changes.enabled) refreshToggle();
});

async function loadCaptures() {
  const response = await safeSend({ type: "listCaptures" });
  if (!response || !response.ok) {
    hostWarning.classList.remove("hidden");
    renderList([]);
    return;
  }
  hostWarning.classList.add("hidden");
  renderList(response.captures || []);
}

function renderList(captures) {
  list.innerHTML = "";
  count.textContent = captures.length ? String(captures.length) : "";
  empty.classList.toggle("hidden", captures.length > 0);

  for (const c of captures) {
    const li = document.createElement("li");
    li.className = "row" + (c.exists ? "" : " missing");

    const icon = document.createElement("img");
    icon.className = "icon";
    icon.src = iconFor(c.name);

    const meta = document.createElement("div");
    meta.className = "meta";
    const name = document.createElement("div");
    name.className = "name";
    name.textContent = c.name;
    name.title = c.path;
    const sub = document.createElement("div");
    sub.className = "sub";
    sub.textContent = (c.source === "chrome" ? "From Chrome" : "Added manually") +
      " · " + relativeTime(c.capturedAt);
    meta.append(name, sub);

    const badge = document.createElement("div");
    badge.className = "badge";
    badge.textContent = c.exists ? expiry(c) : "Missing";

    li.append(icon, meta, badge);
    list.append(li);
  }
}

function expiry(c) {
  if (c.source !== "chrome") return "";
  const captured = new Date(c.capturedAt).getTime();
  const remaining = 24 * 3600 * 1000 - (Date.now() - captured);
  if (remaining <= 0) return "0m";
  const hours = remaining / 3600000;
  return hours < 1 ? `${Math.max(1, Math.ceil(hours * 60))}m` : `${Math.ceil(hours)}h`;
}

function relativeTime(iso) {
  const diff = Date.now() - new Date(iso).getTime();
  const mins = Math.floor(diff / 60000);
  if (mins < 1) return "just now";
  if (mins < 60) return `${mins}m ago`;
  const hrs = Math.floor(mins / 60);
  return `${hrs}h ago`;
}

// Generic SF-Symbol-ish glyphs by extension, as inline SVG data URIs.
function iconFor(name) {
  const ext = (name.split(".").pop() || "").toLowerCase();
  const palette = {
    pdf: "#ff3b30", doc: "#0a84ff", docx: "#0a84ff",
    xls: "#34c759", xlsx: "#34c759", csv: "#34c759",
    ppt: "#ff9500", pptx: "#ff9500",
    png: "#af52de", jpg: "#af52de", jpeg: "#af52de", gif: "#af52de",
    zip: "#8e8e93", default: "#8e8e93"
  };
  const color = palette[ext] || palette.default;
  const label = (ext || "file").slice(0, 4).toUpperCase();
  const svg = `<svg xmlns='http://www.w3.org/2000/svg' width='56' height='56' viewBox='0 0 56 56'>
    <rect x='10' y='6' width='36' height='44' rx='5' fill='${color}' opacity='0.16'/>
    <rect x='10' y='6' width='36' height='44' rx='5' fill='none' stroke='${color}' stroke-width='1.5' opacity='0.5'/>
    <text x='28' y='34' font-family='-apple-system,sans-serif' font-size='10' font-weight='700'
      fill='${color}' text-anchor='middle'>${label}</text>
  </svg>`;
  return "data:image/svg+xml;utf8," + encodeURIComponent(svg);
}

async function safeSend(message) {
  try {
    return await chrome.runtime.sendMessage(message);
  } catch (error) {
    return { ok: false, error: error.message || String(error) };
  }
}

refreshToggle();
loadCaptures();
