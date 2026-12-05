import {
  initRailsVM,
  Progress,
  registerSQLiteWasmInterface,
  RackHandler,
} from "wasmify-rails";

import { setupSQLiteDatabase } from "./database.js";

// Rails answers under this worker's scope (".../app/"); the build's files sit next to the playground, or in the
// bucket VITE_APP_URL names (app.wasm and the Rails assets of one build, together)
const scope = new URL(self.registration.scope);
const prefix = scope.pathname.replace(/\/$/, "");
const site = new URL("..", scope);
const build = new URL(import.meta.env.VITE_APP_URL || site.href);

let db = null;

const initDB = async (progress) => {
  if (db) return db;

  progress?.updateStep("Initializing SQLite database...");
  db = await setupSQLiteDatabase();
  progress?.updateStep("SQLite database created.");

  return db;
};

let vm = null;

const initVM = async (progress, opts = {}) => {
  if (vm) return vm;

  if (!db) {
    await initDB(progress);
  }

  registerSQLiteWasmInterface(self, db);

  let redirectConsole = true;

  vm = await initRailsVM(new URL("app.wasm", build).href, {
    env: [`PLAYGROUND_PREFIX=${prefix}`],
    database: { adapter: "sqlite3_wasm" },
    progressCallback: (step) => {
      progress?.updateStep(step);
    },
    outputCallback: (output) => {
      if (!redirectConsole) return;
      progress?.notify(output);
    },
    ...opts,
  });

  // Ensure schema is loaded
  progress?.updateStep("Preparing database...");
  vm.eval("ActiveRecord::Tasks::DatabaseTasks.prepare_all");

  redirectConsole = false;

  return vm;
};

const resetVM = () => {
  vm = null;
};

const installApp = async () => {
  const progress = new Progress();
  await progress.attach(self);

  try {
    await initDB(progress);
    await initVM(progress);
    progress.updateStep("Ready");
  } catch (error) {
    progress.updateStep("Boot failed: see the log below.");
    progress.notify(String(error?.message || error));
    throw error;
  }
};

self.addEventListener("activate", (event) => {
  console.log("[rails-web] Activate Service Worker");
});

self.addEventListener("install", (event) => {
  console.log("[rails-web] Install Service Worker");
  event.waitUntil(installApp().then(() => self.skipWaiting()));
});

const rackHandler = new RackHandler(initVM, { assumeSSL: true });

self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  if (url.origin !== self.location.origin || !url.pathname.startsWith(`${prefix}/`)) return;

  const rest = url.pathname.slice(prefix.length + 1);
  if (rest.startsWith("assets/")) return event.respondWith(fetch(new URL(rest, build)));
  if (rest.startsWith("demo/")) return event.respondWith(fetch(new URL(rest, site)));
  event.respondWith(rackHandler.handle(event.request));
});

// waitUntil keeps the worker alive until the work is done; the page's pings keep it from idling out (which
// would drop the in-memory database and boot Rails again)
self.addEventListener("message", (event) => {
  if (event.data.type === "reload-rails") event.waitUntil(reload(event.data.debug));
  if (event.data.type === "console") {
    event.waitUntil(evalConsole(event.data.code).then((output) => event.source.postMessage({ type: "console-result", id: event.data.id, output })));
  }
});

const reload = async (debug) => {
  const progress = new Progress();
  await progress.attach(self);
  progress.updateStep("Reloading Rails application...");
  resetVM();
  await initVM(progress, { debug });
  progress.updateStep("Ready");
};

// The playground's terminal: a Rails console in the running app. Locals live on in one binding, like irb.
const evalConsole = async (code) => {
  const vm = await initVM();
  self.consoleCode = code;
  return vm.eval(`
    require "stringio"
    $console_binding ||= TOPLEVEL_BINDING.dup
    code = JS.global[:consoleCode].to_s
    out = StringIO.new
    stdout, $stdout = $stdout, out
    begin
      result = $console_binding.eval(code, "(console)")
      out.string + "=> " + result.inspect
    rescue Exception => e
      out.string + "#{e.class}: #{e.message}"
    ensure
      $stdout = stdout
    end
  `).toString();
};
