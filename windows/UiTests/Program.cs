using System.Reflection;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace Klipski;

static class UiTests
{
    private static int failures;
    private static string shots = "";
    private static AppController app = null!;
    private static MenuController menu = null!;

    [STAThread]
    static int Main(string[] args)
    {
        shots = Path.GetFullPath(args.Length > 0 ? args[0] : "ui-shots");
        Directory.CreateDirectory(shots);
        var data = Path.Combine(Path.GetTempPath(), "klipski-ui-" + Guid.NewGuid().ToString("N")[..8]);
        AppPaths.SupportDirectory = data;
        Seed(data);
        Theme.Refresh();
        var application = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        application.Resources.MergedDictionaries.Add(new ResourceDictionary { Source = new Uri("pack://application:,,,/Klipski;component/Fluent.xaml") });
        application.DispatcherUnhandledException += (_, e) =>
        {
            Check(false, "eccezione: " + e.Exception);
            e.Handled = true;
        };
        application.Startup += async (_, _) =>
        {
            try
            {
                app = new AppController("it");
                menu = Field<MenuController>(app, "menu");
                await MenuPages();
                await MenuPreviews();
                await SnippetSettings();
                await DataPage();
                await ReleaseNotes();
            }
            catch (Exception e) { Check(false, "eccezione: " + e); }
            application.Shutdown();
        };
        application.Run();
        try { Directory.Delete(data, recursive: true); } catch (IOException) { }
        Console.WriteLine(failures == 0 ? "UI OK" : $"{failures} CONTROLLI FALLITI");
        return failures == 0 ? 0 : 1;
    }

