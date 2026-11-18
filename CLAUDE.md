# Klipski

Clipboard manager. Tre componenti nello stesso repo:

- `Sources/Klipski/` - app macOS nativa (Swift/AppKit), build con `./build.sh`.
- `windows/` - client Windows nativo (C#/.NET 8/WPF), stesso comportamento del Mac (lo Swift è la specifica), vedi `windows/README.md`.
- `website/` - sito di presentazione (Vite + React), dominio `klipski.martin-trajkovski.it`.

## Release (importante)

Il rilascio è **automatico al bump di versione**, gestito da `.github/workflows/release.yml`.

Flusso per pubblicare una nuova versione:

1. Fai le modifiche.
2. **Bump della versione** in `website/package.json`.
3. Committa includendo il bump.
4. L'utente fa `git push origin main` (il push lo fa sempre l'utente: a Claude i `git push` sono bloccati dai permessi).

Il workflow legge la versione da `website/package.json` e, se il tag `vX.Y.Z`
non esiste ancora, lo crea da solo e pubblica la GitHub Release con il DMG
macOS e lo zip Windows (`Klipski_X.Y.Z_windows_x64.zip`, job `windows` dopo quello macOS). **Non creare il tag a mano.**

- Push su `main` **senza** bump di versione → nessuna release (il job `check` esce con `release=false`).
- Il push di un tag `v*` a mano resta supportato come prima.
- `build.sh` ricava la versione del bundle macOS da `GITHUB_REF_NAME` in CI; in locale usa il default hardcoded (va aggiornato col bump).
- Il sito **non** si aggiorna col workflow: la versione mostrata è compilata da `website/package.json`. Dopo il push va lanciato `deploy.sh` sul server (`ssh root@koski /srv/apps/Klipski/deploy.sh`), che fa solo pull + build del sito.

## Note app macOS

- Menu nativo (`NSMenu`) gestito in `AppDelegate.swift`; viste custom del menu in `MenuViews.swift`.
- Il wrap su/giù del menu principale usa un `CGEventTap` di sessione
  (`MenuArrowWrapper`, attivo solo a menu aperto) perché durante il tracking `NSMenu`
  non inoltra i tasti né agli event monitor né a un first responder in un'altra
  finestra. Richiede il permesso Accessibilità (lo stesso dell'auto-incolla).
- "Apri dove sto scrivendo" (1.1.3, spento di default): con la voce attiva la scorciatoia
  apre il menu con `NSMenu.popUp` al cursore di testo (`Paster.caretLocation()`, via
  Accessibilità sull'app in primo piano), altrimenti al mouse. Il click sull'icona resta
  sotto l'icona. Su Windows non c'è l'interruttore: la scorciatoia apre sempre al cursore
  di testo (`MenuController.CaretPosition()`), altrimenti al mouse.

## Stato al 18/11/2026

- La 1.1.3 è committata in locale e **non pushata**: il push pubblica la release.
- Aperto: in Chrome il menu va al mouse, perché Chrome non dichiara il campo di testo
  attivo finché non ha la modalità accessibilità accesa. Stesso sospetto per le app
  Electron (Slack, Teams). Strada da provare: accendere la modalità accessibilità
  dell'app in primo piano (`AXEnhancedUserInterface` per Chrome, `AXManualAccessibility`
  per Electron) quando l'interruttore è attivo; costa prestazioni a quelle app. Da uno
  script esterno Chrome ha rifiutato `AXEnhancedUserInterface` (errore -25208).
- Il Terminale risponde con un rettangolo vuoto: lì il menu va al mouse, voluto.
- Windows: compila e passano i test di logica, mai provato su un PC.
- Firma: l'app è firmata ad-hoc (Gatekeeper la rifiuta, il permesso Accessibilità si
  azzera a ogni build). Per firmarla serve un certificato Developer ID Application e
  le credenziali di notarizzazione; sul Mac ci sono solo certificati Apple Development.
