import AppKit

struct Snippet: Codable {
    var title: String
    var content: String
    /// Snippet immagine: il PNG sta in snippet-images e content resta vuoto.
    var imageFile: String?
    /// Solo nei backup, dove l'immagine viaggia dentro al JSON.
    var imageData: Data?
}

struct SnippetFolder: Codable {
    var name: String
    var snippets: [Snippet]
    var hotKeyCode: UInt32?
    var hotKeyModifiers: UInt32?
}

@MainActor
final class SnippetStore {
    private(set) var folders: [SnippetFolder] = []
    let fileURL: URL
    private let imagesURL: URL
    private var thumbnails: [String: NSImage] = [:]
    var onChange: (() -> Void)?

    init() {
        let base = AppPaths.supportDirectory
        AppPaths.ensureDirectory(base)
        self.fileURL = base.appendingPathComponent("snippets.json")
        self.imagesURL = base.appendingPathComponent("snippet-images", isDirectory: true)
        load()
    }

    // MARK: - Mutazioni

    func addFolder(name: String) {
        folders.append(SnippetFolder(name: name, snippets: []))
        save()
    }

    func importFolders(_ newFolders: [SnippetFolder]) {
        folders.append(contentsOf: newFolders)
        save()
    }

    /// Cartelle di un backup: le immagini tornano file, con un nome nuovo.
    func replaceAll(_ newFolders: [SnippetFolder]) {
        let old = folders.flatMap(\.snippets)
        folders = newFolders.map { folder in
            var folder = folder
            folder.snippets = folder.snippets.map { snippet in
                var snippet = snippet
                snippet.imageFile = snippet.imageData.flatMap { NSImage(data: $0) == nil ? nil : storeImage($0) }
                snippet.imageData = nil
                return snippet
            }
            return folder
        }
        save()
        deleteImages(of: old)
    }

    /// Cartelle da scrivere in un backup, con le immagini dentro.
    func foldersForBackup() -> [SnippetFolder] {
        folders.map { folder in
            var folder = folder
            folder.snippets = folder.snippets.map { snippet in
                var snippet = snippet
                snippet.imageData = imageURL(for: snippet).flatMap { try? Data(contentsOf: $0) }
                snippet.imageFile = nil
                return snippet
            }
            return folder
        }
    }

    func deleteFolder(at index: Int) {
        guard folders.indices.contains(index) else { return }
        let removed = folders.remove(at: index)
        save()
        deleteImages(of: removed.snippets)
    }

    func setFolderHotKey(at index: Int, keyCode: UInt32?, modifiers: UInt32?) {
        guard folders.indices.contains(index) else { return }
        folders[index].hotKeyCode = keyCode
        folders[index].hotKeyModifiers = modifiers
        save()
    }

    func renameFolder(at index: Int, to name: String) {
        guard folders.indices.contains(index) else { return }
        folders[index].name = name
        save()
    }

    func updateSnippet(folderIndex: Int, snippetIndex: Int, title: String, content: String) {
        guard folders.indices.contains(folderIndex),
              folders[folderIndex].snippets.indices.contains(snippetIndex) else { return }
        folders[folderIndex].snippets[snippetIndex].title = title
        folders[folderIndex].snippets[snippetIndex].content = content
        save()
    }

    func addSnippet(folderIndex: Int, title: String, content: String) {
        guard folders.indices.contains(folderIndex) else { return }
        folders[folderIndex].snippets.append(Snippet(title: title, content: content))
        save()
    }

    @discardableResult
    func addImageSnippet(folderIndex: Int, title: String, png: Data) -> Bool {
        guard folders.indices.contains(folderIndex), let file = storeImage(png) else { return false }
        folders[folderIndex].snippets.append(Snippet(title: title, content: "", imageFile: file))
        save()
        return true
    }

