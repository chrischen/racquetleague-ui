// The apps' bundle: kiosk-app.html → dist/kiosk-app/index.html (dinkhunt
// apps/kiosk copies it into its web view assets). Same plugins as the website;
// served on 5174 in development, which the app's devUrl points at.
import { renameSync } from "node:fs";
import { resolve } from "node:path";
import { defineConfig, mergeConfig, type Plugin } from "vite";
import base from "./vite.config";

const outDir = "dist/kiosk-app";

// The app's web view asks for the root: Tauri's dev proxy prefixes every
// request with the devUrl (a path there would prefix them all), and a built app
// serves index.html. Answer it with the kiosk page, not the website's.
const kioskAtRoot = (): Plugin => ({
  name: "kiosk-app-at-root",
  configureServer(server) {
    server.middlewares.use((req, _res, next) => {
      if (req.url === "/" || req.url?.startsWith("/?") || req.url === "/index.html") req.url = "/kiosk-app.html";
      next();
    });
  },
  closeBundle() {
    renameSync(resolve(outDir, "kiosk-app.html"), resolve(outDir, "index.html"));
  },
});

// The website's config, less what only the website ships: precompressed
// copies (the app reads its assets from disk) and the public/ dir (service
// worker, icons, labs).
const website = { ...base, plugins: base.plugins?.filter((p) => !(p && "name" in p && p.name === "vite-plugin-compression")) };

export default mergeConfig(
  website,
  defineConfig({
    publicDir: false,
    // Relative asset URLs: the app serves the bundle from its own origin.
    base: "./",
    plugins: [kioskAtRoot()],
    // Scan only the kiosk's own entry for dependencies to pre-bundle.
    optimizeDeps: { entries: ["kiosk-app.html"] },
    server: { port: 5174, strictPort: true, host: process.env.TAURI_DEV_HOST || "localhost" },
    build: {
      outDir,
      manifest: false,
      sourcemap: false, // not shipped inside the app
      rollupOptions: { input: "kiosk-app.html" },
    },
  }),
);
