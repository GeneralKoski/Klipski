import AppKit

/// Cosa mostra il pulsante "Controlla ora" delle Impostazioni.
enum UpdateStatus {
    case idle, checking, installing
}

/// Aggiornamenti dalle release GitHub: controlla l'ultima versione, scarica il DMG, verifica che sia
/// firmato dal team Dieffetech, sostituisce l'app e la riavvia. Stessa firma = il permesso Accessibilità resta.
@MainActor
final class Updater {
    struct Update {
        let version: String
        let dmg: URL
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }

    private static let latestRelease = URL(string: "https://api.github.com/repos/GeneralKoski/Klipski/releases/latest")!
    private static let teamRequirement = "anchor apple generic and certificate leaf[subject.OU] = \"GRWGWQY5N5\""

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private(set) var available: Update?
    private(set) var isInstalling = false {
        didSet { onInstallingChange?() }
    }
    var onInstallingChange: (() -> Void)?
    /// Chiamato quando un controllo in background trova una versione nuova.
    var onUpdateFound: ((Update) -> Void)?
    private var timer: Timer?

    func start() {
        Task { await backgroundCheck() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.backgroundCheck() }
        }
    }

    private func backgroundCheck() async {
        guard !isInstalling, let update = try? await check() else { return }
        onUpdateFound?(update)
    }

    func check() async throws -> Update? {
        // GitHub permette di tenere in cache la risposta per 60 secondi: qui serve sempre quella aggiornata.
        var request = URLRequest(url: Self.latestRelease, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: request)
        let release = try JSONDecoder().decode(Release.self, from: data)
        let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
        if let dmg = release.assets.first(where: { $0.name.hasSuffix(".dmg") }),
           version.compare(Self.currentVersion, options: .numeric) == .orderedDescending {
            available = Update(version: version, dmg: dmg.browser_download_url)
        } else {
            available = nil
        }
        return available
    }

    func install(_ update: Update) async throws {
        // Un secondo clic mentre si installa farebbe due scambi insieme, con copie e dischi montati lasciati in giro.
        guard !isInstalling else { return }
        let target = URL(fileURLWithPath: Bundle.main.bundlePath)
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw Failure(errorDescription: L("Non ho i permessi per sostituire l'app."))
        }
        isInstalling = true
        defer { isInstalling = false }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("KlipskiUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let (downloaded, _) = try await URLSession.shared.download(from: update.dmg)
        let dmg = work.appendingPathComponent("Klipski.dmg")
        try FileManager.default.moveItem(at: downloaded, to: dmg)

        let mount = work.appendingPathComponent("mnt")
        let newApp = work.appendingPathComponent("Klipski.app")
        try await Self.run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-mountpoint", mount.path])
        let copied: Void? = try? await Self.run("/usr/bin/ditto", [mount.appendingPathComponent("Klipski.app").path, newApp.path])
        _ = try? await Self.run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
        guard copied != nil,
              (try? await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + Self.teamRequirement, newApp.path])) != nil else {
            throw Failure(errorDescription: L("Il file scaricato non è valido."))
        }

        // Lo scambio lo fa la shell dopo che Klipski è uscita; se qualcosa va storto rimette la versione vecchia.
        let script = """
        while kill -0 "$3" 2>/dev/null; do sleep 0.2; done
        if mv "$1" "$1.old"; then
          if mv "$2" "$1"; then rm -rf "$1.old"; else mv "$1.old" "$1"; fi
        fi
        rm -rf "$4"
        open "$1"
        """
        let swap = Process()
        swap.executableURL = URL(fileURLWithPath: "/bin/sh")
        swap.arguments = ["-c", script, "sh", target.path, newApp.path, String(ProcessInfo.processInfo.processIdentifier), work.path]
        try swap.run()
        NSApp.terminate(nil)
    }

    private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: Failure(errorDescription: "\(tool) \(finished.terminationStatus)"))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
