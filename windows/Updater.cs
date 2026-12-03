using System.Diagnostics;
using System.IO.Compression;
using System.Net.Http;
using System.Reflection;
using System.Text.Json;

namespace Klipski;

/// Aggiornamenti dalle release GitHub: controlla l'ultima versione, scarica lo zip, sostituisce l'exe e riavvia.
sealed class Updater(Action onRestart)
{
    public record UpdateInfo(Version Version, Uri Zip);

    private static readonly Uri LatestRelease = new("https://api.github.com/repos/GeneralKoski/Klipski/releases/latest");
    private static readonly HttpClient Http = CreateClient();

    private static HttpClient CreateClient()
    {
        var client = new HttpClient();
        client.DefaultRequestHeaders.UserAgent.ParseAdd("Klipski");
        // GitHub permette di tenere in cache la risposta per 60 secondi: qui serve sempre quella aggiornata.
        client.DefaultRequestHeaders.CacheControl = new() { NoCache = true };
        return client;
    }

    public static Version CurrentVersion
    {
        get
        {
            var assembly = typeof(Updater).Assembly;
            var text = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+')[0];
            return Version.TryParse(text, out var version) ? version : assembly.GetName().Version ?? new Version(0, 0);
        }
    }

    public UpdateInfo? Available { get; private set; }
    public bool IsInstalling { get; private set; }
    public Action<UpdateInfo>? OnUpdateFound { get; set; }
    private Timer? timer;

    public void Start() =>
        timer = new Timer(_ => _ = BackgroundCheck(), null, TimeSpan.Zero, TimeSpan.FromHours(6));

    private async Task BackgroundCheck()
    {
        if (IsInstalling) return;
        try
        {
            if (await CheckAsync() is { } update) OnUpdateFound?.Invoke(update);
        }
        catch { }
    }

    public static UpdateInfo? PickRelease(byte[] releaseJson, Version current)
    {
        using var doc = JsonDocument.Parse(releaseJson);
        var tag = doc.RootElement.GetProperty("tag_name").GetString() ?? "";
        if (!Version.TryParse(tag.TrimStart('v'), out var version) || version <= current) return null;
        foreach (var asset in doc.RootElement.GetProperty("assets").EnumerateArray())
        {
            if (asset.GetProperty("name").GetString()?.EndsWith("_windows_x64.zip") == true)
                return new UpdateInfo(version, new Uri(asset.GetProperty("browser_download_url").GetString()!));
        }
        return null;
    }

    public async Task<UpdateInfo?> CheckAsync()
    {
        Available = PickRelease(await Http.GetByteArrayAsync(LatestRelease), CurrentVersion);
        return Available;
    }

    public async Task InstallAsync(UpdateInfo update)
    {
        IsInstalling = true;
        var work = Path.Combine(Path.GetTempPath(), "Klipski-update-" + Guid.NewGuid().ToString("N"));
        try
        {
            Directory.CreateDirectory(work);
            var zip = Path.Combine(work, "Klipski.zip");
            await using (var download = await Http.GetStreamAsync(update.Zip))
            await using (var file = File.Create(zip))
                await download.CopyToAsync(file);
            ZipFile.ExtractToDirectory(zip, Path.Combine(work, "new"));

            var installed = Environment.ProcessPath!;
            Swap(installed, Path.Combine(work, "new", "Klipski.exe"));
            Process.Start(new ProcessStartInfo(installed, "--updated") { UseShellExecute = false });
        }
        catch
        {
            IsInstalling = false;
            throw;
        }
        finally
        {
            try { Directory.Delete(work, recursive: true); } catch { }
        }
        onRestart();
    }

    /// Un exe in esecuzione si può rinominare ma non sovrascrivere: il vecchio diventa .old (cancellato al riavvio).
    public static void Swap(string installedExe, string newExe)
    {
        var old = installedExe + ".old";
        File.Delete(old);
        File.Move(installedExe, old);
        try
        {
            File.Copy(newExe, installedExe);
        }
        catch
        {
            File.Move(old, installedExe, overwrite: true);
            throw;
        }
    }

    public static void CleanupOld(string installedExe)
    {
        try { File.Delete(installedExe + ".old"); } catch { }
    }
}
