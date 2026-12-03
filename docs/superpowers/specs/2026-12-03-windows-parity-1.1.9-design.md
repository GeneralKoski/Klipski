# Client Windows alla pari con il Mac 1.1.9

## Perché

Il client Windows (`windows/`, C# .NET 8 WPF) è fermo alla 1.1.3: le release 1.1.5-1.1.9 hanno
cambiato solo l'app macOS, e lo zip Windows della 1.1.9 è la stessa app con un numero nuovo.
L'utente usa Klipski su Windows ogni giorno (Win+V) e vuole che sembri e si comporti come sul Mac:
stessa struttura del menu, Impostazioni a quattro sezioni, stesse funzioni.

Lo Swift in `Sources/Klipski/` resta la specifica: dove questo documento non dice altro, il
comportamento è quello del Mac 1.1.9 (`AppDelegate.swift`, `SettingsWindowController.swift`,
`Updater.swift`, `MenuViews.swift`, `SnippetStore.swift`).

## Obiettivi

1. **Menu come il Mac 1.1.9.** Voci, in ordine: pagine di testi (o "Testi (N)" se non paginato),
   Immagini, separatore, cartelle snippet (icona cartella a sinistra, scorciatoia della cartella in
   grigio allineata a destra), separatore, "Impostazioni…" (`Ctrl+V` a menu aperto),
   "Aggiorna alla versione X" / "Aggiornamento in corso…" solo quando serve, "Pulisci cronologia",
   "Esci" (`Ctrl+Q`). Spariscono dal menu "Incolla automaticamente" e "Avvia al login" (vanno nelle
   Impostazioni); "Personalizza…" diventa "Impostazioni…" ovunque.
2. **Paginazione testi.** Chiave `textPageSize` in `settings.json` (default 20, 0 = non paginato,
   preset 10/20/30/50). Paginato: voci "1–20", "21–40"... al posto di "Testi (N)"; ogni pagina è un
   sottomenu con il campo di ricerca in cima. Senza ricerca mostra i testi della pagina, con la
   ricerca i risultati di tutto lo storico.
3. **Scorciatoia a toggle e prima voce evidenziata.** Premuta a menu aperto lo chiude; le pressioni
   entro 0,3 s dalla chiusura sono ignorate. Aperto dalla scorciatoia, il menu evidenzia la prima voce.
4. **Scorciatoie per cartella.** Ogni cartella può averne una (Impostazioni › Snippet, menu ⋯ o clic
   destro sulla cartella: "Imposta scorciatoia…" con dialogo e registratore, "Rimuovi scorciatoia").
   Apre il menu completo con la cartella evidenziata e il suo sottomenu aperto. A menu aperto la
   scorciatoia di una cartella salta lì, quella principale chiude. Si riregistrano a ogni modifica
   degli snippet.
5. **Impostazioni nuove.** Finestra con barra laterale (Generale, Cronologia, Snippet, Backup, con
   icona) e la versione "Klipski X.Y.Z" in basso; a destra pagine con titolo e gruppi arrotondati di
   righe "etichetta + sottotitolo grigio | controllo", come `group`/`row` del Mac. Contenuti:
   - Generale: scorciatoia (registratore), Lingua, Avvia al login; gruppo Incolla: Incolla
     automaticamente (senza "Apri dove sto scrivendo": su Windows il menu va sempre al cursore di
     testo, scelta già presa e annotata in CLAUDE.md); gruppo Aggiornamenti: "Klipski X.Y.Z / Controllo
     automatico ogni 6 ore" con "Controlla ora", "Aggiorna automaticamente".
   - Cronologia: Testi da tenere, Immagini da tenere, Testi per pagina (controllo segmentato
     "Non paginato/10/20/30/50"); gruppo a parte: Pulisci cronologia con pulsante rosso "Pulisci".
   - Snippet: tre colonne in riquadri arrotondati (Cartelle con +, −, ⋯; Snippet della cartella con
     "Nome · N snippet" in testa, +, −; editor Titolo/Contenuto). Doppio clic sulla cartella la
     rinomina, sugli snippet no. L'elenco snippet mostra solo il titolo. Riordino trascinando.
   - Backup: Esporta dati, Importa dati.
   Titolo finestra "Klipski - Preferenze".
6. **Aggiornamento automatico.** Controllo all'avvio e ogni 6 ore su
   `api.github.com/repos/GeneralKoski/Klipski/releases/latest` (senza cache), asset che finisce con
   `_windows_x64.zip`, versione confrontata con quella dell'exe. Chiave `autoUpdate` (default true):
   se attiva e menu e Impostazioni sono chiusi, installa da sola; altrimenti la voce compare nel menu.
   "Controlla ora" e la voce di menu ricontrollano sempre prima di installare e mostrano "Klipski è
   aggiornato" / "Aggiornamento non riuscito" come il Mac. Installazione: scarica lo zip in `%TEMP%`,
   estrae `Klipski.exe`, rinomina l'exe in uso in `Klipski.exe.old`, mette il nuovo al suo posto,
   lo avvia e chiude l'app corrente; all'avvio si cancella `Klipski.exe.old` se c'è (se è ancora
   bloccato si riprova al prossimo avvio). Il nuovo exe deve partire anche se il vecchio tiene
   ancora il mutex di istanza singola (`Program.cs`): aspetta che si liberi. Errori: silenziosi nel
   controllo in background (si riprova al successivo), mostrati solo su "Controlla ora" o sulla
   voce di menu. Una release senza lo zip Windows (il job Windows parte dopo quello macOS) conta
   come "nessun aggiornamento". Con `--data-dir` (build di prova) l'aggiornamento è spento.
