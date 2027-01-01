using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace Klipski;

/// Finestra Impostazioni…: stessa struttura di SettingsWindowController.swift (barra laterale e pagine a gruppi).
sealed class SettingsWindow : Window
{
    private const string FolderDrag = "Klipski.Folder", SnippetDrag = "Klipski.Snippet";

    private readonly AppController app;
    private readonly int[] textPresets = { 10, 25, 50, 100, 200 };
    private readonly int[] imagePresets = { 5, 10, 20, 50 };
    private readonly int[] pagePresets = { 10, 20, 30, 50 };

    private readonly ListBox sidebar = new();
    private readonly List<FrameworkElement> pages = new();
    private readonly HotKeyRecorder recorder = new();

    private readonly ListBox foldersList = new();
    private readonly ListBox snippetsList = new();
    private readonly List<TextBlock> folderDetails = new();
    private readonly TextBlock snippetsHeader = Subtitle("");
    private readonly TextBox contentField = new();
    private readonly Image contentImage = new() { Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly, Margin = new Thickness(12) };
    private readonly Button imageButton;
    private readonly Button checkButton = new() { MinWidth = 96 };
    private readonly TextBlock checkSpinner = new()
    {
        Text = "\uE72C", FontFamily = Theme.Icons, FontSize = 14, Visibility = Visibility.Collapsed, VerticalAlignment = VerticalAlignment.Center,
        Margin = new Thickness(0, 0, 10, 0), RenderTransformOrigin = new Point(0.5, 0.5), RenderTransform = new RotateTransform()
    };
    private int? editingFolder, editingSnippet;
    private Point dragStart;
    private int dragRow = -1;

    private List<SnippetFolder> Folders => app.Snippets.Folders;
    private int? SelectedFolder => foldersList.SelectedIndex >= 0 && foldersList.SelectedIndex < Folders.Count ? foldersList.SelectedIndex : null;

    public SettingsWindow(AppController app)
    {
        this.app = app;
        imageButton = IconButton("\uE8B9", Loc.L("Aggiungi un'immagine"), ShowImageMenu);
        Theme.Refresh();
        Title = Loc.L("Klipski - Preferenze");
        Icon = System.Windows.Media.Imaging.BitmapFrame.Create(new Uri("pack://application:,,,/Klipski;component/Klipski.ico"));
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        SetResourceReference(BackgroundProperty, "WindowFill");
        FontFamily = Theme.Font;
        FontSize = 14;
        UseLayoutRounding = true;
        FlowDirection = Loc.RightToLeft ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
        Content = BuildContent();
        Closed += (_, _) =>
        {
            recorder.Stop();
            app.UpdateStatusChanged = null;
            CommitEditor();
        };
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        Backdrop.Apply(this, new WindowInteropHelper(this).Handle, Native.DWMSBT_MAINWINDOW);
    }

    /// 0 Generale, 1 Cronologia, 2 Snippet, 3 Backup.
    public void ShowSection(int index) => sidebar.SelectedIndex = index;

    // MARK: - Struttura

    private FrameworkElement BuildContent()
    {
        var sections = new[]
        {
            ("", Loc.L("Generale")), ("", Loc.L("Cronologia")),
            ("", Loc.L("Snippet")), ("", Loc.L("Dati"))
        };
        foreach (var (glyph, title) in sections)
        {
            var icon = new TextBlock { Text = glyph, FontFamily = Theme.Icons, FontSize = 16, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0) };
            icon.SetResourceReference(TextBlock.ForegroundProperty, "AccentFill");
            var item = new ListBoxItem { Content = Row(icon, new TextBlock { Text = title, VerticalAlignment = VerticalAlignment.Center }) };
            item.SetResourceReference(StyleProperty, "SidebarItem");
            sidebar.Items.Add(item);
        }
        sidebar.Margin = new Thickness(8, 8, 8, 8);
        sidebar.SelectionChanged += (_, _) =>
        {
            for (var i = 0; i < pages.Count; i++) pages[i].Visibility = i == Math.Max(sidebar.SelectedIndex, 0) ? Visibility.Visible : Visibility.Collapsed;
        };

        var version = Subtitle(Loc.L("Klipski %@", VersionText()));
        version.Margin = new Thickness(20, 0, 20, 14);
        var side = new DockPanel { Width = 200 };
        DockPanel.SetDock(version, Dock.Bottom);
        side.Children.Add(version);
        side.Children.Add(sidebar);

        pages.AddRange(new[] { GeneralPage(), HistoryPage(), SnippetsPage(), BackupPage() });
        var pageHost = new Grid { Margin = new Thickness(26, 22, 26, 20) };
        foreach (var page in pages) pageHost.Children.Add(page);
        var layer = new Border { Child = pageHost, CornerRadius = new CornerRadius(8, 0, 0, 0), BorderThickness = new Thickness(1, 1, 0, 0) };
        layer.SetResourceReference(Border.BackgroundProperty, "LayerFill");
        layer.SetResourceReference(Border.BorderBrushProperty, "CardStroke");

