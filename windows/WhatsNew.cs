using System.Reflection;
using System.Text.Json;

namespace Klipski;

/// Novità di ogni versione, dallo stesso Resources/changelog.json del Mac (WhatsNew.swift).
static class WhatsNew
{
    public record Release(Version Version, List<string> Items);

    /// Versioni successive a `after` (tutte se null) fino a quella installata, dalla più recente.
    public static List<Release> Releases(Version? after)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("changelog.json");
        if (stream == null) return new();
        using var reader = new MemoryStream();
        stream.CopyTo(reader);
        return Parse(reader.ToArray(), after, Updater.CurrentVersion, Loc.Code, Loc.L("Modifiche solo per Mac"));
    }

    /// Una versione uscita solo per Mac compare con la riga `macOnly`; quelle prima della prima versione Windows no.
    public static List<Release> Parse(byte[] json, Version? after, Version current, string language, string macOnly)
    {
        using var document = JsonDocument.Parse(json);
        var entries = document.RootElement.EnumerateArray().Select(entry =>
        {
            var items = new List<string>();
            foreach (var item in entry.GetProperty("items").EnumerateArray())
            {
                if ((item.TryGetProperty("os", out var os) ? os.GetString() : "windows") != "windows") continue;
                if ((item.TryGetProperty(language, out var text) || item.TryGetProperty("en", out text)) && text.GetString() is { } value)
                    items.Add(value);
            }
            return new Release(Version.Parse(entry.GetProperty("version").GetString()!), items);
        }).ToList();
        var oldest = entries.FindLastIndex(r => r.Items.Count > 0);
        return entries.Take(oldest + 1)
            .Where(r => r.Version <= current && (after == null || r.Version > after))
            .Select(r => r.Items.Count > 0 ? r : r with { Items = new List<string> { macOnly } })
            .ToList();
    }
}
