# Client Windows alla pari con il Mac 1.1.9 - piano

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** portare nel client Windows (`windows/`) menu, Impostazioni e funzioni del Mac 1.1.5-1.1.9.

**Architecture:** si estende il client WPF esistente. Logica pura (paginazione, conversione
scorciatoie, scelta release) in file compilati anche dal progetto `Tests`; UI in `MenuController`,
`MenuPopup`, `SettingsWindow`, `AppController`.

**Tech Stack:** C# / .NET 8 / WPF, P/Invoke Win32 (`Native.cs`), System.Text.Json, HttpClient.

**Spec:** `docs/superpowers/specs/2026-12-03-windows-parity-1.1.9-design.md` (leggerla prima; lo Swift
in `Sources/Klipski/` è la specifica di dettaglio).

## Global Constraints

- Nessun codice nel piano: chi esegue scrive il codice. Niente commenti superflui, niente dipendenze NuGet nuove.
- Stringhe UI sempre con `Loc.L("<testo italiano identico al Mac>")`: le traduzioni arrivano già dai `Resources/*.lproj/Localizable.strings` del Mac, incorporati nell'exe. Non inventare chiavi nuove; se una stringa serve e sul Mac non c'è, usare la più vicina del Mac.
- `snippets.json` resta compatibile col Mac: campi cartella `hotKeyCode`/`hotKeyModifiers` (codici Carbon) facoltativi, omessi se nulli.
- `settings.json`: nuove chiavi `textPageSize` (default 20, 0 = non paginato) e `autoUpdate` (default true).
- `Klipski.csproj` `<Version>` = `1.2.0`.
- Build e test lato Windows, mai da `/home` direttamente: copia in `%TEMP%` (`rsync` di `windows/` e `Resources/` in `/mnt/c/Users/mtraj/AppData/Local/Temp/klipski-build/`, poi `dotnet.exe` lì). Test: `dotnet.exe run -c Release --project Tests` → ultima riga `TUTTI I TEST OK`. Build: `dotnet.exe publish -c Release -o publish` senza errori né warning nuovi.
- Prove dell'app solo con `--data-dir <cartella di prova>`; mai toccare `%APPDATA%\Klipski`, mai simulare tasti sul desktop dell'utente. Per la verifica visiva usare `--snapshot <cartella>` (PNG senza finestre).
- Commit in inglese con body esaustivo e trailer `Claude-Session:`; solo i propri path in stage; nessun push.

## Review Focus

1. Una cartella con scorciatoia già presa da un'altra app (`RegisterHotKey` fallisce): le altre cartelle e la scorciatoia principale devono funzionare comunque. Test: Task 3, passo di verifica manuale con `--data-dir`.
2. `snippets.json` scritto dalla versione Windows precedente (senza campi scorciatoia) e dal Mac (con codici Carbon): si legge, si riscrive senza `null` e senza perdere i campi. Test: Task 1.
3. Paginazione con storico vuoto, con meno testi della pagina e con numero di testi multiplo esatto della pagina. Test: Task 1.
4. Release GitHub senza asset `_windows_x64.zip`, tag non parsabile, versione uguale a quella installata: nessun aggiornamento. Test: Task 2.
5. Aggiornamento interrotto dopo la rinomina dell'exe: l'exe originale torna al suo posto. Test: Task 2 (test su cartella temporanea con file finti).

---

### Task 1: Dati - impostazioni, scorciatoie cartella, paginazione, backup

**Files:**
- Modify: `windows/Settings.cs`, `windows/SnippetStore.cs`, `windows/Backup.cs`, `windows/Klipski.csproj`
- Create: `windows/HistoryPaging.cs` (aggiungerlo a `<Compile Include>` in `windows/Tests/Tests.csproj`)
- Test: `windows/Tests/Program.cs`

