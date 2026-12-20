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
        return Parse(reader.ToArray(), after, Updater.CurrentVersion, Loc.Code);
    }

    public static List<Release> Parse(byte[] json, Version? after, Version current, string language)
    {
        var result = new List<Release>();
        using var document = JsonDocument.Parse(json);
        foreach (var entry in document.RootElement.EnumerateArray())
        {
            var version = Version.Parse(entry.GetProperty("version").GetString()!);
            if (version > current || (after != null && version <= after)) continue;
            var items = new List<string>();
            foreach (var item in entry.GetProperty("items").EnumerateArray())
            {
                if ((item.TryGetProperty("os", out var os) ? os.GetString() : "windows") != "windows") continue;
                if ((item.TryGetProperty(language, out var text) || item.TryGetProperty("en", out text)) && text.GetString() is { } value)
                    items.Add(value);
            }
            if (items.Count > 0) result.Add(new Release(version, items));
        }
        return result;
    }
}
