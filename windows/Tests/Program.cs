using System.Text;
using System.Text.Json;

namespace Klipski;

static class Tests
{
    private static int failures;

    static int Main()
    {
        var root = Path.Combine(Path.GetTempPath(), "klipski-tests-" + Guid.NewGuid().ToString("N")[..8]);
        try
        {
            Run(root, "hash identico al Mac", HashMatchesSwift);
            Run(root, "deduplica testi", TextDedupe);
            Run(root, "limiti testi", TextLimit);
            Run(root, "deduplica e limiti immagini", Images);
            Run(root, "persistenza cronologia", HistoryRoundTrip);
            Run(root, "history.json scritto dal Mac", MacHistory);
            Run(root, "pulisci cronologia", ClearHistory);
            Run(root, "rimozione di una voce", RemoveItem);
            Run(root, "snippet: primo avvio e round-trip", SnippetsRoundTrip);
            Run(root, "snippet: migrazione dal formato piatto", SnippetsMigration);
            Run(root, "snippet: immagini e backup", SnippetImages);
            Run(root, "impostazioni: default e round-trip", SettingsRoundTrip);
            Run(root, "backup: esportazione in formato Mac", BackupExport);
            Run(root, "backup: importazione di un file del Mac", BackupFromMac);
            Run(root, "backup: file non validi", BackupInvalid);
            Run(root, "backup: scorciatoie andata e ritorno", BackupHotKeys);
            Run(root, "paginazione: pagine", PagingPages);
            Run(root, "paginazione: filtro e ricerca", PagingFilter);
            Run(root, "paginazione: titoli dopo una rimozione", PagingTitles);
            Run(root, "riordino: la scelta segue l'elemento", ReorderKeepsSelection);
            Run(root, "anteprima snippet: impostazione e backup", SnippetPreviewSetting);
            Run(root, "impostazioni: pagina testi e aggiornamento automatico", SettingsNewDefaults);
            Run(root, "scorciatoie delle cartelle", FolderHotKeys);
            Run(root, "backup: testi per pagina", BackupPageSize);
            Run(root, "aggiornamenti: scelta della release", ReleasePick);
            Run(root, "aggiornamenti: sostituzione dell'exe", UpdaterSwap);
            Run(root, "importazione da Clipy", ClipyImport);
            Run(root, "novità: versioni da mostrare", WhatsNewReleases);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
        Console.WriteLine(failures == 0 ? "TUTTI I TEST OK" : $"{failures} CONTROLLI FALLITI");
        return failures == 0 ? 0 : 1;
    }

    private static void Run(string root, string name, Action test)
    {
        AppPaths.SupportDirectory = Path.Combine(root, name.Replace(' ', '-').Replace(':', '-'));
        Directory.CreateDirectory(AppPaths.SupportDirectory);
        var before = failures;
        try { test(); }
        catch (Exception e) { Fail($"eccezione: {e}"); }
        Console.WriteLine($"{(failures == before ? "ok  " : "FAIL")} {name}");
    }

    private static void Check(bool condition, string what)
    {
        if (!condition) Fail(what);
    }

    private static void Fail(string what)
    {
        failures++;
        Console.WriteLine("     ✗ " + what);
    }

    private static byte[] Png(int seed) => Enumerable.Range(0, 64).Select(i => (byte)(i * seed)).ToArray();

    // MARK: - Cronologia

    private static void HashMatchesSwift()
    {
        // Valori calcolati con l'algoritmo di HistoryStore.swift ((h &* 33) ^ b su Int a 64 bit).
        Check(HistoryStore.StableHash(Encoding.UTF8.GetBytes("hello")) == 210631454183, "hash di \"hello\"");
        Check(HistoryStore.StableHash(Encoding.UTF8.GetBytes("città €")) == 8243105030288457600, "hash UTF-8");
        Check(HistoryStore.StableHash(Enumerable.Repeat(Enumerable.Range(0, 256).Select(i => (byte)i), 50).SelectMany(b => b).ToArray()) == 6273597610915726597, "hash con overflow");
    }

    private static void TextDedupe()
    {
        var h = new HistoryStore(50, 10);
        h.AddText("a");
        h.AddText("b");
        h.AddText("a");
        h.AddText("");
        var texts = h.TextItems.Select(i => i.Text).ToList();
        Check(texts.SequenceEqual(new[] { "a", "b" }), $"attesi [a, b], trovati [{string.Join(", ", texts)}]");
    }

    private static void TextLimit()
    {
        var h = new HistoryStore(3, 10);
        for (var i = 1; i <= 5; i++) h.AddText($"t{i}");
        Check(h.TextItems.Select(i => i.Text).SequenceEqual(new[] { "t5", "t4", "t3" }), "restano i 3 più recenti");
        h.UpdateLimits(0, 0);
        Check(h.TextLimit == 1 && h.ImageLimit == 1, "limite minimo 1 come su Mac");
        Check(h.TextItems.Count() == 1, "riduzione del limite applicata subito");
    }

    private static void Images()
    {
        var h = new HistoryStore(50, 2);
        h.AddImage(Png(1));
        h.AddText("testo in mezzo");
        h.AddImage(Png(1));
        Check(h.ImageItems.Count() == 1, "stessa immagine due volte → una voce");
        Check(h.Items[0].Kind == ClipKind.Image, "l'immagine ripetuta torna in cima");
        Check(Directory.GetFiles(AppPaths.ImagesDirectory).Length == 1, "un solo file PNG");
        h.AddImage(Png(2));
        h.AddImage(Png(3));
        Check(h.ImageItems.Count() == 2, "limite immagini 2");
        Check(Directory.GetFiles(AppPaths.ImagesDirectory).Length == 2, "il file dell'immagine scartata viene cancellato");
        Check(h.TextItems.Count() == 1, "i testi non contano nel limite immagini");
    }

    private static void HistoryRoundTrip()
    {
        var h = new HistoryStore(50, 10);
        h.AddText("riga 1\nriga 2 \"virgolette\" è");
        h.AddText("password", concealed: true);
        h.AddImage(Png(5));
        var reloaded = new HistoryStore(50, 10);
        Check(reloaded.Items.Count == 3, "3 voci dopo la rilettura");
        for (var i = 0; i < Math.Min(3, reloaded.Items.Count); i++)
        {
            var a = h.Items[i];
            var b = reloaded.Items[i];
            Check(a.Id == b.Id && a.Kind == b.Kind && a.Text == b.Text && a.ImageFile == b.ImageFile && a.Hash == b.Hash && a.Concealed == b.Concealed,
                  $"voce {i} identica");
            Check(Math.Abs((a.CreatedAt - b.CreatedAt).TotalMilliseconds) < 1, $"data della voce {i}");
        }
        using var doc = JsonDocument.Parse(File.ReadAllBytes(AppPaths.File("history.json")));
        var first = doc.RootElement[0];
        Check(first.GetProperty("kind").GetString() == "image" && first.GetProperty("imageFile").GetString()!.EndsWith(".png"), "schema immagine");
        Check(first.GetProperty("id").GetString() == first.GetProperty("id").GetString()!.ToUpperInvariant(), "UUID maiuscolo come Swift");
        Check(first.GetProperty("createdAt").ValueKind == JsonValueKind.Number, "createdAt numerico (secondi dal 2001)");
        Check(!File.Exists(AppPaths.File("history.json.tmp")), "nessun file temporaneo rimasto");
    }

    private static void MacHistory()
    {
        // Esempio di history.json come lo scrive JSONEncoder su Mac (concealed assente nelle voci vecchie).
        File.WriteAllText(AppPaths.File("history.json"), """
            [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"text","text":"ciao","hash":6385123718,"createdAt":782049600},
             {"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"text","text":"segreto","hash":1,"createdAt":782049500.25,"concealed":true}]
            """);
        var h = new HistoryStore(50, 10);
        Check(h.Items.Count == 2, "2 voci lette");
        Check(h.Items[0].Text == "ciao" && h.Items[0].Concealed == null, "voce senza concealed");
        Check(h.Items[1].Concealed == true, "voce riservata");
        Check(h.Items[0].CreatedAt.ToUniversalTime() == new DateTime(2025, 10, 13, 12, 0, 0, DateTimeKind.Utc), "data dal riferimento 2001");
    }

    private static void RemoveItem()
    {
        var h = new HistoryStore(50, 10);
        h.AddText("resta");
        h.AddText("via");
        h.AddImage(Png(8));
        h.AddImage(Png(9));
        h.Remove(h.TextItems.First());
        Check(h.TextItems.Select(i => i.Text).SequenceEqual(new[] { "resta" }), "tolto solo il testo scelto");
        var kept = h.ImageItems.Last();
        h.Remove(h.ImageItems.First());
        Check(h.ImageItems.Single().Id == kept.Id, "tolta solo l'immagine scelta");
        Check(Directory.GetFiles(AppPaths.ImagesDirectory).Single() == h.ImagePath(kept), "cancellato solo il suo file");
        Check(new HistoryStore(50, 10).Items.Count == 2, "rimozione salvata su disco");
    }

    private static void ClearHistory()
    {
        var h = new HistoryStore(50, 10);
        h.AddText("x");
        h.AddImage(Png(7));
        h.Clear();
        Check(h.Items.Count == 0 && Directory.GetFiles(AppPaths.ImagesDirectory).Length == 0, "voci e file cancellati");
        Check(new HistoryStore(50, 10).Items.Count == 0, "vuota anche dopo la rilettura");
    }

    // MARK: - Snippet e impostazioni

    private static void SnippetsRoundTrip()
    {
        var s = new SnippetStore();
        Check(s.Folders.Count == 1 && s.Folders[0].Snippets.Count == 3, "cartella di esempio al primo avvio");
        s.Folders.Add(new SnippetFolder { Name = "Mails", Snippets = { new Snippet { Title = "Firma", Content = "Ciao,\nMartin" } } });
        (s.Folders[0], s.Folders[1]) = (s.Folders[1], s.Folders[0]);
        s.Save();
        var reloaded = new SnippetStore();
        Check(reloaded.Folders.Select(f => f.Name).SequenceEqual(s.Folders.Select(f => f.Name)), "ordine delle cartelle salvato");
        Check(reloaded.Folders[0].Snippets[0].Content == "Ciao,\nMartin", "contenuto multiriga");
        var json = File.ReadAllText(AppPaths.File("snippets.json"));
        Check(json.Contains("\"name\"") && json.Contains("\"snippets\"") && json.Contains("\"title\"") && json.Contains("\"content\""), "chiavi come SnippetStore.swift");
    }

    private static void SnippetImages()
    {
        var png = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3 };
        var s = new SnippetStore();
        var first = SnippetStore.StoreImage(png)!;
        s.Folders[0].Snippets.Add(new Snippet { Title = "Logo", ImageFile = first });
        s.Save();
        var json = File.ReadAllText(AppPaths.File("snippets.json"));
        Check(json.Contains("\"imageFile\"") && !json.Contains("imageData"), "in snippets.json solo il nome del file");
        var reloaded = new SnippetStore().Folders[0].Snippets[^1];
        Check(reloaded.ImageFile == first && SnippetStore.ReadImage(reloaded)!.SequenceEqual(png), "immagine riletta");

        var backup = KlipskiBackup.From(s.FoldersForBackup(), new Settings()).Serialize();
        var text = Encoding.UTF8.GetString(backup);
        Check(text.Contains("\"imageData\": \"" + Convert.ToBase64String(png).Replace("+", "\\u002B")) || text.Contains(Convert.ToBase64String(png)), "immagine nel backup in base64, come JSONEncoder");
        Check(!text.Contains("imageFile"), "nel backup niente nomi di file");
        Check(s.Folders[0].Snippets[^1].ImageFile == first, "l'esportazione non tocca gli snippet");

        s.ReplaceAll(KlipskiBackup.Parse(backup)!.Snippets);
        var restored = s.Folders[0].Snippets[^1];
        Check(restored.ImageFile != null && restored.ImageFile != first && restored.ImageData == null, "ripristinata con un nome nuovo");
        Check(SnippetStore.ReadImage(restored)!.SequenceEqual(png), "stessa immagine dopo il ripristino");
        Check(Directory.GetFiles(AppPaths.SnippetImagesDirectory).Length == 1, "il file di prima è stato tolto");

        s.ReplaceAll(new List<SnippetFolder> { new() { Name = "X", Snippets = { new Snippet { Title = "a", ImageFile = "../snippets.json" }, new Snippet { Title = "b", ImageData = new byte[] { 1 } } } } });
        Check(s.Folders[0].Snippets.All(x => x.ImageFile == null), "un backup non indica file né porta dati che non sono immagini");
        Check(Directory.GetFiles(AppPaths.SnippetImagesDirectory).Length == 0, "immagini non più usate cancellate");
    }

