using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Klipski;

/// Cosa mostra il pulsante "Controlla ora" delle Impostazioni.
enum UpdateStatus { Idle, Checking, Installing }

/// Equivalente di AppDelegate: costruisce il menu e gestisce le azioni.
sealed class AppController
{
    private const int MainHotKeyId = 1, FolderHotKeyBase = 100;

    private readonly MenuController menu = new();
    private readonly Updater updater;
    private int folderHotKeyCount;
    private ClipboardService? clipboard;
    private MessageWindow? messages;
    private SettingsWindow? settings;
    private WelcomeWindow? welcome;
    private WhatsNewWindow? whatsNew;
    /// snippets.json viene creato al primo avvio: va controllato prima che SnippetStore lo scriva.
    private readonly bool firstLaunch = !File.Exists(AppPaths.File("snippets.json"));

    public readonly Settings Settings = Settings.Load();
    public readonly HistoryStore History;
    public readonly SnippetStore Snippets;
    public bool HotKeyRegistered { get; private set; } = true;

    public AppController(string? language)
    {
        Loc.Load(language ?? Settings.Language);
        History = new HistoryStore(Settings.TextLimit, Settings.ImageLimit);
        Snippets = new SnippetStore();
        menu.SnippetPreviewDelay = () => Settings.SnippetPreview switch { 0 => null, 1 => TimeSpan.FromSeconds(0.7), _ => TimeSpan.Zero };
        updater = new Updater(() => Application.Current.Dispatcher.Invoke(Quit));
    }

    /// Avvia appunti, scorciatoia globale e icona nella tray (non in modalità --snapshot).
    public void Start()
    {
        clipboard = new ClipboardService(History);
        messages = new MessageWindow { HotKeyPressed = OnHotKey, TrayClicked = () => ShowMenu() };
        clipboard.OnChange = messages.FlashTray;
        clipboard.Start();
        messages.AddTrayIcon();
        Application.Current.Exit += (_, _) => messages.RemoveTrayIcon();
        Paster.StartTracking();
        HotKeyRegistered = messages.RegisterHotKey(MainHotKeyId, Settings.HotKey);
        if (!HotKeyRegistered) messages.ShowBalloon(Loc.L("%@ è già usata da un'altra app: scegline un'altra.", Settings.HotKey));
        Snippets.OnChange = RegisterFolderHotKeys;
        RegisterFolderHotKeys();

        updater.OnUpdateFound = update => Application.Current.Dispatcher.BeginInvoke(() => InstallInBackground(update));
        // Le build di prova (--data-dir) non si aggiornano da sole.
        if (AppPaths.SupportDirectory == AppPaths.DefaultSupportDirectory) updater.Start();
    }

    /// Finestra di benvenuto, solo al primissimo avvio (chi aggiorna non la vede).
    public void ShowWelcome()
    {
        if (!firstLaunch) return;
        welcome = new WelcomeWindow(this);
        welcome.Closed += (_, _) => welcome = null;
        welcome.Show();
        welcome.Activate();
    }

    /// Le novità delle versioni installate dall'ultimo avvio. Chi arriva da una versione senza questa chiave aveva la 1.2.4 o una precedente.
    public void ShowWhatsNewAfterUpdate()
    {
        var seen = Version.TryParse(Settings.WhatsNewVersion, out var version) ? version : new Version(1, 2, 4);
        Settings.WhatsNewVersion = Updater.CurrentVersion.ToString();
        Settings.Save();
        if (!firstLaunch) ShowReleaseNotes(seen);
    }

    public void ShowReleaseNotes(Version? after = null)
    {
        var releases = WhatsNew.Releases(after);
        if (releases.Count == 0) return;
        whatsNew?.Close();
        whatsNew = new WhatsNewWindow(releases);
        whatsNew.Closed += (_, _) => whatsNew = null;
        whatsNew.Show();
        whatsNew.Activate();
    }

    /// Come showMenu su Mac: a menu aperto lo chiude; le pressioni arrivate mentre era aperto non lo riaprono subito.
    public void ShowMenu(bool atCaret = false, int? highlightRow = null, bool openChild = false)
    {
        if (menu.IsOpen)
        {
            menu.CloseAll();
            return;
        }
        if (DateTime.Now - menu.ClosedAt < TimeSpan.FromSeconds(0.3)) return;
        Paster.RememberForeground();
        menu.Show(BuildMenu, atCaret, highlightRow, openChild);
    }

