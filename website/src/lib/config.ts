// Configurazione centrale del sito. I link di download sono placeholder:
// sostituiscili con gli URL reali (GitHub Releases, CDN, ecc.) o passali
// via variabili d'ambiente VITE_DL_* in fase di build.
const env = import.meta.env;

// Iniettata da Vite (define) a partire da npm_package_version (package.json).
declare const __APP_VERSION__: string;
declare const __MACOS_VERSION__: string;
const VERSION = __APP_VERSION__;
const MACOS_VERSION = __MACOS_VERSION__;

// URL di un asset della release di una versione.
const ghAsset = (version: string, file: string) =>
  `https://github.com/GeneralKoski/Klipski/releases/download/v${version}/${file}`;

export const SITE = {
  name: "Klipski",
  tagline: "Il gestore di appunti che mancava al tuo computer",
  description:
    "Klipski è un clipboard manager leggero e nativo: cronologia di testi e immagini, snippet a cartelle, hotkey globale e incolla automatico. Gratis e open source per macOS e Windows.",
  url: "https://klipski.martin-trajkovski.it",
  repo: "https://github.com/GeneralKoski/Klipski",
  version: VERSION,
  author: "Klipski",
};

export interface DownloadTarget {
  label: string;
  // Estensione/formato mostrato all'utente.
  format: string;
  // URL del file da scaricare.
  url: string;
}

export const MACOS_DOWNLOAD: DownloadTarget = {
  label: "macOS",
  format: ".dmg",
  url: env.VITE_DL_MACOS || ghAsset(MACOS_VERSION, `Klipski_${MACOS_VERSION}.dmg`),
};

export const WINDOWS_DOWNLOAD: DownloadTarget = {
  label: "Windows",
  format: ".zip",
  url: env.VITE_DL_WINDOWS || ghAsset(VERSION, `Klipski_${VERSION}_windows_x64.zip`),
};

export type OS = "mac" | "win";

// Sistema dell'utente, per mettere in evidenza il download giusto (null se non è né Mac né Windows).
export function detectOS(): OS | null {
  const nav = navigator as Navigator & { userAgentData?: { platform?: string } };
  const platform = (nav.userAgentData?.platform || navigator.userAgent).toLowerCase();
  if (platform.includes("win")) return "win";
  if (platform.includes("mac")) return "mac";
  return null;
}