    private static void ClipyImport()
    {
        var xml = Encoding.UTF8.GetBytes("""
            <?xml version="1.0" encoding="UTF-8"?>
            <folders>
              <folder><title> Mails </title><snippets>
                <snippet><title>Firma</title><content>Ciao,
            Martin &amp; co</content></snippet>
                <snippet><title>Vuoto</title><content></content></snippet>
              </snippets></folder>
              <folder><title></title><snippets/></folder>
            </folders>
            """);
        var folders = ClipyImporter.Parse(xml)!;
        Check(folders.Count == 2, "2 cartelle");
        Check(folders[0].Name == "Mails" && folders[0].Snippets.Count == 2, "nome senza spazi e 2 snippet");
        Check(folders[0].Snippets[0].Content == "Ciao,\nMartin & co", "contenuto multiriga con entità");
        Check(folders[1].Name == Loc.L("Importata") && folders[1].Snippets.Count == 0, "cartella senza titolo");
        Check(ClipyImporter.Parse(Encoding.UTF8.GetBytes("non è xml")) == null, "file non XML → null");

        var store = new SnippetStore();
        var before = store.Folders.Count;
        store.ImportFolders(folders);
        Check(new SnippetStore().Folders.Count == before + 2, "cartelle aggiunte in coda e salvate");
    }

