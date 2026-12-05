const KEY = "smep-playground";
const defaults = { split: 50, termHeight: 35, termOpen: false, deployed: false, pinned: false, float: {}, rects: {} };
const settings = { ...defaults, ...JSON.parse(localStorage.getItem(KEY) || "{}") };
const save = () => localStorage.setItem(KEY, JSON.stringify(settings));

const $ = (s) => document.querySelector(s);
const desk = $("#desk");
const panes = { docs: $("#docs"), app: $("#app"), term: $("#term") };
const appFrame = $("#app > iframe");
const workerUrl = import.meta.env.MODE === "production" ? "/rails.sw.js" : "/dev-sw.js?dev-sw";

// Layout: docs | app side by side, the terminal a full-width row below; floating panes leave the grid
const visible = (id) => id === "docs" || (settings.deployed && (id === "app" || settings.termOpen));
const docked = (id) => visible(id) && !settings.float[id];

function render() {
  const cols = ["docs", "app"].filter(docked);
  const span = (name) => (cols.length === 2 ? `${name} ${name} ${name}` : name);
  const areas = [];
  const rows = [];
  if (cols.length) {
    areas.push(cols.length === 2 ? "docs gc app" : cols[0]);
    rows.push("1fr");
  }
  if (docked("term")) {
    if (cols.length) {
      areas.push(span("gr"));
      rows.push("var(--gutter)");
    }
    areas.push(span("term"));
    rows.push(cols.length ? `${settings.termHeight}%` : "1fr");
  }
  desk.style.gridTemplateAreas = areas.map((a) => `"${a}"`).join(" ") || "none";
  desk.style.gridTemplateRows = rows.join(" ");
  desk.style.gridTemplateColumns = cols.length === 2 ? `${settings.split}% var(--gutter) 1fr` : "1fr";
  $("#gutter-cols").hidden = cols.length !== 2;
  $("#gutter-rows").hidden = !(cols.length && docked("term"));

  Object.entries(panes).forEach(([id, pane], i) => {
    pane.hidden = !visible(id);
    const floating = visible(id) && !!settings.float[id];
    pane.classList.toggle("floating", floating);
    const r = settings.rects[id] || { x: 80 + i * 40, y: 80 + i * 40, w: Math.min(760, innerWidth - 160), h: Math.min(520, innerHeight - 160) };
    Object.assign(pane.style, floating ? { left: `${r.x}px`, top: `${r.y}px`, width: `${r.w}px`, height: `${r.h}px` } : { left: "", top: "", width: "", height: "" });
  });

  document.body.classList.toggle("deployed", settings.deployed);
  document.body.classList.toggle("bar-pinned", settings.pinned);
  $("#terminal-toggle").setAttribute("aria-pressed", settings.termOpen);
  $("#deploy").hidden = settings.deployed;
}

// Dragging the gutters resizes the columns and the terminal row
function drag(handle, onMove) {
  handle.addEventListener("pointerdown", (e) => {
    handle.setPointerCapture(e.pointerId);
    document.body.classList.add("dragging");
    handle.classList.add("active");
    const move = (ev) => { onMove(ev, desk.getBoundingClientRect()); render(); };
    handle.addEventListener("pointermove", move);
    handle.addEventListener("pointerup", () => {
      handle.removeEventListener("pointermove", move);
      document.body.classList.remove("dragging");
      handle.classList.remove("active");
      save();
    }, { once: true });
  });
}
const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
drag($("#gutter-cols"), (e, box) => { settings.split = clamp(((e.clientX - box.left) / box.width) * 100, 15, 85); });
drag($("#gutter-rows"), (e, box) => { settings.termHeight = clamp(((box.bottom - e.clientY) / box.height) * 100, 10, 80); });

// Floating windows move by their title bar and remember where they were
let topZ = 20;
function remember(id) {
  const p = panes[id];
  settings.rects[id] = { x: p.offsetLeft, y: p.offsetTop, w: p.offsetWidth, h: p.offsetHeight };
  save();
}
Object.entries(panes).forEach(([id, pane]) => {
  const bar = pane.querySelector(".titlebar");
  bar.addEventListener("pointerdown", (e) => {
    if (e.target.closest("button")) return;
    bar.setPointerCapture(e.pointerId);
    document.body.classList.add("dragging");
    const start = { x: e.clientX - pane.offsetLeft, y: e.clientY - pane.offsetTop };
    const move = (ev) => Object.assign(pane.style, { left: `${ev.clientX - start.x}px`, top: `${Math.max(0, ev.clientY - start.y)}px` });
    bar.addEventListener("pointermove", move);
    bar.addEventListener("pointerup", () => {
      bar.removeEventListener("pointermove", move);
      document.body.classList.remove("dragging");
      remember(id);
    }, { once: true });
  });
  pane.addEventListener("pointerdown", () => {
    if (pane.classList.contains("floating")) pane.style.zIndex = String(++topZ);
  });
  pane.querySelector("[data-dock]").addEventListener("click", () => { settings.float[id] = false; save(); render(); syncSettings(); });
  new ResizeObserver(() => pane.classList.contains("floating") && remember(id)).observe(pane);
});