    /// Trasforma uno snippet vuoto in uno snippet immagine.
    @discardableResult
    func setImage(folderIndex: Int, snippetIndex: Int, title: String, png: Data) -> Bool {
        guard folders.indices.contains(folderIndex),
              folders[folderIndex].snippets.indices.contains(snippetIndex), let file = storeImage(png) else { return false }
        folders[folderIndex].snippets[snippetIndex] = Snippet(title: title, content: "", imageFile: file)
        save()
        return true
    }

    func moveFolder(from source: Int, to destination: Int) {
        guard folders.indices.contains(source), folders.indices.contains(destination),
              source != destination else { return }
        let folder = folders.remove(at: source)
        folders.insert(folder, at: destination)
        save()
    }

    func moveSnippet(folderIndex: Int, from source: Int, to destination: Int) {
        guard folders.indices.contains(folderIndex) else { return }
        var list = folders[folderIndex].snippets
        guard list.indices.contains(source), list.indices.contains(destination),
              source != destination else { return }
        let snippet = list.remove(at: source)
        list.insert(snippet, at: destination)
        folders[folderIndex].snippets = list
        save()
    }

    func deleteSnippet(folderIndex: Int, snippetIndex: Int) {
        guard folders.indices.contains(folderIndex),
              folders[folderIndex].snippets.indices.contains(snippetIndex) else { return }
        let removed = folders[folderIndex].snippets.remove(at: snippetIndex)
        save()
        deleteImages(of: [removed])
    }

    // MARK: - Immagini

    func imageURL(for snippet: Snippet) -> URL? {
        snippet.imageFile.map { imagesURL.appendingPathComponent($0) }
    }

    func thumbnail(for snippet: Snippet) -> NSImage? {
        guard let file = snippet.imageFile, let url = imageURL(for: snippet) else { return nil }
        if let cached = thumbnails[file] { return cached }
        guard let thumb = HistoryStore.makeThumbnail(source: CGImageSourceCreateWithURL(url as CFURL, nil), maxPoints: 28) else { return nil }
        let image = NSImage(cgImage: thumb.image, size: thumb.size)
        thumbnails[file] = image
        return image
    }

    private func storeImage(_ png: Data) -> String? {
        let file = "\(UUID().uuidString).png"
        do {
            AppPaths.ensureDirectory(imagesURL)
            try png.write(to: imagesURL.appendingPathComponent(file))
            return file
        } catch {
            NSLog("Klipski: impossibile salvare l'immagine dello snippet: \(error)")
            return nil
        }
    }

    private func deleteImages(of removed: [Snippet]) {
        for snippet in removed {
            guard let file = snippet.imageFile, let url = imageURL(for: snippet) else { continue }
            thumbnails[file] = nil
            try? FileManager.default.removeItem(at: url)
        }
    }

    @discardableResult
    func reload() -> Bool {
        load()
    }

    // MARK: - Persistenza

    /// Restituisce false se il file esiste ma non è decodificabile (JSON malformato).
    @discardableResult
    private func load() -> Bool {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            guard let data = try? Data(contentsOf: fileURL) else { return false }
            if let decoded = try? JSONDecoder().decode([SnippetFolder].self, from: data) {
                folders = decoded
                return true
            }
            // Migrazione dal vecchio formato (lista piatta di snippet).
            if let flat = try? JSONDecoder().decode([Snippet].self, from: data) {
                folders = [SnippetFolder(name: L("Generale"), snippets: flat)]
                save()
                return true
            }
            NSLog("Klipski: snippets.json non valido, modifiche ignorate.")
            return false
        }
        // Primo avvio: cartella di esempio.
        folders = [
            SnippetFolder(name: L("Esempi"), snippets: [
                Snippet(title: L("Email"), content: "mtrajkovski1@outlook.com"),
                Snippet(title: L("Saluto"), content: L("Buongiorno,\n\ngrazie per il messaggio.")),
                Snippet(title: L("Lorem"), content: "Lorem ipsum dolor sit amet, consectetur adipiscing elit.")
            ])
        ]
        save()
        return true
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(folders)
            try data.write(to: fileURL)
        } catch {
            NSLog("Klipski: impossibile salvare snippets.json: \(error)")
        }
        onChange?()
    }
}
