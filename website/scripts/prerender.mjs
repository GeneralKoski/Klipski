import { readFileSync, writeFileSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const ssrDir = join(root, "dist-ssr");

if (!globalThis.navigator) {
  globalThis.navigator = { userAgent: "", language: "it", languages: ["it"] };
}

const { render } = await import(pathToFileURL(join(ssrDir, "entry-server.js")).href);
const file = join(root, "dist", "index.html");
const html = readFileSync(file, "utf8");
const marker = '<div id="root"></div>';
if (!html.includes(marker)) throw new Error("root div non trovato in dist/index.html");
writeFileSync(file, html.replace(marker, `<div id="root">${render()}</div>`));
rmSync(ssrDir, { recursive: true, force: true });