    private static void SnippetsMigration()
    {
        File.WriteAllText(AppPaths.File("snippets.json"), """[{"title":"A","content":"uno"},{"title":"B","content":"due"}]""");
        var s = new SnippetStore();
        Check(s.Folders.Count == 1 && s.Folders[0].Name == "Generale" && s.Folders[0].Snippets.Count == 2, "lista piatta → cartella Generale");
    }

    private static void SettingsRoundTrip()
    {
        var s = Settings.Load();
        Check(s.TextLimit == 50 && s.ImageLimit == 10 && s.AutoPaste && s.HotKey == HotKeyCombo.Default && s.Language == null,
              "default come AppDelegate.init (50, 10, incolla automatico, Ctrl+Shift+V)");
        s.TextLimit = 25;
        s.ImageLimit = 5;
        s.AutoPaste = false;
        s.HotKey = new HotKeyCombo(Native.MOD_ALT | Native.MOD_WIN, 0x4B);
        s.Language = "ja";
        s.Save();
        var r = Settings.Load();
        Check(r.TextLimit == 25 && r.ImageLimit == 5 && !r.AutoPaste && r.HotKey == s.HotKey && r.Language == "ja", "valori riletti");
        File.WriteAllText(AppPaths.File("settings.json"), "{ rotto");
        Check(Settings.Load().TextLimit == 50, "file malformato → default");
    }

