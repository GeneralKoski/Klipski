# Klipski

Clipboard manager per Windows e macOS. Tre componenti nello stesso repo:

- `Sources/Klipski/` - app macOS nativa (Swift/AppKit), build con `./build.sh`.
- `windows/` - client Windows nativo (C#/.NET 8/WPF), stesso comportamento del Mac (lo Swift è la specifica), vedi `windows/README.md`.
- `website/` - sito di presentazione (Vite + React), dominio `klipski.martin-trajkovski.it`.

## Mac e Windows sempre insieme (regola)

Ogni modifica a funzioni, finestre, testi o guida va fatta su entrambi i client nella stessa versione:
non si rilascia una novità solo per Mac o solo per Windows. Se una parte non ha senso sull'altro
sistema (es. il DMG, il permesso Accessibilità) va detto prima del rilascio, e si fa comunque
l'equivalente dove esiste. Eccezione: una correzione che serve a un solo sistema può uscire solo lì, se lo
chiede l'utente (vedi "Release solo Windows"). Prima del bump controllare: Swift, C#, `Resources/*.lproj`, le guide Mac e
Windows in `website/src/i18n.tsx`, `windows/README.md`.

## Release (importante)

Il rilascio è **automatico al bump di versione**, gestito da `.github/workflows/release.yml`.

Flusso per pubblicare una nuova versione:

1. Fai le modifiche e scrivi le novità della versione in `Resources/changelog.json`, in tutte le 10 lingue (vedi
   "Novità" sotto).
2. Push senza bump e attesa del workflow "Windows UI" verde (vedi Note client Windows).
3. **Bump della versione** in `website/package.json`, `website/package-lock.json` (due righe in testa), `build.sh`
   e `windows/Klipski.csproj`.
4. Commit e push su `main` con l'account GitHub GeneralKoski. Il rilascio e il deploy del sito si fanno solo con
   l'ok esplicito dell'utente, ogni volta.
5. A release uscita, deploy del sito (ultimo punto qui sotto).

Release solo Windows (correzioni che sul Mac non servono): non alzare la versione in `build.sh`. Il job macOS viene
saltato, la release contiene solo lo zip e il sito tiene il link del Mac alla versione in `build.sh`. Non allegare un
DMG vecchio: il Mac lo reinstallerebbe a ogni controllo. Alla release Mac successiva `build.sh` torna al numero comune.

Se il job macOS viene annullato senza aver eseguito passi (runner in coda oltre 15 minuti) basta
`gh run rerun <id> --failed`. Finché il tag non esiste ogni push su `main` fa partire un secondo rilascio: per un commit di sola
documentazione mettere `[skip ci]` nel messaggio.

Il workflow legge la versione da `website/package.json` e, se il tag `vX.Y.Z`
non esiste ancora, lo crea da solo e pubblica la GitHub Release con il DMG
macOS e lo zip Windows (`Klipski_X.Y.Z_windows_x64.zip`, job `windows` dopo quello macOS). **Non creare il tag a mano.**

- Push su `main` **senza** bump di versione → nessuna release (il job `check` esce con `release=false`).
- Il push di un tag `v*` a mano resta supportato come prima.
- `build.sh` ricava la versione del bundle macOS da `GITHUB_REF_NAME` in CI; in locale usa il default hardcoded (va aggiornato col bump).
- **Firma e notarizzazione (dal 01/12/2026)**: certificato "Developer ID Application:
  DIEFFETECH SRL (GRWGWQY5N5)", scade il 31/12/2027. `build.sh` firma con hardened runtime
  se trova il certificato nel portachiavi (o `SIGN_IDENTITY`), altrimenti ad-hoc. In CI il
  job macOS importa il certificato, firma il DMG, lo notarizza con `notarytool` (chiave API
  App Store Connect `39K34779FT`, accesso Developer, team DIEFFETECH SRL) e fa lo staple.
  Secret del repo: `MACOS_CERT_P12` (base64), `MACOS_CERT_PASSWORD`, `NOTARY_KEY_P8`,
  `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`; senza `MACOS_CERT_P12` il job ripiega sull'ad-hoc.
  Chiave privata, `.p12` con password e `.p8` stanno sul Mac in `~/.klipski-signing`
  (fuori dal repo). Le chiavi API le attiva solo l'Account Holder del team.
- **Finestra del DMG** (icona, freccia, collegamento ad Applicazioni): la CI usa `dmgbuild` con
  `Tools/dmg_settings.py`; lo sfondo in `Resources/dmg/` si rigenera con
  `swift Tools/generate_dmg_background.swift Resources/dmg`. `Klipski.app` deve restare nella radice
  del DMG, perché l'aggiornamento automatico la cerca lì. Prova in locale: `INSTALL=0 ./build.sh`, poi
  `uvx dmgbuild==2.0.0 -s Tools/dmg_settings.py Klipski prova.dmg`. In CI `dmgbuild` e le dipendenze
  sono bloccate con gli hash in `Tools/requirements-dmg.txt`, perché lì il certificato è già sbloccato.
- Il sito **non** si aggiorna col workflow: la versione mostrata è compilata da `website/package.json`. Dopo il push va lanciato `deploy.sh` sul server (`ssh root@koski /srv/apps/Klipski/deploy.sh`), che fa solo pull + build del sito.

## Novità (1.2.5)

- `Resources/changelog.json` è l'elenco delle novità, letto da Mac (`WhatsNew.swift`) e Windows (`WhatsNew.cs`): una voce
  per versione, la più recente in cima, ogni testo nelle 10 lingue (`it`, `en`... `zh-Hans`, `ar`; senza la lingua vale `en`).
  `"os": "mac"` o `"windows"` limita una riga a un sistema. In arabo `⌘` e simili vanno tra `\u2066` e `\u2069`.
  Una versione senza righe per un sistema compare lì con "Modifiche solo per Windows/Mac"; Windows salta le versioni
  precedenti alla sua prima (1.1.0). Lo storico parte dalla 1.0.2, ricostruito da tag e commit (versioni solo tecniche o
  solo sito escluse). La finestra non ha barre di scorrimento: un'ombra in fondo dice che c'è altro sotto.
- All'avvio l'app confronta la versione con l'ultima di cui ha mostrato le novità (Mac: default `whatsNewVersion`, Windows:
  `whatsNewVersion` in settings.json; se manca vale 1.2.4) e mostra tutte quelle successive, anche le versioni saltate. Al
  primo avvio no: c'è il benvenuto. Impostazioni › Generale › Novità le mostra tutte.