    private void OnHotKey(int id)
    {
        if (id == MainHotKeyId)
        {
            ShowMenu(atCaret: true, highlightRow: 0);
            return;
        }
        var index = id - FolderHotKeyBase;
        if (index < 0 || index >= Snippets.Folders.Count) return;
        // A menu aperto la scorciatoia di una cartella salta lì invece di chiudere.
        if (menu.RootEntries is { } open) menu.Highlight(FolderRow(open, index), openChild: true);
        else ShowMenu(atCaret: true, highlightRow: FolderRow(BuildMenu(), index), openChild: true);
    }

    /// Una scorciatoia per ogni cartella che ne ha una (id 100 + indice); una registrazione fallita salta solo quella cartella.
    private void RegisterFolderHotKeys()
    {
        if (messages == null) return;
        for (var i = 0; i < folderHotKeyCount; i++) messages.UnregisterHotKey(FolderHotKeyBase + i);
        folderHotKeyCount = Snippets.Folders.Count;
        for (var i = 0; i < folderHotKeyCount; i++)
            if (Snippets.Folders[i].WindowsHotKey is { } combo) messages.RegisterHotKey(FolderHotKeyBase + i, combo);
    }

    /// Imposta (o con null rimuove) la scorciatoia di una cartella; false se Windows non la registra
    /// o se non ha un equivalente Mac (snippets.json la salva nel formato del Mac).
    public bool SetFolderHotKey(int index, HotKeyCombo? combo)
    {
        if (combo is { } c)
        {
            if (MacKeys.ToMac(c) == null || messages == null) return false;
            messages.UnregisterHotKey(FolderHotKeyBase + index);
            if (!messages.RegisterHotKey(FolderHotKeyBase + index, c))
            {
                RegisterFolderHotKeys();
                return false;
            }
        }
        Snippets.SetFolderHotKey(index, combo);
        return true;
    }

    // MARK: - Menu (come AppDelegate.menuNeedsUpdate)

    public List<MenuEntry> BuildMenu()
    {
        var entries = TextMenus();
        entries.Add(ImageMenu());
        entries.Add(MenuEntry.Divider);
        entries.AddRange(SnippetFolders());
        entries.Add(MenuEntry.Divider);
        entries.Add(new MenuEntry { Title = Loc.L("Impostazioni…"), Shortcut = "Ctrl+V", ShortcutKey = Key.V, Action = () => OpenCustomizer() });
        // Il controllo manuale sta nelle Impostazioni: nel menu compare solo quando c'è una versione nuova.
        if (updater.IsInstalling || updater.Available != null)
            entries.Add(new MenuEntry
            {
                Title = updater.Available is { } update ? Loc.L("Aggiorna alla versione %@", update.Version) : Loc.L("Aggiornamento in corso…"),
                Enabled = !updater.IsInstalling,
                Action = CheckForUpdates
            });
        entries.Add(new MenuEntry { Title = Loc.L("Esci"), Shortcut = "Ctrl+Q", ShortcutKey = Key.Q, Action = Quit });
        return entries;
    }

    /// Con la paginazione le pagine ("1–20", "21–40"...) stanno direttamente nel menu al posto di "Testi (N)".
    private List<MenuEntry> TextMenus()
    {
        var texts = History.TextItems.ToList();
        var size = Settings.TextPageSize;
        var pages = HistoryPaging.Pages(texts.Count, size);
        if (pages.Count == 0) return new List<MenuEntry> { TextMenu(() => Loc.L("Testi (%d)", texts.Count), texts, null) };
        // Dopo una rimozione i testi scorrono tra le pagine: titoli ricalcolati, e l'ultima sparisce se resta vuota.
        return pages.Select(p => TextMenu(
            () => texts.Count == 0 ? Loc.L("Testi (%d)", 0) : HistoryPaging.Title(p.Start, texts.Count, size),
            texts, (p.Start, p.Start + size))).ToList();
    }

    /// Le cartelle iniziano dopo il primo separatore (quello sotto "Immagini"), contato sul menu davvero mostrato.
    private static int FolderRow(IEnumerable<MenuEntry> root, int index) => root.ToList().FindIndex(e => e.Separator) + 1 + index;

