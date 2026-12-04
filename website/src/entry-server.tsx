import { renderToString } from "react-dom/server";
import { I18nProvider } from "./i18n.tsx";
import App from "./App.tsx";

export function render(): string {
  return renderToString(
    <I18nProvider initialLang="it">
      <App />
    </I18nProvider>
  );
}
