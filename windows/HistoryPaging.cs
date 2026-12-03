namespace Klipski;

/// Pagine di testi del menu (1.1.9): "1-20", "21-40"... e ricerca su tutto lo storico.
static class HistoryPaging
{
    public static List<(int Start, int End)> Pages(int count, int pageSize)
    {
        var pages = new List<(int, int)>();
        if (pageSize <= 0) return pages;
        for (var start = 0; start < count; start += pageSize) pages.Add((start, Math.Min(start + pageSize, count)));
        return pages;
    }

    public static List<ClipItem> Filter(IReadOnlyList<ClipItem> texts, string query, (int Start, int End)? page)
    {
        query = query.Trim();
        if (query.Length > 0)
            return texts.Where(i => (i.Text ?? "").Contains(query, StringComparison.CurrentCultureIgnoreCase)).ToList();
        return page is { } p ? texts.Skip(p.Start).Take(p.End - p.Start).ToList() : texts.ToList();
    }
}
