import { renderToString } from "react-dom/server";
import { I18nProvider, LANGS, type Lang } from "./i18n.tsx";
import App from "./App.tsx";

export { head, sitemap } from "./head.ts";
export { LANGS };

export function render(lang: Lang): string {
  return renderToString(
    <I18nProvider lang={lang}>
      <App />
    </I18nProvider>
  );
}