    // MARK: - Backup

    private static void BackupExport()
    {
        var settings = new Settings();
        var folders = new List<SnippetFolder> { new() { Name = "Esempi", Snippets = { new Snippet { Title = "Email", Content = "a@b.it" } } } };
        using var doc = JsonDocument.Parse(KlipskiBackup.From(folders, settings).Serialize());
        var r = doc.RootElement;
        Check(r.EnumerateObject().Select(p => p.Name).OrderBy(n => n).SequenceEqual(new[] { "autoPaste", "hotKeyCode", "hotKeyModifiers", "imageLimit", "snippetPreview", "snippets", "textLimit", "textPageSize" }),
              "esattamente i campi di KlipskiBackup");
        Check(r.GetProperty("hotKeyCode").GetInt32() == 9 && r.GetProperty("hotKeyModifiers").GetInt32() == 768, "Ctrl+Shift+V → ⌘⇧V (9, cmdKey|shiftKey)");
        Check(r.GetProperty("textLimit").GetInt32() == 50 && r.GetProperty("imageLimit").GetInt32() == 10 && r.GetProperty("autoPaste").GetBoolean(), "limiti e incolla automatico");
        Check(r.GetProperty("snippets")[0].GetProperty("snippets")[0].GetProperty("content").GetString() == "a@b.it", "snippet");
    }

