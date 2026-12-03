using System.Xml;
using System.Xml.Linq;

namespace Klipski;

/// Snippet dall'XML esportato da Clipy (Snippets → Export Snippets…), come ClipyImporter.swift:
/// <folders><folder><title/><snippets><snippet><title/><content/></snippet></snippets></folder></folders>
static class ClipyImporter
{
    /// null se il file non è XML valido.
    public static List<SnippetFolder>? Parse(byte[] data)
    {
        XDocument doc;
        try
        {
            using var stream = new MemoryStream(data);
            doc = XDocument.Load(stream, LoadOptions.PreserveWhitespace);
        }
        catch (XmlException)
        {
            return null;
        }
        return doc.Descendants("folder").Select(folder =>
        {
            var name = (folder.Element("title")?.Value ?? "").Trim();
            return new SnippetFolder
            {
                Name = name.Length == 0 ? Loc.L("Importata") : name,
                Snippets = folder.Descendants("snippet").Select(snippet => new Snippet
                {
                    Title = snippet.Element("title")?.Value ?? "",
                    Content = snippet.Element("content")?.Value ?? ""
                }).ToList()
            };
        }).ToList();
    }
}