    /// Senza ricerca i testi della pagina (o tutti), con la ricerca i risultati di tutto lo storico.
    private MenuEntry TextMenu(Func<string?> title, List<ClipItem> texts, (int Start, int End)? page)
    {
        return new MenuEntry
        {
            Title = title() ?? "",
            Searchable = true,
            LiveTitle = title,
            Submenu = query =>
            {
                var filtered = HistoryPaging.Filter(texts, query, page);
                if (filtered.Count == 0)
                    return new List<MenuEntry> { new() { Title = query.Trim().Length == 0 ? Loc.L("Vuoto") : Loc.L("Nessun risultato"), Enabled = false } };
                return filtered.Select(item => new MenuEntry
                {
                    // Elemento riservato (es. password): titolo oscurato, il contenuto si incolla normalmente.
                    Title = item.Concealed == true ? MaskedTitle(item.Text ?? "") : Truncate(item.Text ?? ""),
                    Detail = RelativeTime.Format(item.CreatedAt),
                    Action = () => SelectHistoryItem(item),
                    Remove = () =>
                    {
                        History.Remove(item);
                        texts.Remove(item);
                    }
                }).Concat(Hint("%@ rimuove la voce evidenziata")).ToList();
            }
        };
    }

    private MenuEntry ImageMenu()
    {
        var images = History.ImageItems.Select(item => (item, path: History.ImagePath(item)!))
            .Where(i => File.Exists(i.path)).ToList();
        return new MenuEntry
        {
            Title = Loc.L("Immagini (%d)", images.Count),
            LiveTitle = () => Loc.L("Immagini (%d)", images.Count),
            Submenu = _ => images.Count == 0
                ? new List<MenuEntry> { new() { Title = Loc.L("Vuoto"), Enabled = false } }
                : images.Select(i => new MenuEntry
                {
                    Title = Loc.L("Immagine"),
                    Detail = RelativeTime.Format(i.item.CreatedAt),
                    Thumbnail = ImageCache.Thumbnail(i.path),
                    Preview = () => ImageCache.Load(i.path),
                    Action = () => SelectHistoryItem(i.item),
                    Remove = () =>
                    {
                        History.Remove(i.item);
                        images.Remove(i);
                    }
                }).Concat(Hint("Spazio ingrandisce, %@ rimuove la voce evidenziata")).ToList()
        };
    }

    private static MenuEntry[] Hint(string text) => new[]
    {
        MenuEntry.Divider,
        new MenuEntry { Title = Loc.L(text, new HotKeyCombo(0, 0x2E)), Enabled = false }
    };

    private IEnumerable<MenuEntry> SnippetFolders()
    {
        if (Snippets.Folders.Count == 0)
            return new[] { new MenuEntry { Title = Loc.L("Nessuno snippet (crea da Impostazioni…)"), Enabled = false } };
        return Snippets.Folders.Select(folder => new MenuEntry
        {
            Title = folder.Name,
            Icon = "\uE8B7",
            Shortcut = folder.WindowsHotKey?.ToString(),
            Submenu = _ => folder.Snippets.Count == 0
                ? new List<MenuEntry> { new() { Title = Loc.L("Vuota"), Enabled = false } }
                : folder.Snippets.Select(snippet => new MenuEntry
                {
                    Title = snippet.Title,
                    Note = snippet.Content,
                    Thumbnail = snippet.ImagePath is { } image ? ImageCache.Thumbnail(image) : null,
                    ThumbnailSize = 28,
                    NoteImage = snippet.ImagePath is { } path ? () => ImageCache.Load(path) : null,
                    Action = () => SelectSnippet(snippet)
                }).ToList()
        });
    }

    // MARK: - Azioni

    private void SelectHistoryItem(ClipItem item)
    {
        if (item.Kind == ClipKind.Text)
        {
            clipboard?.SetText(item.Text ?? "");
            History.AddText(item.Text ?? "", item.Concealed ?? false);
        }
        else if (History.ImagePath(item) is { } path && File.Exists(path))
        {
            var data = File.ReadAllBytes(path);
            clipboard?.SetImage(data);
            History.AddImage(data);
        }
        Paster.Restore(Settings.AutoPaste);
    }

    private void SelectSnippet(Snippet snippet)
    {
        if (snippet.ImageFile != null)
        {
            if (SnippetStore.ReadImage(snippet) is not { } png) return;
            clipboard?.SetImage(png);
            History.AddImage(png);
        }
        else
        {
            clipboard?.SetText(snippet.Content);
            History.AddText(snippet.Content);
        }
        Paster.Restore(Settings.AutoPaste);
    }