    private static void BackupFromMac()
    {
        // Come lo scrive JSONEncoder(.prettyPrinted) su Mac: spazi prima dei due punti e "/" con escape.
        var mac = """
            {
              "autoPaste" : false,
              "hotKeyCode" : 40,
              "hotKeyModifiers" : 2304,
              "imageLimit" : 20,
              "snippets" : [
                {
                  "name" : "Lavoro",
                  "snippets" : [
                    {
                      "content" : "https:\/\/klipski.martin-trajkovski.it",
                      "title" : "Sito"
                    }
                  ]
                }
              ],
              "textLimit" : 100
            }
            """;
        var backup = KlipskiBackup.Parse(Encoding.UTF8.GetBytes(mac));
        Check(backup != null, "backup del Mac accettato");
        if (backup == null) return;
        Check(backup.TextLimit == 100 && backup.ImageLimit == 20 && !backup.AutoPaste, "limiti e incolla automatico");
        Check(backup.Snippets[0].Name == "Lavoro" && backup.Snippets[0].Snippets[0].Content == "https://klipski.martin-trajkovski.it", "snippet con / senza escape");
        Check(backup.WindowsHotKey() == new HotKeyCombo(Native.MOD_CONTROL | Native.MOD_ALT, 'K'), "⌘⌥K → Ctrl+Alt+K");
    }

    private static void BackupInvalid()
    {
        Check(KlipskiBackup.Parse(Encoding.UTF8.GetBytes("""{"snippets":[],"textLimit":50,"imageLimit":10,"autoPaste":true,"hotKeyCode":9}""")) == null, "campo mancante → non valido (come JSONDecoder)");
        Check(KlipskiBackup.Parse(Encoding.UTF8.GetBytes("non json")) == null, "testo qualsiasi → non valido");
        Check(KlipskiBackup.Parse(Encoding.UTF8.GetBytes("[]")) == null, "array → non valido");
        var unknownKey = KlipskiBackup.Parse(Encoding.UTF8.GetBytes("""{"snippets":[],"textLimit":50,"imageLimit":10,"autoPaste":true,"hotKeyCode":64,"hotKeyModifiers":256}"""));
        Check(unknownKey != null && unknownKey.WindowsHotKey() == null, "tasto senza equivalente → scorciatoia attuale invariata");
    }

    private static void BackupHotKeys()
    {
        var combos = new[]
        {
            HotKeyCombo.Default,
            new HotKeyCombo(Native.MOD_WIN | Native.MOD_ALT, 0x74),      // Win+Alt+F5
            new HotKeyCombo(Native.MOD_CONTROL, 0xBF),                   // Ctrl+/
            new HotKeyCombo(Native.MOD_SHIFT | Native.MOD_ALT, 0x26),    // Shift+Alt+↑
        };
        foreach (var combo in combos)
        {
            var settings = new Settings { HotKey = combo };
            var back = KlipskiBackup.Parse(KlipskiBackup.From(new List<SnippetFolder>(), settings).Serialize());
            Check(back?.WindowsHotKey() == combo, $"andata e ritorno di {combo.Modifiers:X}+{combo.Vk:X}");
        }
    }

    // MARK: - Paginazione, scorciatoie cartella

    private static void PagingPages()
    {
        Check(HistoryPaging.Pages(0, 20).Count == 0, "nessun testo → nessuna pagina");
        Check(HistoryPaging.Pages(45, 20).SequenceEqual(new[] { (0, 20), (20, 40), (40, 45) }), "45 testi → 3 pagine, l'ultima parziale");
        Check(HistoryPaging.Pages(40, 20).SequenceEqual(new[] { (0, 20), (20, 40) }), "40 testi → 2 pagine piene");
        Check(HistoryPaging.Pages(5, 20).SequenceEqual(new[] { (0, 5) }), "5 testi → una pagina");
        Check(HistoryPaging.Pages(10, 0).Count == 0, "pagina 0 → non paginato");
    }