        var root = new DockPanel { Width = 880, Height = 600 };
        DockPanel.SetDock(side, Dock.Left);
        root.Children.Add(side);
        root.Children.Add(layer);
        ReloadFolders();
        UpdateEditorEnabled(false);
        ShowSection(0);
        return root;
    }

    private static string VersionText()
    {
        var v = Updater.CurrentVersion;
        return $"{v.Major}.{v.Minor}.{Math.Max(v.Build, 0)}";
    }

    // MARK: - Pagine

    private FrameworkElement GeneralPage()
    {
        checkButton.Click += (_, _) => app.CheckForUpdates();
        app.UpdateStatusChanged = RefreshUpdateStatus;
        RefreshUpdateStatus();
        return Page(Loc.L("Generale"),
            Group(null,
                HotKeyRow(app, recorder),
                Row(Loc.L("Anteprima degli snippet"), Loc.L("Il testo compare accanto alla voce mentre scorri il menu"),
                    Segmented(new[] { Loc.L("Mai"), Loc.L("Con ritardo"), Loc.L("Subito") }, app.Settings.SnippetPreview, mode =>
                    {
                        app.Settings.SnippetPreview = mode;
                        app.Settings.Save();
                    })),
                Row(Loc.L("Lingua"), null, LanguagePicker()),
                Row(Loc.L("Avvia al login"), null, Switch(LoginItem.IsEnabled, LoginItem.SetEnabled))),
            Group(Loc.L("Incolla"),
                Row(Loc.L("Incolla automaticamente"), null, Switch(app.Settings.AutoPaste, on =>
                {
                    app.Settings.AutoPaste = on;
                    app.Settings.Save();
                }))),
            Group(Loc.L("Aggiornamenti"),
                Row(Loc.L("Klipski %@", VersionText()), Loc.L("Controllo automatico ogni 6 ore"), Row(checkSpinner, checkButton)),
                Row(Loc.L("Aggiorna automaticamente"), Loc.L("Installa da sola le nuove versioni e riavvia Klipski"), Switch(app.AutoUpdate, on => app.AutoUpdate = on)),
                Row(Loc.L("Novità"), Loc.L("Cosa è cambiato in ogni versione"), MakeButton(Loc.L("Mostra"), () => app.ShowReleaseNotes()))));
    }

    /// Finché si controlla o si installa il pulsante è spento, con l'icona che gira accanto.
    private void RefreshUpdateStatus()
    {
        var busy = app.UpdateStatus != UpdateStatus.Idle;
        checkButton.Content = Loc.L(app.UpdateStatus switch
        {
            UpdateStatus.Checking => "Controllo in corso…",
            UpdateStatus.Installing => "Aggiornamento in corso…",
            _ => "Controlla ora"
        });
        checkButton.IsEnabled = !busy;
        checkSpinner.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        ((RotateTransform)checkSpinner.RenderTransform).BeginAnimation(RotateTransform.AngleProperty,
            busy ? new DoubleAnimation(0, 360, TimeSpan.FromSeconds(1)) { RepeatBehavior = RepeatBehavior.Forever } : null);
    }

    private FrameworkElement HistoryPage()
    {
        // 0 = tutti i testi in un'unica lista.
        var pageSize = Segmented(pagePresets.Select(size => size.ToString()).Prepend(Loc.L("Non paginato")),
                                 Array.IndexOf(pagePresets, app.Settings.TextPageSize) + 1, index =>
        {
            app.Settings.TextPageSize = index > 0 ? pagePresets[index - 1] : 0;
            app.Settings.Save();
        });
        // Testo rosso come contentTintColor .systemRed: con una stringa vincerebbe lo stile implicito di TextBlock.
        var clearLabel = new TextBlock { Text = Loc.L("Pulisci") };
        clearLabel.SetResourceReference(TextBlock.ForegroundProperty, "TextCritical");
        var clear = new Button { Content = clearLabel, MinWidth = 96 };
        clear.Click += (_, _) => app.History.Clear();

        return Page(Loc.L("Cronologia"),
            Group(null,
                Row(Loc.L("Testi da tenere"), null, LimitPicker(textPresets, app.Settings.TextLimit, v => app.SetLimits(v, app.Settings.ImageLimit))),
                Row(Loc.L("Immagini da tenere"), null, LimitPicker(imagePresets, app.Settings.ImageLimit, v => app.SetLimits(app.Settings.TextLimit, v))),
                Row(Loc.L("Testi per pagina"), null, pageSize)),
            Group(null,
                Row(Loc.L("Pulisci cronologia"), Loc.L("Cancella testi e immagini copiati. Gli snippet restano."), clear)));
    }

    private FrameworkElement BackupPage() =>
        Page(Loc.L("Dati"),
            Group(Loc.L("Esporta"),
                Row(Loc.L("Esporta dati"), Loc.L("Snippet e impostazioni in un file JSON"), MakeButton(Loc.L("Esporta…"), () => app.ExportData(this)))),
            Group(Loc.L("Importa"),
                Row(Loc.L("Importa dati"), Loc.L("Ripristina da un file Klipski-backup.json"), MakeButton(Loc.L("Importa…"), ImportData)),
                Row(Loc.L("Importa da Clipy"), Loc.L("Cartelle e snippet esportati da Clipy"), MakeButton(Loc.L("Importa…"), ImportFromClipy))));

    private FrameworkElement SnippetsPage()
    {
        var folders = ListColumn(Subtitle(Loc.L("Cartelle")), foldersList,
            IconButton("\uE710", null, AddFolder), IconButton("\uE738", null, RemoveFolder));
        var snippets = ListColumn(snippetsHeader, snippetsList,
            IconButton("\uE710", null, AddSnippet), IconButton("\uE738", null, RemoveSnippet), imageButton);

        contentField.AcceptsReturn = true;
        contentField.AcceptsTab = true;
        contentField.TextWrapping = TextWrapping.Wrap;
        contentField.VerticalContentAlignment = VerticalAlignment.Top;
        contentField.Padding = new Thickness(12, 10, 10, 10);

        var grid = new Grid { Height = 470 };
        foreach (var width in new[] { 180, 10, 200, 10 }) grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(width) });
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.Children.Add(folders);
        Grid.SetColumn(snippets, 2);
        grid.Children.Add(snippets);
        Grid.SetColumn(contentField, 4);
        grid.Children.Add(contentField);
        var imageBox = Box(contentImage);
        Grid.SetColumn(imageBox, 4);
        grid.Children.Add(imageBox);

        foldersList.SelectionChanged += (_, _) =>
        {
            CommitEditor();
            ClearEditor();
            ReloadSnippets();
        };
        snippetsList.SelectionChanged += (_, _) =>
        {
            CommitEditor();
            if (SelectedFolder is { } folder && snippetsList.SelectedIndex >= 0) PopulateEditor(folder, snippetsList.SelectedIndex);
            else ClearEditor();
        };
        // Frecce laterali tra le colonne: sezioni, cartelle, snippet, contenuto (da cui si esce con Esc).
        sidebar.PreviewKeyDown += (_, e) =>
        {
            if (Side(e.Key) != Key.Right || sidebar.SelectedIndex != 2) return;
            FocusRow(foldersList, foldersList.SelectedIndex);
            e.Handled = true;
        };
        EnableKeys(foldersList, RemoveFolder, back: () => FocusRow(sidebar, sidebar.SelectedIndex),
                   forward: () => FocusRow(snippetsList, snippetsList.SelectedIndex));
        EnableKeys(snippetsList, RemoveSnippet, back: () => FocusRow(foldersList, foldersList.SelectedIndex),
                   forward: () => contentField.Focus());
        // Ctrl+V con un'immagine copiata, sull'elenco o nel contenuto.
        contentField.PreviewKeyDown += PasteImage;
        snippetsList.PreviewKeyDown += PasteImage;
        contentField.PreviewKeyDown += (_, e) =>
        {
            if (e.Key != Key.Escape) return;
            CommitEditor();
            FocusRow(snippetsList, snippetsList.SelectedIndex);
            e.Handled = true;
        };
        EnableReorder(foldersList, folders, FolderDrag, MoveFolder);
        EnableReorder(snippetsList, snippets, SnippetDrag, MoveSnippet);

        return Page(Loc.L("Snippet"), grid);
    }

    // MARK: - Mattoni dell'interfaccia

    private static FrameworkElement Page(string title, params FrameworkElement[] blocks)
    {
        var stack = new StackPanel();
        stack.Children.Add(new TextBlock { Text = title, FontSize = 20, FontWeight = FontWeights.SemiBold });
        foreach (var block in blocks)
        {
            block.Margin = new Thickness(0, 18, 0, 0);
            stack.Children.Add(block);
        }
        return stack;
    }

    internal static FrameworkElement Group(string? header, params FrameworkElement[] rows)
    {
        var list = new StackPanel();
        for (var i = 0; i < rows.Length; i++)
        {
            if (i > 0) list.Children.Add(Divider());
            list.Children.Add(rows[i]);
        }
        var box = Box(list);
        if (header == null) return box;
        var label = new TextBlock { Text = header, FontSize = 12, FontWeight = FontWeights.SemiBold, Margin = new Thickness(2, 0, 0, 6) };
        label.SetResourceReference(TextBlock.ForegroundProperty, "TextSecondary");
        var stack = new StackPanel();
        stack.Children.Add(label);
        stack.Children.Add(box);
        return stack;
    }

    /// Riga "titolo + sottotitolo grigio | controllo a destra"; il sottotitolo finisce in Tag.
    internal static Grid Row(string title, string? subtitle, FrameworkElement control)
    {
        var grid = new Grid { Margin = new Thickness(16, 8, 14, 8), MinHeight = 32 };
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var texts = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        texts.Children.Add(new TextBlock { Text = title, TextWrapping = TextWrapping.Wrap });
        if (subtitle != null)
        {
            var detail = Subtitle(subtitle);
            detail.TextWrapping = TextWrapping.Wrap;
            detail.Margin = new Thickness(0, 2, 0, 0);
            texts.Children.Add(detail);
            grid.Tag = detail;
        }
        grid.Children.Add(texts);
        control.VerticalAlignment = VerticalAlignment.Center;
        control.Margin = new Thickness(16, 0, 0, 0);
        Grid.SetColumn(control, 1);
        grid.Children.Add(control);
        return grid;
    }

    internal static TextBlock Subtitle(string text)
    {
        var label = new TextBlock { Text = text, FontSize = 12, TextTrimming = TextTrimming.CharacterEllipsis };
        label.SetResourceReference(TextBlock.ForegroundProperty, "TextSecondary");
        return label;
    }

    private static Border Box(FrameworkElement child)
    {
        var box = new Border { Child = child };
        box.SetResourceReference(StyleProperty, "Group");
        return box;
    }

    /// Riquadro con intestazione, elenco e barra dei pulsanti in basso (colonne Cartelle e Snippet).
    private static FrameworkElement ListColumn(TextBlock header, ListBox list, params Button[] buttons)
    {
        header.Margin = new Thickness(14, 10, 10, 4);
        var bar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(6, 4, 6, 6) };
        foreach (var button in buttons) bar.Children.Add(button);
        var toolbar = new Border { BorderThickness = new Thickness(0, 1, 0, 0), Child = bar };
        toolbar.SetResourceReference(Border.BorderBrushProperty, "Divider");
        var dock = new DockPanel();
        DockPanel.SetDock(header, Dock.Top);
        DockPanel.SetDock(toolbar, Dock.Bottom);
        dock.Children.Add(header);
        dock.Children.Add(toolbar);
        dock.Children.Add(list);
        return Box(dock);
    }

    private static Button IconButton(string glyph, string? tooltip, Action action)
    {
        var button = new Button { Content = glyph, ToolTip = tooltip };
        button.SetResourceReference(StyleProperty, "IconButton");
        button.Click += (_, _) => action();
        return button;
    }

    private static Button MakeButton(string title, Action action)
    {
        var button = new Button { Content = title, MinWidth = 96 };
        button.Click += (_, _) => action();
        return button;
    }

    internal static CheckBox Switch(bool on, Action<bool> changed)
    {
        var toggle = new CheckBox { IsChecked = on };
        toggle.SetResourceReference(StyleProperty, "ToggleSwitch");
        toggle.Click += (_, _) => changed(toggle.IsChecked == true);
        return toggle;
    }

    private static ListBox Segmented(IEnumerable<string> titles, int selected, Action<int> changed)
    {
        var control = new ListBox();
        control.SetResourceReference(StyleProperty, "Segmented");
        foreach (var title in titles) control.Items.Add(title);
        control.SelectedIndex = selected;
        control.SelectionChanged += (_, _) => changed(control.SelectedIndex);
        return control;
    }

    private static StackPanel Row(params FrameworkElement[] children)
    {
        var panel = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var child in children) panel.Children.Add(child);
        return panel;
    }

    private static Border Divider()
    {
        var line = new Border { Height = 1 };
        line.SetResourceReference(Border.BackgroundProperty, "Divider");
        return line;
    }

    private FrameworkElement LanguagePicker()
    {
        var combo = new ComboBox { MinWidth = 200 };
        combo.Items.Add(Loc.L("Automatica (sistema)"));
        foreach (var (_, name) in Loc.Languages) combo.Items.Add(name);
        var index = Array.FindIndex(Loc.Languages, l => l.Code == app.Settings.Language);
        combo.SelectedIndex = index + 1;
        combo.SelectionChanged += (_, _) =>
            Dispatcher.BeginInvoke(() => app.SetLanguage(combo.SelectedIndex == 0 ? null : Loc.Languages[combo.SelectedIndex - 1].Code));
        return combo;
    }

    private static FrameworkElement LimitPicker(int[] presets, int current, Action<int> changed)
    {
        var combo = new ComboBox { MinWidth = 96 };
        foreach (var preset in presets) combo.Items.Add(preset.ToString());
        combo.SelectedItem = current.ToString();
        combo.SelectionChanged += (_, _) => changed(int.Parse((string)combo.SelectedItem));
        return combo;
    }

    // MARK: - Scorciatoia

    /// Riga con il registratore della scorciatoia principale; se è occupata da un'altra app l'errore prende il posto del suggerimento.
    internal static Grid HotKeyRow(AppController app, HotKeyRecorder recorder)
    {
        var row = Row(Loc.L("Scorciatoia per aprire il menu"), Loc.L("Clicca e premi la combinazione, Esc annulla"), recorder);
        var hint = (TextBlock)row.Tag;
        void ShowError(HotKeyCombo? combo)
        {
            hint.Text = combo is { } taken ? Loc.L("%@ è già usata da un'altra app: scegline un'altra.", taken) : Loc.L("Clicca e premi la combinazione, Esc annulla");
            hint.SetResourceReference(TextBlock.ForegroundProperty, combo == null ? "TextSecondary" : "TextCritical");
        }
        recorder.Combo = app.Settings.HotKey;
        recorder.RecordingChanged = app.SuspendHotKey;
        recorder.Captured = combo =>
        {
            ShowError(app.SetHotKey(combo) ? null : combo);
            recorder.Combo = app.Settings.HotKey;
        };
        recorder.Refresh();
        if (!app.HotKeyRegistered) ShowError(app.Settings.HotKey);
        return row;
    }

    private void ImportData()
    {
        CommitEditor();
        if (!app.ImportData(this)) return;
        // Snippet e impostazioni sono cambiati: la finestra si riapre con i dati ripristinati.
        Dispatcher.BeginInvoke(() =>
        {
            Close();
            app.OpenCustomizer(3);
        });
    }

    private void ImportFromClipy()
    {
        var dialog = new Microsoft.Win32.OpenFileDialog
        {
            Filter = "XML|*.xml",
            Title = Loc.L("Importa da Clipy"),
            InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.Desktop)
        };
        if (dialog.ShowDialog(this) != true) return;
        List<SnippetFolder>? imported = null;
        try
        {
            imported = ClipyImporter.Parse(File.ReadAllBytes(dialog.FileName));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        if (imported == null || imported.Count == 0)
        {
            Dialog.Message(this, Loc.L("Nessuno snippet trovato nel file selezionato."));
            return;
        }
        CommitEditor();
        app.Snippets.ImportFolders(imported);
        ReloadFolders();
        Dialog.Message(this, Loc.L("Importate %d cartelle (%d snippet).", imported.Count, imported.Sum(f => f.Snippets.Count)));
    }

    // MARK: - Cartelle e snippet

    private void ReloadFolders(int? select = null)
    {
        foldersList.Items.Clear();
        folderDetails.Clear();
        foreach (var folder in Folders)
        {
            var icon = new TextBlock { Text = "", FontFamily = Theme.Icons, FontSize = 14, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
            icon.SetResourceReference(TextBlock.ForegroundProperty, "AccentFill");
            var detail = Subtitle("");
            detail.VerticalAlignment = VerticalAlignment.Center;
            detail.Margin = new Thickness(8, 0, 0, 0);
            folderDetails.Add(detail);
            var row = new DockPanel();
            DockPanel.SetDock(icon, Dock.Left);
            DockPanel.SetDock(detail, Dock.Right);
            row.Children.Add(icon);
            row.Children.Add(detail);
            row.Children.Add(NameCell(folder.Name));
            foldersList.Items.Add(row);
        }
        RefreshFolderDetails();
        if (select is { } index) foldersList.SelectedIndex = index;
        ReloadSnippets();
    }

    /// A destra della cartella la scorciatoia, se c'è, altrimenti il numero di snippet.
    private void RefreshFolderDetails()
    {
        for (var i = 0; i < folderDetails.Count && i < Folders.Count; i++)
            folderDetails[i].Text = Folders[i].WindowsHotKey?.ToString() ?? Folders[i].Snippets.Count.ToString();
        snippetsHeader.Text = SelectedFolder is { } f ? Loc.L("%@ · %d snippet", Folders[f].Name, Folders[f].Snippets.Count) : Loc.L("Snippet");
    }

    /// Solo il titolo: il contenuto può essere una password o un testo da non mostrare.
    private void ReloadSnippets(int? select = null)
    {
        snippetsList.Items.Clear();
        if (SelectedFolder is { } folder)
            foreach (var snippet in Folders[folder].Snippets)
                snippetsList.Items.Add(snippet.ImageFile == null ? NameCell(snippet.Title) : ImageRow(snippet.Title));
        RefreshFolderDetails();
        if (select is { } index) snippetsList.SelectedIndex = index;
    }

    private static DockPanel ImageRow(string title)
    {
        var icon = new TextBlock { Text = "\uE8B9", FontFamily = Theme.Icons, FontSize = 14, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
        icon.SetResourceReference(TextBlock.ForegroundProperty, "AccentFill");
        DockPanel.SetDock(icon, Dock.Left);
        return new DockPanel { Children = { icon, NameCell(title) } };
    }

    /// Uno snippet immagine mostra l'immagine al posto del testo.
    private void ShowImage(string? path)
    {
        contentImage.Source = path == null ? null : ImageCache.Load(path);
        ((Border)contentImage.Parent).Visibility = path == null ? Visibility.Collapsed : Visibility.Visible;
        contentField.Visibility = path == null ? Visibility.Visible : Visibility.Collapsed;
    }

    private void ClearEditor()
    {
        editingFolder = null;
        editingSnippet = null;
        contentField.Text = "";
        ShowImage(null);
        UpdateEditorEnabled(false);
    }

    private void UpdateEditorEnabled(bool enabled)
    {
        contentField.IsEnabled = enabled;
    }

    private void PopulateEditor(int folder, int snippet)
    {
        editingFolder = folder;
        editingSnippet = snippet;
        contentField.Text = Folders[folder].Snippets[snippet].Content;
        ShowImage(Folders[folder].Snippets[snippet].ImagePath);
        UpdateEditorEnabled(true);
    }

    /// Salva l'editor corrente sul modello (auto-salvataggio prima di cambiare selezione).
    private void CommitEditor()
    {
        if (editingFolder is not { } f || editingSnippet is not { } s) return;
        if (f >= Folders.Count || s >= Folders[f].Snippets.Count) return;
        if (Folders[f].Snippets[s].Content == contentField.Text) return;
        Folders[f].Snippets[s].Content = contentField.Text;
        app.SaveSnippets();
    }

    /// Clic destro su una cartella o su uno snippet (o tasto Menu): le azioni della riga selezionata.
    private ContextMenu? RowActions(ListBox list)
    {
        var row = list.SelectedIndex;
        if (row < 0) return null;
        var menu = new ContextMenu { FlowDirection = FlowDirection };
        void Item(string title, Action action, bool enabled = true)
        {
            var item = new MenuItem { Header = title, IsEnabled = enabled };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        Action<int, int> move = list == foldersList ? MoveFolder : MoveSnippet;
        // Dopo la chiusura del menu, che ridà il fuoco alla riga e chiuderebbe subito la rinomina.
        Item(Loc.L("Rinomina"), () => Dispatcher.BeginInvoke(DispatcherPriority.Input, () => BeginRename(list, row)));
        if (list == foldersList)
        {
            Item(Loc.L("Imposta scorciatoia…"), () => SetFolderHotKey(row));
            Item(Loc.L("Rimuovi scorciatoia"), () => RemoveFolderHotKey(row), Folders[row].HotKeyCode != null);
        }
        menu.Items.Add(new Separator());
        Item(Loc.L("Sposta su"), () => move(row, row - 1), row > 0);
        Item(Loc.L("Sposta giù"), () => move(row, row + 1), row < list.Items.Count - 1);
        return menu;
    }

    // MARK: - Tastiera e rinomina sul posto

    /// In arabo le colonne vanno da destra a sinistra, e le frecce con loro.
    private Key Side(Key key) => FlowDirection != FlowDirection.RightToLeft ? key : key switch { Key.Left => Key.Right, Key.Right => Key.Left, _ => key };

    /// Invio, F2 o doppio clic rinominano, Canc o Backspace eliminano, le frecce laterali cambiano colonna, il clic destro apre le azioni.
    private void EnableKeys(ListBox list, Action remove, Action back, Action forward)
    {
        list.PreviewKeyDown += (_, e) =>
        {
            // Durante la rinomina i tasti sono del campo di testo.
            if (e.OriginalSource is TextBox) return;
            switch (Side(e.Key))
            {
                case Key.Enter or Key.F2: BeginRename(list, list.SelectedIndex); break;
                case Key.Delete or Key.Back: remove(); break;
                case Key.Left: back(); break;
                case Key.Right: forward(); break;
                default: return;
            }
            e.Handled = true;
        };
        list.MouseDoubleClick += (_, e) => { if (e.OriginalSource is not TextBox) BeginRename(list, RowAt(list, e.OriginalSource)); };
        // Il menu vero si costruisce all'apertura: questo vuoto serve solo a far scattare l'evento.
        list.ContextMenu = new ContextMenu();
        list.ContextMenuOpening += (_, e) =>
        {
            e.Handled = true;
            var fromKeyboard = e.CursorLeft < 0;
            if (!fromKeyboard && RowAt(list, e.OriginalSource) < 0) return;
            if (RowActions(list) is not { } menu) return;
            menu.PlacementTarget = list;
            menu.Placement = fromKeyboard ? PlacementMode.Center : PlacementMode.MousePoint;
            menu.IsOpen = true;
        };
    }

    private static void FocusRow(ListBox list, int row)
    {
        if (list.Items.Count == 0)
        {
            list.Focus();
            return;
        }
        row = Math.Max(row, 0);
        list.SelectedIndex = row;
        list.ScrollIntoView(list.Items[row]);
        list.UpdateLayout();
        (list.ItemContainerGenerator.ContainerFromIndex(row) as ListBoxItem)?.Focus();
    }

    /// Nome di una riga: un contenitore, così la rinomina ci mette dentro il campo di testo.
    private static Grid NameCell(string name) => new()
    {
        Children = { new TextBlock { Text = name, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center } }
    };

    private void BeginRename(ListBox list, int row)
    {
        if (row < 0 || row >= list.Items.Count) return;
        FocusRow(list, row);
        var cell = list.Items[row] as Grid ?? ((DockPanel)list.Items[row]).Children.OfType<Grid>().Single();
        if (cell.Children.Count > 1) return;
        var label = (TextBlock)cell.Children[0];
        // L'elemento, non la posizione: se nel frattempo l'elenco cambia il nome va comunque a quello giusto.
        var folder = list == foldersList ? Folders[row] : null;
        var snippet = folder == null && SelectedFolder is { } f ? Folders[f].Snippets[row] : null;
        var field = new TextBox { Text = label.Text, MinHeight = 26, Padding = new Thickness(5, 2, 4, 2), Margin = new Thickness(-6, 0, 0, 0) };
        var done = false;
        void Finish(bool save, bool refocus)
        {
            if (done) return;
            done = true;
            var name = field.Text.Trim();
            if (save && name.Length > 0 && name != label.Text)
            {
                if (folder != null) folder.Name = name;
                if (snippet != null) snippet.Title = name;
                label.Text = name;
                app.SaveSnippets();
                RefreshFolderDetails();
            }
            cell.Children.Remove(field);
            label.Visibility = Visibility.Visible;
            if (refocus) FocusRow(list, row);
        }
        field.PreviewKeyDown += (_, e) =>
        {
            if (e.Key is not (Key.Enter or Key.Escape)) return;
            Finish(save: e.Key == Key.Enter, refocus: true);
            e.Handled = true;
        };
        field.LostKeyboardFocus += (_, _) => Finish(save: true, refocus: false);
        label.Visibility = Visibility.Hidden;
        cell.Children.Add(field);
        field.UpdateLayout();
        field.Focus();
        field.SelectAll();
    }

    private void SetFolderHotKey(int index)
    {
        var picker = new HotKeyRecorder
        {
            Combo = Folders[index].WindowsHotKey,
            EmptyTitle = Loc.L("Scorciatoia"),
            RecordingChanged = app.SuspendHotKey,
            HorizontalAlignment = HorizontalAlignment.Left,
            Margin = new Thickness(0, 14, 0, 0)
        };
        HotKeyCombo? picked = null;
        picker.Captured = combo => picker.Combo = picked = combo;
        picker.Refresh();
        var done = Dialog.Show(this, Loc.L("Scorciatoia per «%@»", Folders[index].Name), Loc.L("Premi la combinazione. Esc annulla."),
                               picker, Loc.L("Fatto"), Loc.L("Annulla"), picker.Start);
        picker.Stop();
        if (!done || picked is not { } chosen) return;
        if (!app.SetFolderHotKey(index, chosen)) Dialog.Message(this, Loc.L("%@ è già usata da un'altra app: scegline un'altra.", chosen));
        RefreshFolderDetails();
    }

    private void RemoveFolderHotKey(int index)
    {
        app.SetFolderHotKey(index, null);
        RefreshFolderDetails();
    }

    private void AddFolder()
    {
        var name = Dialog.Prompt(this, Loc.L("Nuova cartella"), Loc.L("Nome (es. Mails)"), "");
        if (string.IsNullOrEmpty(name)) return;
        Folders.Add(new SnippetFolder { Name = name });
        app.SaveSnippets();
        ReloadFolders(Folders.Count - 1);
    }

    private void RemoveFolder()
    {
        if (SelectedFolder is not { } index) return;
        if (!Dialog.Confirm(this, Loc.L("Eliminare la cartella \"%@\"?", Folders[index].Name),
                            Loc.L("Verranno rimossi tutti gli snippet contenuti."), Loc.L("Elimina"))) return;
        ClearEditor();
        var removed = Folders[index].Snippets;
        Folders.RemoveAt(index);
        app.SaveSnippets();
        SnippetStore.DeleteImages(removed);
        ReloadFolders();
        FocusRow(foldersList, Math.Min(index, Folders.Count - 1));
    }

    private void AddSnippet()
    {
        if (SelectedFolder is not { } index)
        {
            System.Media.SystemSounds.Beep.Play();
            Dialog.Message(this, Loc.L("Seleziona prima una cartella."));
            return;
        }
        CommitEditor();
        Folders[index].Snippets.Add(new Snippet { Title = Loc.L("Nuovo snippet") });
        app.SaveSnippets();
        ReloadSnippets(Folders[index].Snippets.Count - 1);
        BeginRename(snippetsList, Folders[index].Snippets.Count - 1);
    }

    private void PasteImage(object sender, KeyEventArgs e)
    {
        // Durante la rinomina Ctrl+V è del campo di testo.
        if (e.Key != Key.V || Keyboard.Modifiers != ModifierKeys.Control || (sender == snippetsList && e.OriginalSource is TextBox)) return;
        if (ClipboardService.ImageToPaste() is not { } png) return;
        e.Handled = true;
        InsertImage(png, Loc.L("Immagine"));
    }

    /// Immagini copiate di recente, oppure un file.
    private void ShowImageMenu()
    {
        var menu = new ContextMenu { FlowDirection = FlowDirection, PlacementTarget = imageButton, Placement = PlacementMode.Bottom };
        // Dopo la chiusura del menu, che ridà il fuoco al pulsante e chiuderebbe subito la rinomina.
        void Item(object header, Action action)
        {
            var item = new MenuItem { Header = header };
            item.Click += (_, _) => Dispatcher.BeginInvoke(DispatcherPriority.Input, action);
            menu.Items.Add(item);
        }
        foreach (var image in app.History.ImageItems.Take(10))
        {
            var path = app.History.ImagePath(image)!;
            if (ImageCache.Thumbnail(path) is not { } thumbnail) continue;
            var time = Subtitle(RelativeTime.Format(image.CreatedAt));
            time.VerticalAlignment = VerticalAlignment.Center;
            Item(Row(new Image { Source = thumbnail, MaxWidth = 48, MaxHeight = 48, Margin = new Thickness(0, 2, 10, 2) },
                     new TextBlock { Text = Loc.L("Immagine"), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 10, 0) }, time), () =>
            {
                if (File.Exists(path)) InsertImage(File.ReadAllBytes(path), Loc.L("Immagine"));
            });
        }
        if (menu.Items.Count > 0) menu.Items.Add(new Separator());
        Item(Loc.L("Scegli un file…"), AddImageFile);
        menu.IsOpen = true;
    }

    private void AddImageFile()
    {
        var patterns = string.Join(";", ClipboardService.ImageExtensions.Select(extension => "*" + extension));
        var dialog = new Microsoft.Win32.OpenFileDialog { Filter = $"{Loc.L("Immagine")}|{patterns}", Title = Loc.L("Aggiungi un'immagine") };
        if (dialog.ShowDialog(this) != true) return;
        if (ClipboardService.FileToPng(dialog.FileName) is not { } png)
        {
            Dialog.Message(this, Loc.L("Il file non è un'immagine leggibile."));
            return;
        }
        InsertImage(png, Path.GetFileNameWithoutExtension(dialog.FileName));
    }

    /// L'immagine riempie lo snippet scelto se è ancora vuoto, altrimenti ne crea uno nuovo. Poi si scrive il nome.
    private void InsertImage(byte[] png, string title)
    {
        if (SelectedFolder is not { } folder)
        {
            System.Media.SystemSounds.Beep.Play();
            Dialog.Message(this, Loc.L("Seleziona prima una cartella."));
            return;
        }
        CommitEditor();
        if (SnippetStore.StoreImage(png) is not { } file) return;
        var list = Folders[folder].Snippets;
        var row = editingFolder == folder && editingSnippet is { } s && list[s].Content.Length == 0 && list[s].ImageFile == null ? s : list.Count;
        if (row == list.Count) list.Add(new Snippet { Title = Loc.L("Nuovo snippet") });
        list[row].ImageFile = file;
        var needsName = list[row].Title == Loc.L("Nuovo snippet");
        if (needsName) list[row].Title = title;
        app.SaveSnippets();
        ClearEditor();
        ReloadSnippets(row);
        if (needsName) BeginRename(snippetsList, row);
        else FocusRow(snippetsList, row);
    }

    private void RemoveSnippet()
    {
        if (SelectedFolder is not { } folder || snippetsList.SelectedIndex < 0) return;
        var row = snippetsList.SelectedIndex;
        ClearEditor();
        var removed = Folders[folder].Snippets[row];
        Folders[folder].Snippets.RemoveAt(row);
        app.SaveSnippets();
        SnippetStore.DeleteImages(new[] { removed });
        ReloadSnippets();
        FocusRow(snippetsList, Math.Min(row, Folders[folder].Snippets.Count - 1));
    }

    /// Sposta una cartella. Restano scelti la cartella e lo snippet di prima, qualunque riga si sposti.
    private void MoveFolder(int source, int destination)
    {
        if (destination < 0 || destination >= Folders.Count || destination == source) return;
        var (selected, snippet) = (SelectedFolder, snippetsList.SelectedIndex);
        CommitEditor();
        ClearEditor();
        var folder = Folders[source];
        Folders.RemoveAt(source);
        Folders.Insert(destination, folder);
        app.SaveSnippets();
        ReloadFolders(selected is { } s ? Reorder.Moved(s, source, destination) : null);
        snippetsList.SelectedIndex = snippet;
        if (selected != null) FocusRow(foldersList, foldersList.SelectedIndex);
    }

    private void MoveSnippet(int source, int destination)
    {
        if (SelectedFolder is not { } folder) return;
        var list = Folders[folder].Snippets;
        if (destination < 0 || destination >= list.Count || destination == source) return;
        var selected = snippetsList.SelectedIndex;
        CommitEditor();
        ClearEditor();
        var snippet = list[source];
        list.RemoveAt(source);
        list.Insert(destination, snippet);
        app.SaveSnippets();
        ReloadSnippets();
        if (selected >= 0) FocusRow(snippetsList, Reorder.Moved(selected, source, destination));
    }

    // MARK: - Riordino trascinando

    /// Vale tutta la colonna, anche intestazione e barra in basso: la riga prende il posto di quella alla stessa
    /// altezza del mouse, e fuori dall'elenco il primo o l'ultimo.
    private void EnableReorder(ListBox list, FrameworkElement column, string format, Action<int, int> move)
    {
        InsertionLine? line = null;
        long lastScroll = 0;
        void ShowLine(double? y)
        {
            if (line == null && y != null && AdornerLayer.GetAdornerLayer(list) is { } layer) layer.Add(line = new InsertionLine(list));
            line?.MoveTo(y);
        }

        column.AllowDrop = true;
        list.PreviewMouseLeftButtonDown += (_, e) =>
        {
            dragStart = e.GetPosition(list);
            // Nel campo della rinomina il mouse seleziona il testo.
            dragRow = IsInTextBox(e.OriginalSource) ? -1 : RowAt(list, e.OriginalSource);
        };
        list.PreviewMouseLeftButtonUp += (_, _) => dragRow = -1;
        list.PreviewMouseMove += (_, e) =>
        {
            if (e.LeftButton != MouseButtonState.Pressed || dragRow < 0) return;
            var delta = e.GetPosition(list) - dragStart;
            if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance && Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            var row = dragRow;
            dragRow = -1;
            DragDrop.DoDragDrop(list, new DataObject(format, row), DragDropEffects.Move);
            ShowLine(null);
        };
        column.DragOver += (_, e) =>
        {
            e.Handled = true;
            e.Effects = DragDropEffects.None;
            if (e.Data.GetData(format) is not int source) return;
            var y = e.GetPosition(list).Y;
            // Vicino ai bordi l'elenco scorre, una riga alla volta.
            if (Environment.TickCount64 - lastScroll > 120 && (y < 20 || y > list.ActualHeight - 20) && FindScroll(list) is { } scroll)
            {
                lastScroll = Environment.TickCount64;
                if (y < 20) scroll.LineUp();
                else scroll.LineDown();
            }
            var (destination, top, bottom) = RowAtHeight(list, y);
            var changes = destination >= 0 && destination != source;
            if (changes) e.Effects = DragDropEffects.Move;
            ShowLine(!changes ? null : destination < source ? top : bottom);
        };
        column.DragLeave += (_, _) => ShowLine(null);
        column.Drop += (_, e) =>
        {
            ShowLine(null);
            if (e.Data.GetData(format) is not int source) return;
            move(source, RowAtHeight(list, e.GetPosition(list).Y).Row);
        };
    }

    /// Riga all'altezza y con i suoi bordi; sopra la prima visibile vale quella, sotto l'ultima anche. -1 se l'elenco è vuoto.
    private static (int Row, double Top, double Bottom) RowAtHeight(ListBox list, double y)
    {
        var found = (Row: -1, Top: 0.0, Bottom: 0.0);
        for (var i = 0; i < list.Items.Count; i++)
        {
            // Le righe fuori dalla parte visibile possono non avere un contenitore.
            if (list.ItemContainerGenerator.ContainerFromIndex(i) is not ListBoxItem item) continue;
            var top = item.TranslatePoint(new Point(0, 0), list).Y;
            found = (i, top, top + item.ActualHeight);
            if (y < found.Bottom) break;
        }
        return found;
    }

    private static ScrollViewer? FindScroll(DependencyObject parent)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child as ScrollViewer is { } scroll || (scroll = FindScroll(child)!) != null) return scroll;
        }
        return null;
    }

    private static bool IsInTextBox(object source)
    {
        for (var element = source as DependencyObject; element != null; element = element is Visual ? VisualTreeHelper.GetParent(element) : null)
            if (element is TextBox) return true;
        return false;
    }

    private static int RowAt(ListBox list, object source) =>
        ItemsControl.ContainerFromElement(list, source as DependencyObject) is ListBoxItem item ? list.ItemContainerGenerator.IndexFromContainer(item) : -1;

    /// Selezione iniziale per le istantanee di verifica.
    public void SelectForPreview(int folder, int snippet)
    {
        if (folder >= Folders.Count) return;
        foldersList.SelectedIndex = folder;
        if (snippet < Folders[folder].Snippets.Count) snippetsList.SelectedIndex = snippet;
    }
}