**Interfaces:**
- Produces:
  - `Settings.TextPageSize : int` (default 20, `Load` lo porta a ≥ 0), `Settings.AutoUpdate : bool` (default true).
  - `SnippetFolder.HotKeyCode : uint?`, `SnippetFolder.HotKeyModifiers : uint?` (JSON `hotKeyCode`/`hotKeyModifiers`, omessi se null).
  - `static class MacKeys` in `Backup.cs` (spostando lì la tabella `MacToVk` e le costanti Carbon): `HotKeyCombo? ToWindows(int code, int modifiers)`, `(int Code, int Modifiers)? ToMac(HotKeyCombo combo)`. `KlipskiBackup.WindowsHotKey()` e `From` li usano.
  - `SnippetFolder.WindowsHotKey : HotKeyCombo?` (JsonIgnore, via `MacKeys.ToWindows`) e `SnippetStore.SetFolderHotKey(int index, HotKeyCombo? combo)` (salva in formato Mac; combo non mappabile → null; chiama `OnChange`).
  - `SnippetStore.OnChange : Action?`, invocato da `Save()`.
  - `KlipskiBackup.TextPageSize : int?` (JSON `textPageSize`, facoltativo, non in `Required`); `From` lo scrive, l'importazione lo applica se presente.
  - `static class HistoryPaging`: `List<(int Start, int End)> Pages(int count, int pageSize)` (vuota se `pageSize <= 0` o `count == 0`); `List<ClipItem> Filter(IReadOnlyList<ClipItem> texts, string query, (int Start, int End)? page)` (query non vuota → cerca in tutti i testi, case-insensitive, trim; altrimenti la pagina, o tutto se `page` null).

- [ ] **Step 1: Test che falliscono** in `Tests/Program.cs`, registrati in `Main`:
  - `PagingPages`: `Pages(0,20)` vuota; `Pages(45,20)` = `[(0,20),(20,40),(40,45)]`; `Pages(40,20)` = `[(0,20),(20,40)]`; `Pages(5,20)` = `[(0,5)]`; `Pages(10,0)` vuota.
  - `PagingFilter`: 45 testi "t0".."t44"; pagina `(20,40)` senza query → 20 voci da t20 a t39; query `" T4 "` con pagina `(0,20)` → t4 e t40..t44 (6 voci, ricerca su tutto); query senza risultati → lista vuota.
  - `SettingsNewDefaults`: settings.json assente → `TextPageSize == 20`, `AutoUpdate == true`; round-trip di `TextPageSize = 0`, `AutoUpdate = false`; JSON con `"textPageSize": -3` → 0.
  - `FolderHotKeys`: snippets.json del Mac con `{"name":"Mail","snippets":[],"hotKeyCode":46,"hotKeyModifiers":768}` → `WindowsHotKey == Ctrl+Shift+M`; cartella senza campi → null e dopo `Save()` il file non contiene `hotKeyCode`; `SetFolderHotKey(0, Ctrl+Alt+1)` → file con `hotKeyCode` 18 e `hotKeyModifiers` 256|2048; `SetFolderHotKey(0, null)` → campi spariti; `OnChange` chiamato.
  - `BackupPageSize`: `From` con `TextPageSize = 30` → JSON con `"textPageSize": 30`; backup del Mac senza `textPageSize` → `Parse` non null e `TextPageSize == null`.
- [ ] **Step 2:** eseguire i test → falliscono (non compilano).
- [ ] **Step 3:** implementare le interfacce sopra; `<Version>1.2.0</Version>` nel csproj.
- [ ] **Step 4:** eseguire i test → `TUTTI I TEST OK` (anche i 14 preesistenti).
- [ ] **Step 5:** commit.

### Task 2: Aggiornamento automatico

**Files:**
- Create: `windows/Updater.cs` (aggiungerlo ai `Compile Include` dei test; non deve usare tipi WPF)
- Modify: `windows/Program.cs`, `windows/AppPaths.cs` se serve il percorso dell'exe
- Test: `windows/Tests/Program.cs`