    private static void PagingFilter()
    {
        var texts = Enumerable.Range(0, 45).Select(i => new ClipItem { Kind = ClipKind.Text, Text = $"t{i}" }).ToList();
        var page = HistoryPaging.Filter(texts, "", (20, 40));
        Check(page.Count == 20 && page[0].Text == "t20" && page[^1].Text == "t39", "pagina (20,40) senza query");
        var found = HistoryPaging.Filter(texts, " T4 ", (0, 20));
        Check(found.Select(i => i.Text).SequenceEqual(new[] { "t4", "t40", "t41", "t42", "t43", "t44" }), "la query cerca in tutti i testi, senza maiuscole e con trim");
        Check(HistoryPaging.Filter(texts, "zzz", (0, 20)).Count == 0, "nessun risultato");
        Check(HistoryPaging.Filter(texts, "", null).Count == 45, "senza pagina → tutto");
        texts.Add(new ClipItem { Kind = ClipKind.Text, Text = null });
        Check(HistoryPaging.Filter(texts, "t4", null).Count == 6, "testo nullo: la ricerca non lancia");
    }

    private static void SettingsNewDefaults()
    {
        var s = Settings.Load();
        Check(s.TextPageSize == 20 && s.AutoUpdate, "default: 20 testi per pagina, aggiornamento automatico");
        s.TextPageSize = 0;
        s.AutoUpdate = false;
        s.Save();
        var r = Settings.Load();
        Check(r.TextPageSize == 0 && !r.AutoUpdate, "valori riletti");
        File.WriteAllText(AppPaths.File("settings.json"), """{"textPageSize":-3}""");
        Check(Settings.Load().TextPageSize == 0, "valore negativo → 0");
    }

    private static void FolderHotKeys()
    {
        File.WriteAllText(AppPaths.File("snippets.json"), """[{"name":"Mail","snippets":[],"hotKeyCode":46,"hotKeyModifiers":768},{"name":"Altro","snippets":[]}]""");
        var s = new SnippetStore();
        Check(s.Folders[0].WindowsHotKey == new HotKeyCombo(Native.MOD_CONTROL | Native.MOD_SHIFT, 'M'), "⌘⇧M del Mac → Ctrl+Shift+M");
        Check(s.Folders[1].WindowsHotKey == null, "cartella senza scorciatoia");
        s.Save();
        var json = File.ReadAllText(AppPaths.File("snippets.json"));
        Check(json.Split("hotKeyCode").Length == 2, "il campo è omesso se null (una sola occorrenza)");

        var changes = 0;
        s.OnChange = () => changes++;
        s.SetFolderHotKey(1, new HotKeyCombo(Native.MOD_CONTROL | Native.MOD_ALT, '1'));
        Check(changes == 1, "OnChange chiamato");
        using (var doc = JsonDocument.Parse(File.ReadAllBytes(AppPaths.File("snippets.json"))))
        {
            var f = doc.RootElement[1];
            Check(f.GetProperty("hotKeyCode").GetInt32() == 18 && f.GetProperty("hotKeyModifiers").GetInt32() == (256 | 2048), "Ctrl+Alt+1 → 18, ⌘⌥");
        }
        Check(new SnippetStore().Folders[1].WindowsHotKey == new HotKeyCombo(Native.MOD_CONTROL | Native.MOD_ALT, '1'), "riletta");
        s.SetFolderHotKey(1, null);
        Check(File.ReadAllText(AppPaths.File("snippets.json")).Split("hotKeyCode").Length == 2, "scorciatoia rimossa dal file (resta solo quella di Mail)");
        Check(s.Folders[1].HotKeyCode == null && s.Folders[1].HotKeyModifiers == null && changes == 2, "campi a null e OnChange richiamato");
        s.SetFolderHotKey(1, new HotKeyCombo(Native.MOD_CONTROL, 0xE5));
        Check(s.Folders[1].HotKeyCode == null, "combinazione non mappabile → null");
    }