## Note sito

- Una pagina per lingua (16/12/2026): inglese in `/`, le altre in `/it/`, `/es/`... (`/zh/` per zh-Hans). `LANGS` in
  `website/src/i18n.tsx` è l'elenco; una lingua nuova va aggiunta anche allo script in testa a `index.html`.
- `scripts/prerender.mjs` scrive a ogni build le pagine e `sitemap.xml` (data dell'ultimo commit in `website/`); titolo,
  descrizione, hreflang e dati strutturati stanno in `src/head.ts`. Non rimettere meta a mano in `index.html`.
- Solo `/` rimanda alla lingua scelta (`klipski-lang`) o a quella del browser; gli altri indirizzi non rimandano mai.
- La sitemap è già inviata in Search Console (proprietà di dominio `martin-trajkovski.it`). "klipski" da solo su Google è
  occupato da un portasci francese: puntare su "clipboard manager" e "alternativa a Clipy".
- Testi arabi: scorciatoie con simboli e parole che iniziano con un punto (`⌘⇧V`, `.NET`) vanno tra `\u2066` e `\u2069`, altrimenti
  si leggono al contrario.

## Snippet immagine (1.2.9)

- `Snippet.imageFile` in snippets.json è il nome di un PNG in `snippet-images/` (separata da `images/`, che la cronologia svuota
  da sola); `content` resta vuoto. Il file si cancella con lo snippet o la cartella. Nei backup al suo posto c'è `imageData` in
  base64: al ripristino l'immagine torna file con un nome nuovo, e un `imageFile` scritto nel backup viene ignorato.
- In Impostazioni › Snippet: pulsante con la foto (ultime 10 immagini copiate o un file) oppure ⌘V/Ctrl+V sull'elenco o nel
  contenuto. L'immagine riempie lo snippet scelto se è vuoto, altrimenti ne crea uno nuovo (`insertImage`/`InsertImage`).
- Una versione precedente alla 1.2.9 ignora le immagini e, salvando, perde il riferimento al file.
- "Controlla ora": `UpdateStatus` (libero, controllo, installazione) spegne il pulsante e scarta i clic successivi, sui due client.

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

- ⌘X, ⌘C, ⌘V e ⌘A nei campi di testo (1.2.8) passano da `EditMenu.swift`, un menu principale mai visibile: senza, in
  un'app della barra dei menu funziona solo il clic destro. Manca ⌘Z: l'editor degli snippet non tiene gli annullamenti.
- Aggiornamenti (1.1.5): `Updater.swift` legge l'ultima release GitHub all'avvio e ogni 6 ore;
  dalla 1.1.9 il menu mostra "Aggiorna alla versione X" solo se c'è una versione nuova (il
  controllo manuale è in Impostazioni › Generale), e con "Aggiorna automaticamente" (acceso di
  default, chiave `autoUpdate`) il controllo in background installa da solo, ma non a menu o
  Impostazioni aperti: lì riprova al controllo successivo. Al clic ricontrolla sempre GitHub,
  senza cache HTTP. Scarica il DMG,
  verifica con `codesign -R` che sia firmato dal team GRWGWQY5N5, e una shell staccata
  sostituisce il bundle dopo l'uscita (rimette il vecchio se lo spostamento fallisce), toglie i file
  temporanei e riavvia. Un'installazione alla volta: un secondo clic mentre è in corso non fa nulla (1.2.3). Le release devono quindi restare firmate Developer ID, altrimenti l'aggiornamento
  le rifiuta.
