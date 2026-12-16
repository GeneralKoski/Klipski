import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { I18nProvider, langFromPath } from "./i18n.tsx";
import App from "./App.tsx";
import "./styles.css";

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <I18nProvider lang={langFromPath(location.pathname)}>
      <App />
    </I18nProvider>
  </StrictMode>
);