    private static void PagingTitles()
    {
        Check(HistoryPaging.Title(0, 41, 20) == "1\u201320" && HistoryPaging.Title(40, 41, 20) == "41\u201341", "prima della rimozione");
        Check(HistoryPaging.Title(20, 40, 20) == "21\u201340" && HistoryPaging.Title(40, 40, 20) == null, "l'ultima pagina vuota sparisce");
        Check(HistoryPaging.Title(80, 99, 20) == "81\u201399", "ultima pagina parziale");
        var texts = Enumerable.Range(1, 41).Select(i => new ClipItem { Id = Guid.NewGuid(), Text = $"t{i}" }).ToList();
        texts.RemoveAt(1);
        var page = HistoryPaging.Filter(texts, "", (0, 20));
        Check(page.Count == 20 && page[1].Text == "t3" && page[19].Text == "t21", "la pagina si riempie dalla successiva");
    }

    private static void ReorderKeepsSelection()
    {
        for (var from = 0; from < 5; from++)
            for (var to = 0; to < 5; to++)
            {
                var list = new List<int> { 0, 1, 2, 3, 4 };
                list.RemoveAt(from);
                list.Insert(to, from);
                for (var i = 0; i < 5; i++) Check(list[Reorder.Moved(i, from, to)] == i, $"{i} dopo {from}→{to}");
            }
    }

    private static void SnippetPreviewSetting()
    {
        Check(Settings.Load().SnippetPreview == 2, "subito di default");
        new Settings { SnippetPreview = 1 }.Save();
        Check(Settings.Load().SnippetPreview == 1, "salvata");
        var backup = KlipskiBackup.Parse(KlipskiBackup.From(new List<SnippetFolder>(), Settings.Load()).Serialize());
        Check(backup?.SnippetPreview == 1, "nel backup");
    }

    private static void BackupPageSize()
    {
        using var doc = JsonDocument.Parse(KlipskiBackup.From(new List<SnippetFolder>(), new Settings { TextPageSize = 30 }).Serialize());
        Check(doc.RootElement.GetProperty("textPageSize").GetInt32() == 30, "textPageSize esportato");
        var mac = KlipskiBackup.Parse(Encoding.UTF8.GetBytes("""{"snippets":[],"textLimit":50,"imageLimit":10,"autoPaste":true,"hotKeyCode":9,"hotKeyModifiers":768}"""));
        Check(mac != null && mac.TextPageSize == null, "backup del Mac senza textPageSize accettato");
    }

    private static byte[] ReleaseJson(string tag, bool windows = true, string zipUrl = "https://github.com/GeneralKoski/Klipski/releases/download/v1.2.1/k.zip") => Encoding.UTF8.GetBytes(
        "{\"tag_name\":\"" + tag + "\",\"assets\":[{\"name\":\"Klipski_1.2.1.dmg\",\"browser_download_url\":\"https://example.com/k.dmg\"}"
        + (windows ? ",{\"name\":\"Klipski_1.2.1_windows_x64.zip\",\"browser_download_url\":\"" + zipUrl + "\"}" : "") + "]}");

