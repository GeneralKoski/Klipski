// @ts-expect-error i tipi di Node non sono tra le dipendenze del sito
import { readFileSync } from "node:fs";
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

declare const process: { env: Record<string, string | undefined> };

const version = process.env.npm_package_version ?? "1.0.0";
// L'app Mac può restare indietro quando una release è solo per Windows: la sua versione sta in build.sh.
const macosVersion = readFileSync(new URL("../build.sh", import.meta.url), "utf8").match(/^ *VERSION="([\d.]+)"$/m)?.[1] ?? version;

export default defineConfig({
  plugins: [
    react(),
    {
      name: "html-app-version",
      transformIndexHtml: (html) => html.split("__APP_VERSION__").join(version),
    },
  ],
  define: {
    __APP_VERSION__: JSON.stringify(version),
    __MACOS_VERSION__: JSON.stringify(macosVersion),
  },
  build: {
    outDir: "dist",
    sourcemap: false,
  },
});