/// Linea che mostra dove finirà la riga trascinata.
sealed class InsertionLine : Adorner
{
    private double? y;

    public InsertionLine(UIElement list) : base(list) => IsHitTestVisible = false;

    public void MoveTo(double? position)
    {
        if (y == position) return;
        y = position;
        InvalidateVisual();
    }

    protected override void OnRender(DrawingContext context)
    {
        if (y is not { } line) return;
        context.DrawRoundedRectangle((Brush)FindResource("AccentFill"), null, new Rect(6, Math.Max(line - 1, 0), Math.Max(AdornedElement.RenderSize.Width - 12, 0), 2), 1, 1);
    }
}

/// Pulsante che registra una combinazione di tasti (scorciatoia principale e dialogo delle cartelle).
sealed class HotKeyRecorder : Button
{
    public HotKeyCombo? Combo;
    public string EmptyTitle = "";
    public Action<HotKeyCombo>? Captured;
    /// Durante la registrazione le scorciatoie di Klipski vanno sospese, se no le intercetta Windows.
    public Action<bool>? RecordingChanged;
    private bool recording;

    public HotKeyRecorder()
    {
        SetResourceReference(StyleProperty, typeof(Button));
        MinWidth = 150;
        Click += (_, _) => Start();
        PreviewKeyDown += OnKeyDown;
        LostKeyboardFocus += (_, _) => Stop();
    }

