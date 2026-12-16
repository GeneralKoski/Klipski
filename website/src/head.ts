import { DICTS, LANGS, type Lang } from "./i18n";
import { SITE } from "./lib/config";

const IMAGE = `${SITE.url}/og-image-v2.png`;

const esc = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

const ALTERNATES = [
  ...LANGS.map((l) => ({ hreflang: l.code as string, href: SITE.url + l.path })),
  { hreflang: "x-default", href: `${SITE.url}/` },
];

export function head(lang: Lang): string {
  const { path, locale } = LANGS.find((l) => l.code === lang)!;
  const t = DICTS[lang];
  const url = SITE.url + path;
  const title = esc(t.pageTitle);
  const description = esc(t.hero.lede);

  const website = {
    "@type": "WebSite",
    "@id": `${SITE.url}/#website`,
    name: SITE.name,
    alternateName: ["Klipski Clipboard Manager", "klipski.martin-trajkovski.it"],
    url: `${SITE.url}/`,
    inLanguage: LANGS.map((l) => l.code),
  };
  const app = {
    "@type": "SoftwareApplication",
    "@id": `${SITE.url}/#app`,
    name: SITE.name,
    operatingSystem: "macOS 14+, Windows 10, Windows 11",
    applicationCategory: "UtilitiesApplication",
    offers: { "@type": "Offer", price: "0", priceCurrency: "EUR" },
    description: t.hero.lede,
    url,
    inLanguage: LANGS.map((l) => l.code),
    softwareVersion: SITE.version,
    datePublished: "2026-06-16",
    author: { "@type": "Person", name: "Martin Trajkovski", url: "https://martin-trajkovski.it/" },
    image: IMAGE,
    screenshot: IMAGE,
    downloadUrl: `${SITE.repo}/releases/latest`,
    sameAs: SITE.repo,
    license: "https://opensource.org/license/mit",
  };
  const jsonLd = JSON.stringify({ "@context": "https://schema.org", "@graph": [website, app] }).replace(/</g, "\\u003c");

  return [
    `<title>${title}</title>`,
    `<meta name="description" content="${description}" />`,
    `<meta name="author" content="Martin Trajkovski" />`,
    `<link rel="canonical" href="${url}" />`,
    ...ALTERNATES.map((a) => `<link rel="alternate" hreflang="${a.hreflang}" href="${a.href}" />`),
    `<meta property="og:type" content="website" />`,
    `<meta property="og:site_name" content="${SITE.name}" />`,
    `<meta property="og:title" content="${title}" />`,
    `<meta property="og:description" content="${description}" />`,
    `<meta property="og:url" content="${url}" />`,
    `<meta property="og:image" content="${IMAGE}" />`,
    `<meta property="og:image:width" content="2400" />`,
    `<meta property="og:image:height" content="1350" />`,
    `<meta property="og:image:alt" content="${esc(t.hero.tagline)}" />`,
    `<meta property="og:locale" content="${locale}" />`,
    ...LANGS.filter((l) => l.code !== lang).map((l) => `<meta property="og:locale:alternate" content="${l.locale}" />`),
    `<meta name="twitter:card" content="summary_large_image" />`,
    `<meta name="twitter:title" content="${title}" />`,
    `<meta name="twitter:description" content="${description}" />`,
    `<meta name="twitter:image" content="${IMAGE}" />`,
    `<script type="application/ld+json">${jsonLd}</script>`,
  ].join("\n    ");
}

export function sitemap(lastmod: string): string {
  const alternates = ALTERNATES.map(
    (a) => `    <xhtml:link rel="alternate" hreflang="${a.hreflang}" href="${a.href}" />`
  ).join("\n");
  const urls = LANGS.map(
    (l) => `  <url>\n    <loc>${SITE.url}${l.path}</loc>\n    <lastmod>${lastmod}</lastmod>\n${alternates}\n  </url>`
  ).join("\n");
  return `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">
${urls}
</urlset>
`;
}
