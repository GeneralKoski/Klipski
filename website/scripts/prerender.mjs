import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const dist = join(root, "dist");
const ssrDir = join(root, "dist-ssr");

if (!globalThis.navigator) {
  globalThis.navigator = { userAgent: "", language: "en", languages: ["en"] };
}

const { render, head, sitemap, LANGS } = await import(pathToFileURL(join(ssrDir, "entry-server.js")).href);
const template = readFileSync(join(dist, "index.html"), "utf8");

function fill(html, pattern, value) {
  if (!pattern.test(html)) throw new Error(`${pattern} non trovato in dist/index.html`);
  return html.replace(pattern, () => value);
}

// Una pagina per lingua: l'inglese nella radice, le altre in /it/, /es/...
for (const { code, path, dir } of LANGS) {
  let html = fill(template, /<html lang="en">/, `<html lang="${code}" dir="${dir}">`);
  html = fill(html, /<!-- seo:[\s\S]*?<!-- \/seo -->/, head(code));
  html = fill(html, /<div id="root"><\/div>/, `<div id="root">${render(code)}</div>`);
  mkdirSync(join(dist, path), { recursive: true });
  writeFileSync(join(dist, path, "index.html"), html);
}

const lastmod = execFileSync("git", ["log", "-1", "--format=%cs", "--", "."], { cwd: root, encoding: "utf8" }).trim();
writeFileSync(join(dist, "sitemap.xml"), sitemap(lastmod));
rmSync(ssrDir, { recursive: true, force: true });