- Scorciatoia (1.1.5): toggle. A menu aperto `MenuArrowWrapper` intercetta la scorciatoia e
  chiude il menu; le pressioni entro 0,3 s dalla chiusura sono ignorate. Il tap agisce e si
  riaccende (dopo un timeout) solo a menu aperto: acceso a menu chiuso si mangerebbe la
  scorciatoia. Aperto dalla scorciatoia, il menu evidenzia la prima voce (Testi). Con il menu
  aperto ⌘V apre Impostazioni.
- Scorciatoie per cartella (1.1.6): `SnippetFolder.hotKeyCode/hotKeyModifiers` (facoltativi in
  snippets.json), impostate con il clic destro sulla cartella in Impostazioni ›
  Snippet: "Imposta scorciatoia…" apre un dialogo con il registratore, "Rimuovi scorciatoia". Ogni cartella registra un `HotKeyManager` con id 100+indice; il gestore Carbon risponde
  solo al proprio id, le altre pressioni passano oltre. La scorciatoia apre il menu completo,
  evidenzia la cartella (tag 1000+indice) e la apre con una freccia destra simulata
  (`Paster.pressKey`). A menu aperto la scorciatoia di una cartella salta lì, quella principale
  chiude. Nel menu la scorciatoia della cartella sta nel titolo (le voci con sottomenu non
  mostrano il keyEquivalent), allineata a destra dopo la voce più larga; icona SF "folder".
- Paginazione (1.1.9): "Testi per pagina" (Impostazioni › Cronologia; chiave `textPageSize`,
  0 = non paginato, default 20). Paginato, il menu mostra le pagine "1–20", "21–40"... al posto
  di "Testi (N)"; ogni pagina ha in cima un campo di ricerca che cerca in tutto lo storico.
- Impostazioni (1.1.9, ex Personalizza): `SettingsWindowController` con barra laterale
  (Generale, Cronologia, Snippet, Dati) e gruppi arrotondati (`NSBox` custom); parla con l'app
  tramite il protocollo `SettingsHost`, implementato da `AppDelegate`. Il menu tiene solo
  pagine/Testi, Immagini, cartelle, Impostazioni…, Esci: interruttori e "Pulisci cronologia" sono solo
  nelle Impostazioni.
- Impostazioni › Snippet (1.2.2): tre colonne, l'ultima è solo il contenuto. Invio o doppio clic rinominano
  sul posto cartelle e snippet (Esc annulla), → e ← passano da una colonna all'altra, Esc esce dal contenuto,
  il clic destro dà le azioni della riga (scorciatoie solo sulle cartelle). Il riordino passa tutto da `moveRow`:
  selezione, `editingFolder` ed `editingSnippet` seguono l'elemento, non la posizione. Il trascinamento lo gestisce
  `ReorderColumn` su tutta la colonna, non NSTableView (che non ricalcola la posizione dentro la stessa zona).
- Pagine (1.2.2): dopo una rimozione `refreshTextMenus` ricalcola titoli e contenuto di tutte le pagine del
  menu aperto; l'ultima, se resta vuota, si nasconde.