// The toolbar hides; the bookmark brings it back
const openBar = () => document.body.classList.add("bar-open");
let closing;
$("#bookmark").addEventListener("mouseenter", openBar);
$("#bookmark").addEventListener("click", openBar);
$("#bar").addEventListener("mouseenter", () => clearTimeout(closing));
$("#bar").addEventListener("mouseleave", () => {
  closing = setTimeout(() => { if (!$("#bar").contains(document.activeElement)) document.body.classList.remove("bar-open"); }, 400);
});
$("#bar").addEventListener("focusin", openBar);

// The machine: Rails in a service worker
function setMachine(state, text) {
  document.querySelectorAll("[data-machine-dot]").forEach((d) => (d.dataset.state = state));
  $("#machine-text").textContent = text;
  document.querySelectorAll("[data-needs-machine]").forEach((b) => (b.disabled = !settings.deployed));
  if (state === "running") {
    $("#boot").hidden = true;
    appFrame.hidden = false;
    if (!appFrame.getAttribute("src")) appFrame.src = "/";
  }
}

navigator.serviceWorker?.addEventListener("message", ({ data }) => {
  if (data.type === "progress") {
    $("#boot-step").textContent = data.step;
    $("#boot-progress").value = data.value;
    if (/^Boot failed/.test(data.step)) setMachine("failed", "Boot failed");
    else if (data.step === "Ready") setMachine("running", "Running in your browser");
    else setMachine("booting", data.step);
  } else if (data.type === "console") {
    $("#boot-log").textContent += `${data.message}\n`;
    $("#boot-log").scrollTop = $("#boot-log").scrollHeight;
  }
});

async function deploy() {
  settings.deployed = true;
  save();
  render();
  if (!("serviceWorker" in navigator)) return setMachine("failed", "This browser has no service workers");
  const existing = await navigator.serviceWorker.getRegistration();
  if (existing?.active) return setMachine("running", "Running in your browser");
  setMachine("booting", "Downloading the app (~90 MB)…");
  await navigator.serviceWorker.register(workerUrl, { scope: "/", type: "module" });
  await navigator.serviceWorker.ready;
  setMachine("running", "Running in your browser");
}

$("#deploy").addEventListener("click", deploy);
$("#fold").addEventListener("click", deploy);
$("#reboot").addEventListener("click", async () => {
  const registration = await navigator.serviceWorker.getRegistration();
  if (!registration?.active) return deploy();
  $("#boot").hidden = false;
  appFrame.hidden = true;
  appFrame.removeAttribute("src");
  $("#boot-log").textContent = "";
  setMachine("booting", "Rebooting Rails…");
  registration.active.postMessage({ type: "reload-rails" });
});
$("#reset").addEventListener("click", async () => {
  for (const r of await navigator.serviceWorker.getRegistrations()) await r.unregister();
  location.reload();
});
$("#terminal-toggle").addEventListener("click", () => { settings.termOpen = !settings.termOpen; save(); render(); });

// Settings
const dialog = $("#settings");
function syncSettings() {
  dialog.querySelectorAll("[data-float]").forEach((c) => (c.checked = !!settings.float[c.dataset.float]));
  $("#float-all").checked = Object.keys(panes).every((id) => settings.float[id]);
  $("#pin-bar").checked = settings.pinned;
}
$("#settings-open").addEventListener("click", () => { syncSettings(); dialog.showModal(); });
dialog.querySelectorAll("[data-float]").forEach((c) => c.addEventListener("change", () => {
  settings.float[c.dataset.float] = c.checked;
  save(); render(); syncSettings();
}));
$("#float-all").addEventListener("change", (e) => {
  Object.keys(panes).forEach((id) => (settings.float[id] = e.target.checked));
  save(); render(); syncSettings();
});
$("#pin-bar").addEventListener("change", (e) => { settings.pinned = e.target.checked; save(); render(); });
$("#layout-reset").addEventListener("click", () => {
  Object.assign(settings, { split: defaults.split, termHeight: defaults.termHeight, float: {}, rects: {} });
  save(); render(); syncSettings();
});

render();
setMachine("off", "Not running");
if (settings.deployed) deploy();