    private static void WhatsNewReleases()
    {
        var json = Encoding.UTF8.GetBytes("""
            [
              { "version": "1.3.0", "items": [ { "it": "tre", "en": "three" } ] },
              { "version": "1.2.6", "items": [ { "os": "mac", "it": "solo mac", "en": "mac only" } ] },
              { "version": "1.2.5", "items": [ { "it": "cinque", "en": "five" }, { "os": "windows", "it": "win", "en": "win" } ] },
              { "version": "1.2.4", "items": [ { "it": "quattro", "en": "four" } ] },
              { "version": "1.0.0", "items": [ { "os": "mac", "it": "prima del client Windows", "en": "before Windows" } ] }
            ]
            """);
        string Show(List<WhatsNew.Release> releases) => string.Join(" ", releases.Select(r => $"{r.Version}:{string.Join(",", r.Items)}"));
        Check(Show(WhatsNew.Parse(json, new Version(1, 2, 4), new Version(1, 3, 0), "it", "M")) == "1.3.0:tre 1.2.6:M 1.2.5:cinque,win",
              "dalla 1.2.4 alla 1.3.0 anche le versioni saltate, senza le voci solo Mac");
        Check(Show(WhatsNew.Parse(json, new Version(1, 2, 5), new Version(1, 2, 6), "it", "M")) == "1.2.6:M", "una versione solo Mac lo dice");
        Check(Show(WhatsNew.Parse(json, new Version(1, 3, 0), new Version(1, 3, 0), "it", "M")) == "", "nessuna novità senza aggiornamento");
        Check(Show(WhatsNew.Parse(json, null, new Version(1, 2, 5), "ja", "M")) == "1.2.5:five,win 1.2.4:four",
              "tutte fino a quella installata, in inglese se manca la lingua, niente prima del client Windows");
        using var stream = new MemoryStream();
        typeof(WhatsNew).Assembly.GetManifestResourceStream("changelog.json")!.CopyTo(stream);
        var real = WhatsNew.Parse(stream.ToArray(), null, new Version(99, 0), "ar", "M");
        Check(real.Count > 0 && real.All(r => r.Items.Count > 0), "changelog.json vero leggibile");
    }

    private static void ReleasePick()
    {
        var found = Updater.PickRelease(ReleaseJson("v1.2.1"), new Version(1, 2, 0));
        Check(found != null && found.Version == new Version(1, 2, 1) && found.Zip.AbsoluteUri == "https://github.com/GeneralKoski/Klipski/releases/download/v1.2.1/k.zip", "trovata la 1.2.1 con lo zip Windows");
        Check(Updater.PickRelease(ReleaseJson("1.2.1"), new Version(1, 2, 0)) != null, "tag senza v");
        Check(Updater.PickRelease(ReleaseJson("v1.2.1"), new Version(1, 2, 1)) == null, "stessa versione: niente");
        Check(Updater.PickRelease(ReleaseJson("v1.2.1", windows: false), new Version(1, 2, 0)) == null, "senza asset Windows: niente");
        Check(Updater.PickRelease(ReleaseJson("latest"), new Version(1, 2, 0)) == null, "tag non numerico: niente");
        Check(Updater.PickRelease(ReleaseJson("v1.2.1", zipUrl: "https://example.com/k.zip"), new Version(1, 2, 0)) == null, "host non GitHub: niente");
        Check(Updater.PickRelease(ReleaseJson("v1.2.1", zipUrl: "http://github.com/GeneralKoski/Klipski/k.zip"), new Version(1, 2, 0)) == null, "http invece di https: niente");
        Check(Updater.PickRelease(ReleaseJson("1.10.0"), new Version(1, 9, 0)) != null, "1.10.0 > 1.9.0 (confronto numerico)");
    }

    private static void UpdaterSwap()
    {
        var dir = AppPaths.SupportDirectory;
        var exe = Path.Combine(dir, "Klipski.exe");
        var fresh = Path.Combine(dir, "new.exe");
        File.WriteAllText(exe, "old");
        File.WriteAllText(fresh, "new");
        Updater.Swap(exe, fresh);
        Check(File.ReadAllText(exe) == "new" && File.ReadAllText(exe + ".old") == "old", "exe nuovo e .old col vecchio");
        Check(!File.Exists(exe + ".new"), "nessun .new dopo la sostituzione");

        File.WriteAllText(exe, "second");
        Updater.Swap(exe, fresh);
        Check(File.ReadAllText(exe) == "new" && File.ReadAllText(exe + ".old") == "second", "funziona con un .old preesistente");

        Updater.CleanupOld(exe);
        Check(!File.Exists(exe + ".old"), "CleanupOld cancella .old");
        Updater.CleanupOld(exe);

        File.WriteAllText(exe, "old");
        var threw = false;
        try { Updater.Swap(exe, Path.Combine(dir, "missing.exe")); } catch { threw = true; }
        Check(threw && File.ReadAllText(exe) == "old", "newExe inesistente: eccezione e exe intatto");
        Check(!File.Exists(exe + ".new") && !File.Exists(exe + ".old"), "nessun .new né .old dopo il fallimento");
    }
}
