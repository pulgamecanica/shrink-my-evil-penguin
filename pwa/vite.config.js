import path from "path";

import { defineConfig } from "vite";
import { VitePWA } from "vite-plugin-pwa";

export default defineConfig({
  base: "./",
  optimizeDeps: {
    exclude: ["@sqlite.org/sqlite-wasm"],
  },
  build: {
    rollupOptions: {
      input: {
        main: path.resolve(__dirname, 'index.html'),
      },
    },
  },
  plugins: [
    // Static hosts serve a folder's index.html; the dev server doesn't for public/, so the docs' links would break
    {
      name: "docs-folder-index",
      configureServer(server) {
        server.middlewares.use((req, _res, next) => {
          if (/^\/docs\/(.*\/)?(\?.*)?$/.test(req.url)) req.url = req.url.replace(/\/(\?.*)?$/, "/index.html$1");
          // What GitHub Pages answers for the app's pages when the worker isn't asked (a hard reload)
          else if (req.url.startsWith("/app/")) req.url = "/404.html";
          next();
        });
      },
    },
    VitePWA({
      srcDir: ".",
      filename: "rails.sw.js",
      strategies: "injectManifest",
      injectRegister: false,
      manifest: false,
      injectManifest: {
        injectionPoint: null,
      },
      devOptions: {
        enabled: true,
      },
    }),
  ],
});