    public bool AutoUpdate
    {
        get => Settings.AutoUpdate;
        set
        {
            Settings.AutoUpdate = value;
            Settings.Save();
        }
    }

    /// Aggiornamento automatico: non a menu, Impostazioni o benvenuto aperti, lì si riprova al controllo successivo.
    private async void InstallInBackground(Updater.UpdateInfo update)
    {
        if (!Settings.AutoUpdate || menu.IsOpen || settings != null || welcome != null || UpdateStatus != UpdateStatus.Idle) return;
        try { await Install(update); }
        catch (Exception) { }
    }

    private UpdateStatus updateStatus;
    public UpdateStatus UpdateStatus
    {
        get => updateStatus;
        private set
        {
            updateStatus = value;
            UpdateStatusChanged?.Invoke();
        }
    }
    public Action? UpdateStatusChanged { get; set; }

    /// Se riesce l'app si chiude e riparte: lo stato torna libero solo in caso di errore.
    private async Task Install(Updater.UpdateInfo update)
    {
        UpdateStatus = UpdateStatus.Installing;
        try { await updater.InstallAsync(update); }
        catch
        {
            UpdateStatus = UpdateStatus.Idle;
            throw;
        }
    }

    /// Controllo manuale (voce di menu e Impostazioni): si ricontrolla sempre, la versione trovata prima potrebbe non essere più l'ultima.
    public async void CheckForUpdates()
    {
        // Un clic alla volta: finché si controlla o si installa gli altri non fanno nulla.
        if (UpdateStatus != UpdateStatus.Idle) return;
        UpdateStatus = UpdateStatus.Checking;
        try
        {
            var found = await updater.CheckAsync();
            UpdateStatus = UpdateStatus.Idle;
            if (found is { } update) await Install(update);
            else Notify(Loc.L("Klipski è aggiornato"), Loc.L("Hai già l'ultima versione (%@).", Updater.CurrentVersion), Native.NIIF_INFO);
        }
        catch (Exception e)
        {
            UpdateStatus = UpdateStatus.Idle;
            Notify(Loc.L("Aggiornamento non riuscito"), e.Message, Native.NIIF_WARNING);
        }
    }

    /// Dialogo se le Impostazioni sono aperte, altrimenti notifica dalla tray.
    private void Notify(string title, string info, uint icon)
    {
        if (settings != null) Dialog.Message(settings, title, info);
        else messages?.ShowBalloon(info, title, icon);
    }

    public void OpenCustomizer(int section = 0)
    {
        if (settings == null)
        {
            settings = new SettingsWindow(this);
            settings.ShowSection(section);
            settings.Closed += (_, _) => settings = null;
        }
        settings.Show();
        settings.Activate();
    }

    /// Lingua applicata subito (nil = automatica): niente riavvio, menu e finestra si ricostruiscono.
    public void SetLanguage(string? code)
    {
        Settings.Language = code;
        Settings.Save();
        Loc.Load(code);
        settings?.Close();
        OpenCustomizer();
    }

    public void SetLimits(int textLimit, int imageLimit)
    {
        History.UpdateLimits(textLimit, imageLimit);
        Settings.TextLimit = History.TextLimit;
        Settings.ImageLimit = History.ImageLimit;
        Settings.Save();
    }

    /// Registra la nuova scorciatoia; se è occupata rimette la precedente e restituisce false.
    public bool SetHotKey(HotKeyCombo combo)
    {
        if (messages == null || Snippets.Folders.Any(f => f.WindowsHotKey == combo)) return false;
        if (!messages.RegisterHotKey(MainHotKeyId, combo))
        {
            HotKeyRegistered = messages.RegisterHotKey(MainHotKeyId, Settings.HotKey);
            return false;
        }
        Settings.HotKey = combo;
        Settings.Save();
        HotKeyRegistered = true;
        return true;
    }

    /// Durante la registrazione (principale o di una cartella) tutte le scorciatoie vanno liberate, se no le intercetta Windows.
    public void SuspendHotKey(bool suspend)
    {
        if (messages == null) return;
        if (suspend)
        {
            messages.UnregisterHotKey(MainHotKeyId);
            for (var i = 0; i < folderHotKeyCount; i++) messages.UnregisterHotKey(FolderHotKeyBase + i);
            return;
        }
        HotKeyRegistered = messages.RegisterHotKey(MainHotKeyId, Settings.HotKey);
        RegisterFolderHotKeys();
    }

    public void SaveSnippets() => Snippets.Save();