- Anteprime (1.2.2): immagini con Spazio (dal tap, quindi con l'Accessibilità; senza resta automatica), come
  nel Finder; finché è aperta segue l'evidenziazione. Snippet: `SnippetPreview.swift`, testo accanto ai menu,
  chiave `snippetPreview` (0 mai, 1 con ritardo, 2 subito, default 2), anche nel backup.
- Rimozione di una voce (1.2.1): ⌘⌫ (o Canc) sulla voce evidenziata di Testi e Immagini la toglie e lascia
  il menu aperto. Il tasto arriva dal tap di `MenuArrowWrapper`, quindi serve l'Accessibilità: senza, il
  suggerimento in fondo alle voci non compare. Canc corregge la ricerca finché c'è testo dopo il cursore;
  ⌫ da solo non toglie mai nulla, e tenendo premuto se ne toglie una sola. Le voci si ritrovano per id
  (`NSMenuItem.identifier`), non per posizione.
- Il cursore del campo di ricerca è disegnato da `MenuSearchField`: la finestra di un menu non è mai
  attiva e macOS lì non lo mostra.
- Benvenuto: `WelcomeWindowController` si apre solo al primo avvio (nessuna chiave `textLimit` nei
  defaults), quindi chi aggiorna non la vede. Dice dove sta la K e raccoglie scorciatoia, permesso
  Accessibilità (al primo avvio il prompt di sistema parte solo dal suo pulsante) e avvio al login.
  Le righe sono in `FormLayout.swift`, in comune con le Impostazioni.

## Note client Windows

- Parità con il Mac 1.1.9 raggiunta nella 1.2.0 (`Version` nel csproj): menu con pagine, cartelle e
  scorciatoie, Impostazioni a quattro sezioni, aggiornamento automatico, importazione da Clipy.
  Rilasciata il 03/12/2026 dopo la prova dell'utente (la stessa release ripubblica il DMG Mac senza cambi).
- Aggiornamento (`windows/Updater.cs`): ultima release GitHub, asset `_windows_x64.zip`, controllo
  all'avvio e ogni 6 ore. Copia il nuovo exe come `Klipski.exe.new`, rinomina l'exe in uso in
  `Klipski.exe.old`, mette il `.new` al suo posto e lo riavvia con `--updated` (aspetta il mutex
  di istanza singola); se un passo fallisce rimette il vecchio, il `.old` si cancella all'avvio
  successivo. Spento con `--data-dir`. L'exe non è firmato: nessuna verifica della firma.
- Le scorciatoie per cartella stanno in `snippets.json` nel formato Mac (codici tasto Carbon,
  modificatori cmd/shift/option/control) e si convertono con `MacKeys` (`Backup.cs`), così il file
  resta leggibile dal Mac e dalle versioni precedenti.
- Rimozione di una voce (1.2.1): Canc, stesse regole del Mac (`MenuController.OnKey`, `MenuEntry.Remove`).
  Dopo la rimozione il mouse fermo non sposta l'evidenziazione (`MenuPopup.CursorMoved`).
- Benvenuto (1.2.1): `WelcomeWindow.cs`, solo al primissimo avvio (manca `snippets.json`), con scorciatoia
  e avvio al login; nessun permesso da chiedere. Riusa righe e gruppi di `SettingsWindow`.
- 1.2.2: stesse novità del Mac. Pagine con `MenuEntry.LiveTitle` (null = pagina sparita), anteprime in
  `Overlay.cs`, rinomina e tastiera in `SettingsWindow.BeginRename/EnableKeys` (anche F2), trascinamento con
  la linea di inserimento `InsertionLine`.
- "Importa da Clipy" (`windows/ClipyImporter.cs`, Impostazioni › Dati) legge l'XML
  esportato da Clipy sul Mac e aggiunge le cartelle in coda, come `ClipyImporter.swift`.
- Prova della UI senza un PC: `windows/UiTests` apre menu e Impostazioni su un desktop Windows vero con tastiera
  e mouse simulati. Gira nel workflow "Windows UI" a ogni push che tocca `windows/` o `Resources/` e lascia le
  foto nell'artifact `ui-shots`. Prima di alzare la versione: push senza bump, aspettare che sia verde, guardare le foto.

## Stato al 01/01/2027

- 1.1.3 rilasciata il 01/12/2026 (prima release firmata e notarizzata). 1.1.4 mai
  pubblicata: la 1.1.5 è uscita subito per provare l'aggiornamento dalla 1.1.4 locale. 1.1.6 rilasciata il 01/12 con le scorciatoie per cartella, 1.1.7 con il ricontrollo al clic su aggiorna, 1.1.8 senza cache nel controllo, 1.1.9 il 03/12 con paginazione, nuove Impostazioni, menu
  ripulito e aggiornamento automatico. 1.2.0 il 03/12: client Windows alla pari con il Mac.
- 1.2.1 il 15/12/2026: DMG con la finestra "trascina in Applicazioni", finestra di benvenuto al primo avvio
  su Mac e Windows, rimozione di una singola voce dallo storico, cursore visibile nella ricerca, guida del sito corretta (via "Apri comunque" su Mac, "Impostazioni…" su Windows).
- 1.2.2 il 15/12/2026: pagine aggiornate dal vivo, anteprime, Impostazioni › Snippet da tastiera, pagina Dati
  (ex Backup) divisa in Esporta e Importa.
- 1.2.3 il 15/12/2026: su Mac due clic su "Controlla ora" non fanno più partire due aggiornamenti insieme (su
  Windows il blocco c'era già). Nessun'altra novità per Windows. Lo storico resta in chiaro sul disco, per scelta dell'utente.
- 1.2.4 il 15/12/2026, solo Windows: l'anteprima delle immagini sta davanti ai menu, come già sul Mac (che resta alla 1.2.3).
- Sito il 16/12/2026, senza release dell'app: pagine per lingua online, sitemap riletta da Google (10 pagine), indicizzazione
  richiesta per `/` e `/it/`, Vite 8 (`npm audit` a 0). Da ricontrollare in Search Console a metà gennaio 2027.
- 1.2.5 il 20/12/2026, Mac e Windows: finestra Novità dopo l'aggiornamento (anche da Impostazioni › Generale) e dialogo della
  scorciatoia per cartella già in ascolto. `build.sh` è tornato al numero comune. Da verificare dall'utente: la finestra
  Novità dopo l'aggiornamento automatico vero, sul Mac (dalla 1.2.3) e su Windows (dalla 1.2.4).
- 1.2.6 il 20/12/2026, Mac e Windows: storico completo delle Novità dalla 1.0.2, riga "Modifiche solo per..." per le
  versioni dell'altro sistema, finestra senza barre e con l'ombra in fondo (sul Mac con barre sempre visibili scorreva di lato).
- 1.2.7 il 20/12/2026, correzione solo Mac (Windows stessa build con la riga "solo per Mac"): nella 1.2.6 le Novità non andavano
  a capo. La CI compila con l'SDK di macOS 15.5 (runner `macos-15`), più vecchio di quello locale, e lì l'autoresizing in larghezza
  di una NSTextView dentro una NSScrollView le sommava la larghezza della clip view (424 → 848). Le prove locali di finestre AppKit
  vanno fatte anche linkando con `-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker 15.5`.
- 1.2.8 il 29/12/2026, correzione solo Mac (Windows stessa build con la riga "solo per Mac"): ⌘V, ⌘C, ⌘X e ⌘A nei campi di testo.
  Rilascio riuscito al secondo tentativo (il primo annullato per mancanza di runner macOS). Sito aggiornato.
- 1.2.9 il 01/01/2027, Mac e Windows: immagini negli snippet e stato di caricamento su "Controlla ora". Sito aggiornato.
- Chrome ed Electron: non dichiarano il campo attivo finché la loro accessibilità è spenta.
  Con "Apri dove sto scrivendo" attivo, quando un'app passa in primo piano
  `Paster.enableAccessibility` imposta `AXManualAccessibility` (Electron; le app native lo
  ignorano) e, solo sui browser Chromium in elenco, `AXEnhancedUserInterface`. Chrome
  risponde -25208 ma lo applica. Costa un po' di prestazioni a quelle app.
- Se il rettangolo del cursore è vuoto (Slack a campo vuoto) il menu va sotto il campo,
  purché sia alto al massimo 120 punti; il Terminale (area grande) resta al mouse, voluto.
- VS Code non dichiara il campo nemmeno con `AXManualAccessibility`: lì il menu va al mouse.
- Windows: l'utente lo usa ogni giorno; dalla 1.2.0 si aggiorna da solo. La 1.2.3 l'ha provata sul suo PC: tutto a
  posto tranne l'anteprima delle immagini, corretta nella 1.2.4.
- Idee scartate dall'utente il 20/12/2026: annulla dopo un'eliminazione, voci fissate, app escluse, variabili negli snippet.
  Incolla con formattazione c'era ed è stato tolto perché non gli piaceva.
- Firma: dal 01/12/2026 Developer ID Dieffetech + notarizzazione (vedi sezione Release),
  esito "Notarized Developer ID". La prima release firmata dalla CI è stata la 1.1.3.
