import {
  initRailsVM,
  Progress,
  registerSQLiteWasmInterface,
  RackHandler,
} from "wasmify-rails";

import { setupSQLiteDatabase } from "./database.js";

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

  vm = await initRailsVM("/app.wasm", {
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
  const bootResources = ["/rails.sw.js", "/playground.html", "/playground.js", "/playground.css"];

  if (
    bootResources.find((r) => new URL(event.request.url).pathname.endsWith(r))
  ) {
    console.log(
      "[rails-web] Fetching boot files from network:",
      event.request.url,
    );
    event.respondWith(fetch(event.request.url));
    return;
  }

  const { pathname, origin } = new URL(event.request.url);
  if (origin !== self.location.origin) return; // e.g. the docs' Mermaid and fonts: let the browser fetch them

  if (/^\/(assets|docs|demo)\//.test(pathname)) {
    event.respondWith(fetch(pathname.endsWith("/") ? `${pathname}index.html` : event.request));
    return;
  }

  const viteResources = ["node_modules", "@vite"];

  if (viteResources.find((r) => event.request.url.includes(r))) {
    console.log(
      "[rails-web] Fetching Vite files from network:",
      event.request.url,
    );
    event.respondWith(fetch(event.request.url));
    return;
  }

  return event.respondWith(rackHandler.handle(event.request));
});

self.addEventListener("message", async (event) => {
  console.log("[rails-web] Received worker message:", event.data);

  if (event.data.type === "reload-rails") {
    const progress = new Progress();
    await progress.attach(self);

    progress.updateStep("Reloading Rails application...");

    resetVM();
    await initVM(progress, { debug: event.data.debug });
    progress.updateStep("Ready");
  }

  if (event.data.type === "console") {
    const output = await evalConsole(event.data.code);
    event.source.postMessage({ type: "console-result", id: event.data.id, output });
  }
});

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
