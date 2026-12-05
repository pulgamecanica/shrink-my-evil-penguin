const KEY = "smep-playground";
const defaults = { split: 50, termHeight: 35, termOpen: false, deployed: false, pinned: false, float: {}, rects: {} };
const settings = { ...defaults, ...JSON.parse(localStorage.getItem(KEY) || "{}") };
const save = () => localStorage.setItem(KEY, JSON.stringify(settings));

const $ = (s) => document.querySelector(s);
const desk = $("#desk");
const panes = { docs: $("#docs"), app: $("#app"), term: $("#term") };
const appFrame = $("#app > iframe");
let topZ = 20;
const site = new URL(".", location.href);
const appScope = new URL("app/", site);
const workerUrl = import.meta.env.MODE === "production" ? new URL("rails.sw.js", site) : "/dev-sw.js?dev-sw";
const registration = () => navigator.serviceWorker.getRegistration(appScope.href);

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
    if (floating && !pane.classList.contains("floating")) pane.style.zIndex = String(++topZ);
    pane.classList.toggle("floating", floating);
    Object.assign(pane.style, floating ? place(settings.rects[id], i) : { left: "", top: "", width: "", height: "", zIndex: "" });
  });

  document.body.classList.toggle("deployed", settings.deployed);
  document.body.classList.toggle("bar-pinned", settings.pinned);
  $("#terminal-toggle").setAttribute("aria-pressed", settings.termOpen);
  $("#deploy").hidden = settings.deployed;
}

// A saved window always lands on screen and big enough to grab, whatever the window size is now
function place(saved, i) {
  const w = clamp(saved?.w || Math.min(760, innerWidth - 160), 280, innerWidth - 16);
  const h = clamp(saved?.h || Math.min(520, innerHeight - 160), 160, innerHeight - 16);
  const x = clamp(saved?.x ?? 80 + i * 40, 0, innerWidth - w);
  const y = clamp(saved?.y ?? 80 + i * 40, 0, innerHeight - h);
  return { left: `${x}px`, top: `${y}px`, width: `${w}px`, height: `${h}px` };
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
function remember(id) {
  const p = panes[id];
  if (!p.offsetWidth || !p.offsetHeight) return;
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
  if (state === "running") showApp();
}

// "Ready" arrives while a new worker is still installing; only an activated one answers the frame's requests
async function activated() {
  const reg = await registration();
  const worker = reg?.active || reg?.waiting || reg?.installing;
  if (!worker) return false;
  if (worker.state !== "activated") await new Promise((r) => worker.addEventListener("statechange", () => worker.state === "activated" && r()));
  return true;
}

async function showApp() {
  if (!(await activated())) return;
  $("#boot").hidden = true;
  appFrame.hidden = false;
  if (!appFrame.getAttribute("src")) appFrame.src = appScope.href;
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
  if ((await registration())?.active) return setMachine("running", "Running in your browser");
  setMachine("booting", "Downloading the app…");
  await navigator.serviceWorker.register(workerUrl, { scope: appScope.pathname, type: "module" });
  if (await activated()) setMachine("running", "Running in your browser");
}

$("#deploy").addEventListener("click", deploy);
$("#fold").addEventListener("click", deploy);
$("#reboot").addEventListener("click", async () => {
  const reg = await registration();
  if (!reg?.active) return deploy();
  $("#boot").hidden = false;
  appFrame.hidden = true;
  appFrame.removeAttribute("src");
  $("#boot-log").textContent = "";
  setMachine("booting", "Rebooting Rails…");
  reg.active.postMessage({ type: "reload-rails" });
});
$("#reset").addEventListener("click", async () => {
  await (await registration())?.unregister();
  location.reload();
});
$("#terminal-toggle").addEventListener("click", () => {
  settings.termOpen = !settings.termOpen;
  save();
  render();
  if (settings.termOpen) termIn.focus();
});

// Terminal: each entry runs in the app's Rails, in the service worker
const termIn = $("#term-in");
const termOut = $("#term-out");
const history = JSON.parse(localStorage.getItem(`${KEY}-history`) || "[]");
let cursor = history.length;
let nextId = 0;
const waiting = new Map();
const print = (text, cls) => {
  const line = document.createElement("span");
  if (cls) line.className = cls;
  line.textContent = `${text}\n`;
  termOut.append(line);
  $("#term-body").scrollTop = $("#term-body").scrollHeight;
};
navigator.serviceWorker?.addEventListener("message", ({ data }) => {
  if (data.type === "console-result") waiting.get(data.id)?.(data.output);
});
async function run(code) {
  const reg = await registration();
  if (!reg?.active) return print("The app isn't running: press Try it first.", "err");
  const id = ++nextId;
  const output = await new Promise((resolve) => {
    waiting.set(id, resolve);
    reg.active.postMessage({ type: "console", id, code });
  });
  waiting.delete(id);
  print(output, /^\w+(::\w+)*(Error|Exception|Invalid|NotFound)\b|^\w+Error:/.test(output.split("\n").at(-1)) ? "err" : undefined);
}
termIn.addEventListener("keydown", async (e) => {
  if (e.key === "Enter" && !e.shiftKey) {
    e.preventDefault();
    const code = termIn.value.trim();
    if (!code) return;
    termIn.value = "";
    if (history.at(-1) !== code) history.push(code);
    localStorage.setItem(`${KEY}-history`, JSON.stringify(history.slice(-200)));
    cursor = history.length;
    if (code === "clear") return (termOut.textContent = "");
    print(code.split("\n").map((l, i) => `${i ? "  ...  " : "irb> "}${l}`).join("\n"), "in");
    termIn.disabled = true;
    await run(code);
    termIn.disabled = false;
    termIn.focus();
  } else if ((e.key === "ArrowUp" || e.key === "ArrowDown") && !termIn.value.includes("\n")) {
    e.preventDefault();
    cursor = clamp(cursor + (e.key === "ArrowUp" ? -1 : 1), 0, history.length);
    termIn.value = history[cursor] ?? "";
  }
});
$("#term-body").addEventListener("click", () => { if (!getSelection().toString()) termIn.focus(); });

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

addEventListener("resize", render);
// Earlier playground builds put the worker on the whole site; it would answer for the docs and this page
navigator.serviceWorker?.getRegistrations().then((all) => all.forEach((r) => r.scope !== appScope.href && r.scope.startsWith(site.href) && r.unregister()));

setInterval(async () => settings.deployed && (await registration())?.active?.postMessage({ type: "ping" }), 20_000);

render();
setMachine("off", "Not running");
if (settings.deployed) deploy();