    public void Refresh()
    {
        if (recording)
        {
            Content = Loc.L("Premi i tasti…");
            return;
        }
        if (Combo is not { } combo)
        {
            Content = EmptyTitle;
            return;
        }
        var keys = new StackPanel { Orientation = Orientation.Horizontal, FlowDirection = FlowDirection.LeftToRight };
        foreach (var part in combo.ToString().Split('+'))
        {
            var text = new TextBlock { Text = part, FontSize = 13, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center };
            text.SetResourceReference(TextBlock.ForegroundProperty, "TextOnAccent");
            var cap = new Border { Child = text };
            cap.SetResourceReference(StyleProperty, "KeyCap");
            keys.Children.Add(cap);
        }
        Content = keys;
    }

    public void Start()
    {
        if (recording) return;
        recording = true;
        RecordingChanged?.Invoke(true);
        Focus();
        Refresh();
    }

    public void Stop()
    {
        if (!recording) return;
        recording = false;
        RecordingChanged?.Invoke(false);
        Refresh();
    }

    private void OnKeyDown(object sender, KeyEventArgs e)
    {
        if (!recording) return;
        e.Handled = true;
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (key == Key.Escape)
        {
            Stop();
            return;
        }
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin)
            return;
        var keys = Keyboard.Modifiers;
        var modifiers = (keys.HasFlag(ModifierKeys.Control) ? Native.MOD_CONTROL : 0) |
                        (keys.HasFlag(ModifierKeys.Alt) ? Native.MOD_ALT : 0) |
                        (keys.HasFlag(ModifierKeys.Shift) ? Native.MOD_SHIFT : 0) |
                        (Keyboard.IsKeyDown(Key.LWin) || Keyboard.IsKeyDown(Key.RWin) ? Native.MOD_WIN : 0); // Keyboard.Modifiers non riporta mai il tasto Win
        if (modifiers == 0)
        {
            System.Media.SystemSounds.Beep.Play(); // serve almeno un modificatore
            return;
        }
        Captured?.Invoke(new HotKeyCombo(modifiers, (uint)KeyInterop.VirtualKeyFromKey(key)));
        Stop();
    }
}