7. **Backup** include `textPageSize` come il Mac.
8. **Stringhe** nuove in tutte le lingue di `Localization.cs`, prese dai `Localizable.strings` del Mac.

## Non obiettivi

- La riga del permesso Accessibilità (su Windows non c'è). "Importa da Clipy" era escluso ma è
  stato aggiunto su richiesta dell'utente il 03/12: legge l'XML esportato da Clipy sul Mac.
- Firma dell'exe, installer, voce in "App installate".
- Cambi al client Mac, al sito o al workflow di release.

## Anti-obiettivi

- Perdere o riscrivere in formato diverso i dati in `%APPDATA%\Klipski`: `snippets.json` deve restare
  leggibile dal Mac e dalla versione Windows precedente.
- Un aggiornamento che lascia l'utente senza exe funzionante: se un passo fallisce dopo la
  rinomina, l'exe vecchio torna al suo posto.
- Test automatici che toccano i dati veri o simulano tasti mentre l'utente usa il PC.

## Vincoli

- **Codici delle scorciatoie per cartella.** In `snippets.json` (condiviso con il Mac e nei backup)
  `hotKeyCode`/`hotKeyModifiers` restano nel formato Mac (codici tasto Carbon, modificatori
  cmd/shift/option/control). Su Windows si convertono con le tabelle già in `Backup.cs`
  (Ctrl ↔ ⌘, Alt ↔ ⌥, Shift ↔ ⇧, Win ↔ ⌃) in lettura e scrittura. Una combinazione non mappabile
  non si registra.
- Scorciatoie globali con `RegisterHotKey` (id distinti per la principale e per ogni cartella).
- Versione dell'app: quella dell'assembly (la CI pubblica con `-p:Version=X.Y.Z`).
- Build e test come da `windows/README.md` e dalla memoria di progetto: `dotnet.exe` lato Windows su
  una copia in `%TEMP%`, test di logica con `dotnet run -c Release --project Tests`, prove dell'app
  con `--data-dir`, mai su `%APPDATA%\Klipski`.

## Approcci considerati

- **Portare tutto nel client WPF esistente (scelto).** Il menu è già una finestra disegnata a mano
  e può avere qualsiasi aspetto; si estende quello che c'è.
- Riscrivere il client in WinUI 3 o Avalonia: nessun guadagno, si butta codice funzionante.
- Interfaccia unica Mac/Windows: il Mac perderebbe il menu nativo.

## Lasciato a chi costruisce

Struttura delle classi, come si disegnano switch e controllo segmentato in WPF (stile in
`Fluent.xaml`), misure precise, come mappare l'aggiornamento sulle classi esistenti
(`AppController`, `MenuController`, `SettingsWindow`).

## Versione

`Version` nel csproj (oggi 1.0.10, usata dalle build locali) passa a **1.2.0**, la release
prevista: così la build di prova non si "aggiorna" alla vecchia 1.1.9 Windows. La release ufficiale
è un bump a 1.2.0 in `website/package.json`; il workflow ricompila e pubblica anche il DMG Mac, che
per gli utenti Mac è un aggiornamento senza cambi (accettato, il workflow non si tocca).

## Verifica

Test di logica per: paginazione (pagine e ricerca su tutto lo storico), conversione scorciatoie
cartella Mac ↔ Windows, confronto versioni e scelta dell'asset, `textPageSize` nel backup.
Poi prova locale dell'utente con l'exe compilato; la release ufficiale (bump in
`website/package.json`) solo dopo il suo ok.