    private static void Seed(string data)
    {
        Directory.CreateDirectory(Path.Combine(data, "images"));
        var items = new List<object>();
        for (var i = 1; i <= 41; i++) items.Add(new { id = Guid.NewGuid().ToString().ToUpperInvariant(), kind = "text", text = $"testo {i}", hash = i, createdAt = 787000000.0 - i });
        foreach (var (color, i) in new[] { (Colors.IndianRed, 0), (Colors.SeaGreen, 1), (Colors.SteelBlue, 2) })
        {
            var pixels = Enumerable.Repeat(new[] { color.B, color.G, color.R, (byte)255 }, 120 * 80).SelectMany(p => p).ToArray();
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(BitmapSource.Create(120, 80, 96, 96, PixelFormats.Bgra32, null, pixels, 480)));
            using (var file = File.Create(Path.Combine(data, "images", $"{i}.png"))) encoder.Save(file);
            items.Add(new { id = Guid.NewGuid().ToString().ToUpperInvariant(), kind = "image", imageFile = $"{i}.png", hash = 100 + i, createdAt = 786000000.0 - i });
        }
        File.WriteAllText(Path.Combine(data, "history.json"), JsonSerializer.Serialize(items));
        File.WriteAllText(Path.Combine(data, "snippets.json"), JsonSerializer.Serialize(new[]
        {
            new { name = "Prima", snippets = "ABCD".Select(c => new { title = c.ToString(), content = $"testo {c}\nseconda riga" }).ToArray() },
            new { name = "Seconda", snippets = new[] { new { title = "X", content = "x" } } }
        }));
    }

    // MARK: - Menu

    private static List<MenuPopup> Stack => Field<List<MenuPopup>>(menu, "stack");
    private static List<(MenuEntry Entry, FrameworkElement View)> Rows(MenuPopup popup) => Field<List<(MenuEntry, FrameworkElement)>>(popup, "rows");

    /// Titoli visibili così come sono disegnati.
    private static string Titles(MenuPopup popup) => string.Join("|", Rows(popup)
        .Where(r => !r.Entry.Separator && r.View.Visibility == Visibility.Visible)
        .Select(r => Labels(r.View).Select(l => l.Inlines.FirstInline).OfType<Run>().Select(run => run.Text).FirstOrDefault(t => t.Length > 1) ?? "?"));

    private static IEnumerable<TextBlock> Labels(DependencyObject parent)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child is TextBlock text) yield return text;
            foreach (var inner in Labels(child)) yield return inner;
        }
    }

    private static int Count(MenuPopup popup) => popup.Entries.Count(e => e.Remove != null);
    private static string Selected(int level) => Stack.Count > level ? Stack[level].SelectedEntry?.Title ?? "-" : "chiuso";

    private static async Task Open()
    {
        menu.CloseAll();
        await Task.Delay(500);
        await Input.MoveTo(new Point(420, 120));
        app.ShowMenu();
        await Task.Delay(700);
        await Input.MoveTo(new Point(5, 5));
        await Task.Delay(500);
        menu.Highlight(0, openChild: false);
        await Task.Delay(300);
    }

    private static async Task MenuPages()
    {
        await Open();
        Equal("1–20|21–40|41–41|Immagini (3)|Prima|Seconda|Impostazioni…|Esci", Titles(Stack[0]), "voci del menu");
        await Input.Press(Key.Right, Key.Down);
        Equal("testo 2", Selected(1), "seconda voce");
        await Input.Press(Key.Delete);
        Equal("1–20|21–40|Immagini (3)|Prima|Seconda|Impostazioni…|Esci", Titles(Stack[0]), "pagine dopo la rimozione");
        Equal("testo 3", Selected(1), "evidenziata la successiva");
        Equal(20, Count(Stack[1]), "la pagina resta piena");
        await Input.Press(Key.Delete);
        Equal("1–20|21–39|Immagini (3)|Prima|Seconda|Impostazioni…|Esci", Titles(Stack[0]), "ultima pagina accorciata");
        Shot("menu-pagine");
        await Input.Press(Key.Left, Key.Down, Key.Right);
        Equal(19, Count(Stack[1]), "seconda pagina");
        for (var i = 0; i < 18; i++) app.History.Remove(app.History.TextItems.Last());
        await Open();
        await Input.Press(Key.Down, Key.Right);
        Equal("1–20|21–21|Immagini (3)|Prima|Seconda|Impostazioni…|Esci", Titles(Stack[0]), "pagina con un solo testo");
        await Input.Press(Key.Delete);
        await Task.Delay(400);
        Equal("1–20|Immagini (3)|Prima|Seconda|Impostazioni…|Esci", Titles(Stack[0]), "la pagina vuota sparisce");
        Equal("1–20", Titles(Stack[0]).Split('|')[Stack[0].Selected], "si torna alla pagina prima");
        await Input.Press(Key.Right);
        Equal("testo 1", Selected(1), "si entra nella pagina prima");
        menu.CloseAll();
    }

    private static async Task MenuPreviews()
    {
        bool ImageOpen() => Field<Window?>(menu, "preview")?.IsVisible == true;
        bool ImageInFront() => Field<OverlayWindow>(menu, "preview") is var image && Stack.All(popup => Input.IsAbove(image.Hwnd, popup.Hwnd));
        bool NoteOpen() => Field<Window?>(menu, "note")?.IsVisible == true;

        await Open();
        await Input.Press(Key.Down, Key.Right);
        Equal(3, Count(Stack[1]), "immagini");
        Check(!ImageOpen(), "anteprima immagini non automatica");
        await Input.Press(Key.Space);
        Check(ImageOpen(), "Spazio apre l'anteprima");
        Check(ImageInFront(), "l'anteprima è davanti ai menu");
        Shot("menu-immagine");
        await Input.Press(Key.Down);
        Check(ImageOpen() && ImageInFront(), "l'anteprima segue le frecce e resta davanti");
        await Input.Press(Key.Delete);
        Check(ImageOpen() && ImageInFront() && Count(Stack[1]) == 2, "l'anteprima resta dopo una rimozione");
        Equal("Immagini (2)", Titles(Stack[0]).Split('|')[1], "conteggio immagini");
        await Input.Press(Key.Space);
        Check(!ImageOpen() && Stack.Count == 2, "Spazio la chiude e il menu resta");

        await Input.Press(Key.Left, Key.Down, Key.Right);
        await Task.Delay(300);
        Equal("A", Selected(1), "primo snippet");
        Check(NoteOpen(), "anteprima dello snippet");
        if (Field<OverlayWindow?>(menu, "note") is { IsVisible: true } note)
        {
            Native.GetWindowRect(note.Hwnd, out var area);
            foreach (var popup in Stack)
            {
                Native.GetWindowRect(popup.Hwnd, out var rect);
                Check(area.Left >= rect.Right || area.Right <= rect.Left, "l'anteprima non copre i menu");
            }
            Check(area.Right > area.Left && area.Bottom > area.Top, "l'anteprima ha una misura");
        }
        Shot("menu-snippet");
        await Task.Delay(1200);
        Shot("menu-snippet-dopo");
        Equal("A|B|C|D", string.Join("|", Stack[1].Entries.Select(e => e.Title)), "snippet della cartella");
        app.Settings.SnippetPreview = 0;
        await Input.Press(Key.Down);
        Check(!NoteOpen(), "con Mai non compare");
        app.Settings.SnippetPreview = 1;
        await Input.Press(Key.Down);
        Check(!NoteOpen(), "con ritardo: non subito");
        await Task.Delay(900);
        Check(NoteOpen(), "con ritardo: dopo l'attesa");
        menu.CloseAll();
        Check(!NoteOpen(), "chiuso il menu l'anteprima sparisce");
        app.Settings.SnippetPreview = 2;
        await Task.Delay(400);
    }

    // MARK: - Impostazioni › Snippet

    private static SettingsWindow settings = null!;
    private static ListBox folders = null!, snippets = null!;
    private static TextBox content = null!;

    private static string Order => string.Join(" ", app.Snippets.Folders.Select(f => f.Name + ":" + string.Join(",", f.Snippets.Select(s => s.Title))));

    private static string Focused()
    {
        var focus = Keyboard.FocusedElement as DependencyObject;
        if (focus == content) return "contenuto";
        var rename = focus is TextBox;
        for (var element = focus; element != null; element = VisualTreeHelper.GetParent(element))
        {
            if (element == folders) return rename ? "rinomina cartella" : "cartelle";
            if (element == snippets) return rename ? "rinomina snippet" : "snippet";
            if (element == Field<ListBox>(settings, "sidebar")) return "sezioni";
        }
        return focus?.GetType().Name ?? "niente";
    }

    /// Punto dello schermo dentro una riga: 0 = bordo alto, 1 = bordo basso.
    private static Point RowPoint(ListBox list, int row, double height = 0.5)
    {
        var item = (ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(row);
        return item.PointToScreen(new Point(item.ActualWidth / 2, item.ActualHeight * height));
    }

    private static async Task SnippetSettings()
    {
        app.OpenCustomizer(2);
        await Task.Delay(1200);
        settings = Application.Current.Windows.OfType<SettingsWindow>().Single();
        settings.Activate();
        folders = Field<ListBox>(settings, "foldersList");
        snippets = Field<ListBox>(settings, "snippetsList");
        content = Field<TextBox>(settings, "contentField");
        var sidebar = Field<ListBox>(settings, "sidebar");
        ((ListBoxItem)sidebar.ItemContainerGenerator.ContainerFromIndex(2)).Focus();
        await Task.Delay(200);

        await Input.Press(Key.Right);
        Equal("cartelle", Focused(), "→ dalle sezioni");
        await Input.Press(Key.Right, Key.Down);
        Equal("snippet", Focused(), "→ dalle cartelle");
        Equal("testo B\nseconda riga", content.Text.Replace("\r", ""), "contenuto dello snippet scelto");

        await Input.Press(Key.Enter);
        Equal("rinomina snippet", Focused(), "Invio apre la rinomina");
        Shot("impostazioni-rinomina");
        await Input.Type("nuovo");
        await Input.Press(Key.Enter);
        Equal("Prima:A,nuovo,C,D Seconda:X", Order.Replace("Nuovo", "nuovo"), "rinomina salvata");
        Equal("snippet", Focused(), "dopo la rinomina il fuoco torna all'elenco");
        await Input.Press(Key.F2);
        await Input.Type("zzz");
        await Input.Press(Key.Escape);
        Equal("Prima:A,nuovo,C,D Seconda:X", Order, "Esc annulla la rinomina");
        Check(settings.IsVisible, "Esc non chiude la finestra");
        Equal("snippet", Focused(), "dopo Esc il fuoco torna all'elenco");

        await Input.Press(Key.Right);
        Equal("contenuto", Focused(), "→ dallo snippet");
        await Input.Press(Key.End);
        await Input.Type("q");
        await Input.Press(Key.Escape);
        Equal("snippet", Focused(), "Esc esce dal contenuto");
        Check(app.Snippets.Folders[0].Snippets[1].Content.Contains('q'), "contenuto salvato");
        await Input.Press(Key.Left);
        Equal("cartelle", Focused(), "← dagli snippet");
        await Input.Press(Key.Enter);
        Equal("rinomina cartella", Focused(), "Invio rinomina la cartella");
        await Input.Type("uno");
        await Input.Press(Key.Enter);
        Equal("uno:A,nuovo,C,D Seconda:X", Order, "cartella rinominata");
        await Input.Press(Key.Left);
        Equal("sezioni", Focused(), "← dalle cartelle");

        await ContextMenus();
        await FolderShortcut();
        await Reorder();
        await AddAndRemove();
        Shot("impostazioni-snippet");
        await ImageSnippets();
    }

    private static async Task ContextMenus()
    {
        await Input.Click(RowPoint(snippets, 2), right: true);
        Shot("impostazioni-clic-destro");
        Equal(2, snippets.SelectedIndex, "il clic destro sceglie la riga");
        await Input.Press(Key.Down, Key.Enter);
        await Task.Delay(300);
        Equal("rinomina snippet", Focused(), "Rinomina dal clic destro");
        await Input.Type("tre");
        await Input.Press(Key.Enter);
        Equal("uno:A,nuovo,tre,D Seconda:X", Order, "rinominato dal clic destro");
        await Input.Click(RowPoint(snippets, 2), right: true);
        await Input.Press(Key.Down, Key.Down, Key.Enter);
        Equal("uno:A,tre,nuovo,D Seconda:X", Order, "Sposta su");
        Equal(1, snippets.SelectedIndex, "Sposta su tiene la scelta");
        await Input.Click(RowPoint(snippets, 0), times: 2);
        Equal("rinomina snippet", Focused(), "doppio clic rinomina");
        await Input.Press(Key.Escape);
    }

    private static async Task FolderShortcut()
    {
        await Input.Click(RowPoint(folders, 0), right: true);
        await Input.Press(Key.Down, Key.Down, Key.Enter);
        await Task.Delay(500);
        var dialog = Application.Current.Windows.OfType<Window>().Single(w => w.Owner == settings);
        var picker = Keyboard.FocusedElement as HotKeyRecorder;
        Check(picker != null, "il dialogo della scorciatoia parte con il fuoco sul pulsante");
        Equal(Loc.L("Premi i tasti…"), picker?.Content as string, "il pulsante è già in ascolto");
        Shot("impostazioni-scorciatoia-cartella");
        await Input.Press(Key.Escape);
        if (dialog.IsVisible) await Input.Press(Key.Escape);
        Check(!dialog.IsVisible, "Esc chiude il dialogo");
        Equal(null, app.Snippets.Folders[0].HotKeyCode, "nessuna scorciatoia salvata");
    }

    private static async Task Reorder()
    {
        // Scelto "tre" (riga 1): deve restare scelto qualunque riga si sposti.
        await Input.Click(RowPoint(snippets, 1));
        var text = content.Text;
        await Input.Drag(RowPoint(snippets, 3), RowPoint(snippets, 0, 0.8), () => Shot("impostazioni-trascina"));
        Equal("uno:D,A,tre,nuovo Seconda:X", Order, "trascinato sulla prima riga, metà bassa");
        // Come nel Mac il clic che inizia il trascinamento sceglie la riga: conta che editor ed elenco combacino.
        Equal(app.Snippets.Folders[0].Snippets[snippets.SelectedIndex].Content, content.Text.Replace("\r\n", "\n"), "editor sulla riga scelta");
        var top = RowPoint(snippets, 0, 0);
        await Input.Drag(RowPoint(snippets, 2), new Point(top.X, top.Y - 16));
        Equal("uno:tre,D,A,nuovo Seconda:X", Order, "trascinato sopra la prima riga");
        var bottom = RowPoint(snippets, 3, 1);
        await Input.Drag(RowPoint(snippets, 0), new Point(bottom.X, bottom.Y + 60));
        Equal("uno:D,A,nuovo,tre Seconda:X", Order, "trascinato sotto l'ultima");
        await Input.Drag(RowPoint(folders, 1), RowPoint(folders, 0));
        Equal("Seconda:X uno:D,A,nuovo,tre", Order, "cartella al primo posto");
        Check(text.Length > 0, "contenuto presente");
    }

    private static async Task AddAndRemove()
    {
        await Input.Click(RowPoint(folders, 1));
        await Input.Press(Key.Right, Key.Down);
        var before = app.Snippets.Folders[1].Snippets.Count;
        await Input.Press(Key.Delete);
        Equal(before - 1, app.Snippets.Folders[1].Snippets.Count, "Canc elimina lo snippet");
        Equal("snippet", Focused(), "dopo Canc il fuoco resta nell'elenco");
        typeof(SettingsWindow).GetMethod("AddSnippet", BindingFlags.NonPublic | BindingFlags.Instance)!.Invoke(settings, null);
        await Task.Delay(300);
        Equal("rinomina snippet", Focused(), "un nuovo snippet parte dalla rinomina");
        await Input.Type("ultimo");
        await Input.Press(Key.Enter);
        Equal("ultimo", app.Snippets.Folders[1].Snippets[^1].Title, "nuovo snippet con il nome scritto");
    }

    private static async Task ImageSnippets()
    {
        var list = app.Snippets.Folders[1].Snippets;
        var count = list.Count;
        string[] Files() => Directory.Exists(AppPaths.SnippetImagesDirectory) ? Directory.GetFiles(AppPaths.SnippetImagesDirectory) : [];

        // "ultimo" è vuoto: il testo si incolla, poi svuotato prende l'immagine.
        Clipboard.SetText("incollato");
        await Input.Press(Key.Right);
        await Input.Ctrl(Key.V);
        Equal("incollato", content.Text, "Ctrl+V incolla il testo nel contenuto");
        await Input.Ctrl(Key.A);
        await Input.Press(Key.Delete);
        Clipboard.SetImage(new BitmapImage(new Uri(Path.Combine(AppPaths.ImagesDirectory, Path.GetFileName(app.History.ImagePath(app.History.ImageItems.First())!)))));
        await Input.Ctrl(Key.V);
        Equal(count, list.Count, "lo snippet vuoto diventa immagine");
        Check(list[^1].ImageFile != null && list[^1].Title == "ultimo", "Ctrl+V con un'immagine, il nome resta");
        Equal(1, Files().Length, "immagine salvata");
        Check(!content.IsVisible && Field<Image>(settings, "contentImage").IsVisible, "l'immagine al posto del testo");
        Equal("snippet", Focused(), "il fuoco torna all'elenco");
        Shot("impostazioni-snippet-immagine");

        await Input.Ctrl(Key.V);
        Equal("rinomina snippet", Focused(), "un'altra immagine parte dalla rinomina");
        await Input.Type("foto");
        await Input.Press(Key.Enter);
        Equal(count + 1, list.Count, "la seconda immagine è uno snippet nuovo");
        Equal("foto", list[^1].Title.ToLowerInvariant(), "nome scritto");

        var button = Field<Button>(settings, "imageButton");
        await Input.Click(button.PointToScreen(new Point(button.ActualWidth / 2, button.ActualHeight / 2)));
        Shot("impostazioni-aggiungi-immagine");
        await Input.Press(Key.Down, Key.Enter);
        await Task.Delay(300);
        Equal("rinomina snippet", Focused(), "immagine recente scelta dal pulsante");
        await Input.Press(Key.Enter);
        Equal(3, Files().Length, "tre immagini");
        await Input.Press(Key.Delete);
        Equal(2, Files().Length, "Canc toglie anche il file");
        Equal(count + 1, list.Count, "snippet tolto");

        settings.Hide();
        await Open();
        menu.Highlight(Stack[0].Entries.ToList().FindIndex(e => e.Title == app.Snippets.Folders[1].Name), openChild: true);
        await Task.Delay(600);
        await Input.Press(Key.Up);
        await Task.Delay(400);
        Check(Field<Window?>(menu, "note")?.IsVisible == true, "anteprima dello snippet immagine");
        Shot("menu-snippet-immagine");
        var before = app.History.ImageItems.Count();
        await Input.Press(Key.Enter);
        Check(app.History.ImageItems.Count() >= before && app.History.Items[0].Kind == ClipKind.Image, "scelto, l'immagine va in cima alla cronologia");
        settings.Show();
        settings.Activate();
        await Task.Delay(400);

        // Gli altri controlli si aspettano "ultimo" in fondo.
        await Input.Click(RowPoint(snippets, list.Count - 1));
        await Input.Press(Key.Delete);
    }

    private static async Task UpdateButton()
    {
        void Status(UpdateStatus status) => typeof(AppController).GetProperty("UpdateStatus")!.GetSetMethod(true)!.Invoke(app, [status]);
        var button = Field<Button>(settings, "checkButton");
        Status(UpdateStatus.Checking);
        await Task.Delay(300);
        Check(!button.IsEnabled && (string)button.Content == Loc.L("Controllo in corso…"), "pulsante spento durante il controllo");
        Shot("impostazioni-controllo");
        Status(UpdateStatus.Installing);
        Check(!button.IsEnabled && (string)button.Content == Loc.L("Aggiornamento in corso…"), "pulsante spento durante l'installazione");
        Status(UpdateStatus.Idle);
        Check(button.IsEnabled && (string)button.Content == Loc.L("Controlla ora"), "pulsante di nuovo attivo");
    }

    private static async Task DataPage()
    {
        var sidebar = Field<ListBox>(settings, "sidebar");
        foreach (var (section, name) in new[] { (3, "dati"), (0, "generale") })
        {
            sidebar.SelectedIndex = section;
            await Task.Delay(400);
            Shot("impostazioni-" + name);
        }
        await UpdateButton();
        settings.Close();
        Check(new SnippetStore().Folders[1].Snippets[^1].Title == "ultimo", "snippets.json salvato");
    }

    private static async Task ReleaseNotes()
    {
        app.ShowReleaseNotes();
        await Task.Delay(800);
        var window = Application.Current.Windows.OfType<WhatsNewWindow>().SingleOrDefault();
        Check(window != null, "Novità si apre da Impostazioni");
        Shot("novita");
        await Input.Press(Key.Enter);
        Check(window?.IsVisible != true, "Invio chiude Novità");
    }

    // MARK: - Aiuti

    private static T Field<T>(object target, string name) =>
        (T)target.GetType().GetField(name, BindingFlags.NonPublic | BindingFlags.Public | BindingFlags.Instance)!.GetValue(target)!;

    private static void Shot(string name) => Input.Screenshot(Path.Combine(shots, name + ".png"));

    private static void Equal<T>(T expected, T actual, string what)
    {
        var ok = Equals(expected, actual);
        Check(ok, ok ? what : $"{what}: atteso '{expected}', trovato '{actual}'");
    }

    private static void Check(bool condition, string what)
    {
        if (!condition) failures++;
        Console.WriteLine($"{(condition ? "ok  " : "FAIL")} {what}");
    }
}