/// Finestre di dialogo modali (equivalenti di NSAlert), con Mica e controlli Fluent.
static class Dialog
{
    public static string? Prompt(Window owner, string message, string placeholder, string text)
    {
        var field = new TextBox { Text = text, Margin = new Thickness(0, 12, 0, 0), MinWidth = 300 };
        var hint = new TextBlock { Text = placeholder, Margin = new Thickness(11, 12, 0, 0), IsHitTestVisible = false, VerticalAlignment = VerticalAlignment.Center };
        hint.SetResourceReference(TextBlock.ForegroundProperty, "TextSecondary");
        hint.Visibility = text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        field.TextChanged += (_, _) => hint.Visibility = field.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        var input = new Grid();
        input.Children.Add(field);
        input.Children.Add(hint);
        var ok = Show(owner, message, null, input, Loc.L("OK"), Loc.L("Annulla"), () => { field.Focus(); field.SelectAll(); });
        return ok ? field.Text.Trim() : null;
    }

    public static bool Confirm(Window owner, string message, string info, string action) =>
        Show(owner, message, info, null, action, Loc.L("Annulla"), null);

    public static void Message(Window owner, string message, string? info = null) =>
        Show(owner, message, info, null, Loc.L("OK"), null, null);

    public static bool Show(Window owner, string message, string? info, FrameworkElement? extra, string primary, string? secondary, Action? loaded)
    {
        var panel = new StackPanel { Margin = new Thickness(24, 20, 24, 0) };
        panel.Children.Add(new TextBlock { Text = message, FontSize = 16, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, MaxWidth = 360 });
        if (info != null) panel.Children.Add(new TextBlock { Text = info, Margin = new Thickness(0, 8, 0, 0), TextWrapping = TextWrapping.Wrap, MaxWidth = 360 });
        if (extra != null) panel.Children.Add(extra);

        var window = new Window
        {
            Owner = owner,
            Title = "Klipski",
            SizeToContent = SizeToContent.WidthAndHeight,
            ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            ShowInTaskbar = false,
            FontFamily = Theme.Font,
            FontSize = 14,
            FlowDirection = owner.FlowDirection,
            MinWidth = 380
        };
        window.SetResourceReference(Window.BackgroundProperty, "WindowFill");
        window.SourceInitialized += (_, _) => Backdrop.Apply(window, new WindowInteropHelper(window).Handle, Native.DWMSBT_MAINWINDOW);

        var buttons = new UniformGrid { Rows = 1, HorizontalAlignment = HorizontalAlignment.Stretch };
        var primaryButton = new Button { Content = primary, IsDefault = true, Margin = new Thickness(0, 0, secondary == null ? 0 : 8, 0) };
        primaryButton.SetResourceReference(FrameworkElement.StyleProperty, "AccentButton");
        primaryButton.Click += (_, _) => window.DialogResult = true;
        buttons.Children.Add(primaryButton);
        if (secondary != null) buttons.Children.Add(new Button { Content = secondary, IsCancel = true });
        var footer = new Border { Padding = new Thickness(24), Margin = new Thickness(0, 24, 0, 0), Child = buttons };
        footer.SetResourceReference(Border.BackgroundProperty, "CardFill");

        var root = new DockPanel();
        DockPanel.SetDock(footer, Dock.Bottom);
        root.Children.Add(footer);
        root.Children.Add(panel);
        window.Content = root;
        if (loaded != null) window.Loaded += (_, _) => loaded();
        return window.ShowDialog() == true;
    }
}