**Interfaces:**
- Consumes: `Settings.AutoUpdate` (Task 1).
- Produces (`sealed class Updater`):
  - `record UpdateInfo(Version Version, Uri Zip)`.
  - `static Version CurrentVersion` (dall'assembly, senza il suffisso `+sha`).
  - `static UpdateInfo? PickRelease(byte[] releaseJson, Version current)`: legge `tag_name` (con o senza `v`) e l'asset il cui `name` finisce con `_windows_x64.zip` (`browser_download_url`); null se tag non parsabile, asset assente o versione ≤ current.
  - `Task<UpdateInfo?> CheckAsync()`: GET `https://api.github.com/repos/GeneralKoski/Klipski/releases/latest` con `Cache-Control: no-cache`, `User-Agent: Klipski`; aggiorna `Available`.
  - `Task InstallAsync(UpdateInfo update)`: `IsInstalling = true`; scarica in `%TEMP%\Klipski-update-<guid>`, estrae `Klipski.exe`, poi `static void Swap(string installedExe, string newExe)`; avvia il nuovo exe con `--updated` e chiude l'app (`Application.Current.Shutdown` passato come `Action onRestart` al costruttore, per restare senza WPF).
  - `static void Swap(string installedExe, string newExe)`: rinomina `installedExe` in `installedExe + ".old"` (cancellando un `.old` vecchio), copia `newExe` al suo posto; se la copia fallisce rimette l'originale e rilancia l'eccezione.
  - `static void CleanupOld(string installedExe)`: cancella `.old`, ignorando file bloccati.
  - `void Start()`: controllo subito e ogni 6 ore (`System.Threading.Timer`); errori in background ignorati; se trova una versione chiama `OnUpdateFound : Action<UpdateInfo>?`.
  - `bool IsInstalling`, `UpdateInfo? Available`.
- `Program.cs`: all'avvio `Updater.CleanupOld(Environment.ProcessPath)`; con `--updated` attende fino a 10 s il mutex di istanza invece di segnalare l'istanza vecchia e uscire.

- [ ] **Step 1: Test che falliscono:**
  - `ReleasePick`: JSON con `tag_name "v1.2.1"` e asset `Klipski_1.2.1_windows_x64.zip` + `.dmg`, current 1.2.0 → `Version 1.2.1`, URL dello zip; stesso JSON con current 1.2.1 → null; senza asset Windows → null; `tag_name "latest"` → null; `tag_name "1.10.0"` vs current 1.9.0 → trovato (confronto numerico, non di stringhe).
  - `UpdaterSwap`: in una cartella temporanea `Klipski.exe` (contenuto "old") e `new.exe` ("new") → dopo `Swap` l'exe contiene "new" e `Klipski.exe.old` contiene "old"; con un `.old` preesistente funziona lo stesso; con `newExe` inesistente → eccezione e `Klipski.exe` contiene ancora "old".
- [ ] **Step 2:** test → falliscono.
- [ ] **Step 3:** implementare `Updater.cs` e le modifiche a `Program.cs`.
- [ ] **Step 4:** test → `TUTTI I TEST OK`.
- [ ] **Step 5:** commit.

### Task 3: Menu come il Mac 1.1.9, toggle e scorciatoie per cartella

**Files:**
- Modify: `windows/AppController.cs`, `windows/MenuController.cs`, `windows/MenuPopup.cs`, `windows/SystemIntegration.cs` (`MessageWindow`), `windows/Snapshot.cs` (righe delle scene se cambia l'ordine)

**Interfaces:**
- Consumes: Task 1 (`TextPageSize`, `HistoryPaging`, `SnippetFolder.WindowsHotKey`, `SnippetStore.OnChange`), Task 2 (`Updater`, `UpdateInfo`, `CheckAsync`, `InstallAsync`, `Start`, `OnUpdateFound`, `IsInstalling`, `Available`).
- Produces:
  - `MessageWindow`: `bool RegisterHotKey(int id, HotKeyCombo combo)`, `void UnregisterHotKey(int id)`, `Action<int>? HotKeyPressed`. Id 1 = principale, `100 + indice` = cartelle.
  - `MenuEntry.Icon : string?` (glifo Segoe Fluent Icons; cartella ``) e `MenuEntry.Shortcut` mostrato anche sulle voci con sottomenu, a destra prima della freccia, in grigio.
  - `MenuController.IsOpen : bool`, `MenuController.ClosedAt : DateTime`, `MenuController.Show(Func<List<MenuEntry>> build, bool atCaret, int? highlightRow, bool openChild)`.
  - `AppController.CheckForUpdates()` (manuale: ricontrolla, poi installa o mostra "Klipski è aggiornato" / "Hai già l'ultima versione (%@)." / "Aggiornamento non riuscito"), `AppController.AutoUpdate : bool` (get/set su `Settings`), `AppController.SetFolderHotKey(int index, HotKeyCombo? combo) : bool` (false se `RegisterHotKey` fallisce), usati dal Task 4.
- Comportamento (come `AppDelegate.swift` 1.1.9): ordine delle voci della spec, obiettivo 1; "Impostazioni…" con `Shortcut = "Ctrl+V"`, `ShortcutKey = Key.V`; voce aggiornamento solo con `IsInstalling` o `Available`; niente interruttori nel menu; "Nessuno snippet (crea da Impostazioni…)". Pagine "1–20" (trattino lungo U+2013) ognuna `Searchable` con `HistoryPaging.Filter`. Scorciatoia principale a menu aperto → `CloseAll`; ignorata entro 0,3 s da `ClosedAt`; aperta da scorciatoia evidenzia la riga 0. Scorciatoia cartella: a menu chiuso apre il menu con la riga della cartella evidenziata e il sottomenu aperto con il focus dentro; a menu aperto salta lì. Si riregistrano su `Snippets.OnChange`; una registrazione fallita salta solo quella cartella. `Updater.OnUpdateFound` installa da solo se `AutoUpdate`, menu chiuso e Impostazioni chiuse. Updater non avviato con `--data-dir`.

- [ ] **Step 1:** implementare.
- [ ] **Step 2:** build + test di logica verdi.
- [ ] **Step 3:** `Klipski.exe --snapshot <tmp> --data-dir <tmp-dati>` con dati di prova (30 testi, 2 cartelle di cui una con scorciatoia): guardare i PNG del menu; pagine, icona cartella, scorciatoia allineata, voci finali come la spec.
- [ ] **Step 4:** commit.

### Task 4: Impostazioni a quattro sezioni

**Files:**
- Modify: `windows/SettingsWindow.cs`, `windows/Fluent.xaml` (stili switch, segmentato, gruppi, barra laterale), `windows/Snapshot.cs` (una scena per sezione)

**Interfaces:**
- Consumes: Task 1 (`Settings.TextPageSize`, `SnippetStore.SetFolderHotKey`), Task 3 (`AppController.CheckForUpdates`, `AutoUpdate`, `SetFolderHotKey`), esistenti (`SetHotKey`, `SuspendHotKey`, `SetLimits`, `SetLanguage`, `ExportData`, `ImportData`, `LoginItem`, `History.Clear`).
- Produces: `SettingsWindow.ShowSection(int index)` (0 Generale, 1 Cronologia, 2 Snippet, 3 Backup), usata da `Snapshot`.
- Contenuti e testi: esattamente la spec, obiettivo 5 (righe e gruppi di `SettingsWindowController.swift` `generalPage/historyPage/snippetsPage/backupPage`, senza Clipy e senza "Apri dove sto scrivendo"). Finestra 880×600, barra laterale 200 px con icone (`` Generale, `` Cronologia, `` Snippet, `` Backup) e "Klipski 1.2.0" in basso; preset testi 10/25/50/100/200, immagini 5/10/20/50, pagina "Non paginato"/10/20/30/50. Snippet: cartelle con +, −, ⋯ (Rinomina, Imposta scorciatoia…, Rimuovi scorciatoia, Sposta su, Sposta giù; stesso menu col clic destro); dialogo "Scorciatoia per «%@»" con registratore, "Fatto"/"Annulla", che durante la registrazione sospende tutte le scorciatoie; intestazione snippet "%@ · %d snippet"; riordino trascinando in entrambe le liste; doppio clic rinomina solo le cartelle. Tema chiaro/scuro come il resto (`Theme`).

- [ ] **Step 1:** implementare.
- [ ] **Step 2:** build + test di logica verdi.
- [ ] **Step 3:** snapshot chiaro e scuro delle 4 sezioni; controllare i PNG contro la spec.
- [ ] **Step 4:** commit.

### Task 5: Documentazione e build di prova

**Files:**
- Modify: `windows/README.md` (funzioni e menu attuali), `CLAUDE.md` (sezione Windows: parità con 1.1.9, versione 1.2.0 da rilasciare, aggiornamento con `.old`, rimuovere "mai provato su un PC")

- [ ] **Step 1:** aggiornare i documenti.
- [ ] **Step 2:** `dotnet.exe publish -c Release -o publish`, copiare `publish\Klipski.exe` in `/tmp/claude-1000/-home-generalkoski/f9d5272a-0ecb-4e12-b6a0-56ef8cbd20dd/scratchpad/klipski-1.2.0/Klipski.exe` per la prova dell'utente (l'installazione sostitutiva la fa il coordinatore dopo l'ok).
- [ ] **Step 3:** commit.
