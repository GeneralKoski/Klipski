import { SITE } from "../lib/config";
import { LANGS, fmt, storeLang, useI18n } from "../i18n";

export function Footer() {
  const { t, lang } = useI18n();
  return (
    <footer className="footer">
      <div className="footer-inner">
        <p className="footer-brand">
          <span className="brand-mark" aria-hidden="true">K</span>
          {SITE.name}
        </p>
        <p className="footer-meta">{fmt(t.footer.meta, { version: SITE.version })}</p>
        <nav className="footer-nav" aria-label={SITE.name}>
          <a href="#features">{t.nav.features}</a>
          <a href="#install">{t.nav.install}</a>
          <a href={SITE.repo} target="_blank" rel="noreferrer noopener">
            GitHub
          </a>
        </nav>
        <nav className="footer-langs" aria-label="Language">
          {LANGS.map((l) => (
            <a
              key={l.code}
              href={l.path}
              lang={l.code}
              hrefLang={l.code}
              aria-current={l.code === lang ? "page" : undefined}
              onClick={() => storeLang(l.code)}
            >
              {l.label}
            </a>
          ))}
        </nav>
        <p className="footer-privacy">{t.footer.privacy}</p>
      </div>
    </footer>
  );
}