    // MARK: - Backup (stesso formato del Mac)

    public void ExportData(Window owner)
    {
        var dialog = new Microsoft.Win32.SaveFileDialog { FileName = "Klipski-backup.json", Filter = "JSON|*.json", DefaultExt = ".json" };
        if (dialog.ShowDialog(owner) != true) return;
        try
        {
            File.WriteAllBytes(dialog.FileName, KlipskiBackup.From(Snippets.FoldersForBackup(), Settings).Serialize());
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            Dialog.Message(owner, Loc.L("Esportazione fallita"), e.Message);
        }
    }

    /// Restituisce true se il ripristino è andato a buon fine (la finestra va ricaricata).
    public bool ImportData(Window owner)
    {
        var dialog = new Microsoft.Win32.OpenFileDialog { Filter = "JSON|*.json", Title = Loc.L("Seleziona un file Klipski-backup.json") };
        if (dialog.ShowDialog(owner) != true) return false;
        KlipskiBackup? backup = null;
        try
        {
            backup = KlipskiBackup.Parse(File.ReadAllBytes(dialog.FileName));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        if (backup == null)
        {
            Dialog.Message(owner, Loc.L("Importazione fallita"), Loc.L("Il file non è un backup di Klipski valido."));
            return false;
        }
        Snippets.ReplaceAll(backup.Snippets);
        Settings.AutoPaste = backup.AutoPaste;
        if (backup.TextPageSize is { } pageSize) Settings.TextPageSize = Math.Max(pageSize, 0);
        if (backup.SnippetPreview is { } preview and >= 0 and <= 2) Settings.SnippetPreview = preview;
        SetLimits(backup.TextLimit, backup.ImageLimit);
        if (backup.WindowsHotKey() is { } combo) SetHotKey(combo);
        Dialog.Message(owner, Loc.L("Importazione completata"), Loc.L("Snippet e impostazioni ripristinati."));
        return true;
    }

    public void Quit()
    {
        menu.CloseAll();
        Application.Current.Shutdown();
    }

    // MARK: - Helper

    /// Oscura un elemento riservato lasciando la prima e l'ultima lettera come riferimento.
    private static string MaskedTitle(string text)
    {
        if (text.Length <= 2) return new string('•', Math.Max(text.Length, 1));
        return $"{text[0]}{new string('•', Math.Min(text.Length - 2, 10))}{text[^1]}";
    }

    private static string Truncate(string text, int max = 50)
    {
        var oneLine = text.Replace("\r\n", " ").Replace("\n", " ").Trim();
        return oneLine.Length <= max ? oneLine : oneLine[..max] + "…";
    }
}

/// Miniature (in cache: i file delle immagini non cambiano mai) e immagini intere per l'anteprima.
static class ImageCache
{
    private static readonly Dictionary<string, BitmapSource?> thumbnails = new();

    public static BitmapSource? Thumbnail(string path)
    {
        if (thumbnails.TryGetValue(path, out var cached)) return cached;
        // Lato lungo a 96 px: nitida fino al 200% di scala per una miniatura da 48.
        var (width, height) = PngSize(path);
        var thumbnail = Decode(path, width >= height ? Math.Min(96, width) : 0, width < height ? Math.Min(96, height) : 0);
        thumbnails[path] = thumbnail;
        return thumbnail;
    }

    public static BitmapSource? Load(string path) => Decode(path, 0, 0);

    private static BitmapSource? Decode(string path, int width, int height)
    {
        try
        {
            var image = new BitmapImage();
            image.BeginInit();
            image.UriSource = new Uri(path);
            image.CacheOption = BitmapCacheOption.OnLoad;
            if (width > 0) image.DecodePixelWidth = width;
            if (height > 0) image.DecodePixelHeight = height;
            image.EndInit();
            image.Freeze();
            return image;
        }
        catch (Exception e) when (e is IOException or NotSupportedException or FileFormatException or UriFormatException)
        {
            return null;
        }
    }

    private static (int, int) PngSize(string path)
    {
        try
        {
            using var stream = File.OpenRead(path);
            var header = new byte[24];
            if (stream.Read(header, 0, 24) < 24) return (0, 0);
            int Read(int offset) => header[offset] << 24 | header[offset + 1] << 16 | header[offset + 2] << 8 | header[offset + 3];
            return (Read(16), Read(20));
        }
        catch (IOException)
        {
            return (0, 0);
        }
    }
}
