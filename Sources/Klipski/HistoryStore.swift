import AppKit
import ImageIO

struct ClipItem: Codable, Identifiable {
    enum Kind: String, Codable { case text, image }

    let id: UUID
    let kind: Kind
    var text: String?
    var imageFile: String?
    var hash: Int
    let createdAt: Date
    var concealed: Bool?
}

struct ThumbnailData: @unchecked Sendable {
    let image: CGImage
    let size: NSSize
}

@MainActor
final class HistoryStore {
    private(set) var items: [ClipItem] = []
    var textLimit: Int
    var imageLimit: Int

    var textItems: [ClipItem] { items.filter { $0.kind == .text } }
    var imageItems: [ClipItem] { items.filter { $0.kind == .image } }

    private let baseURL: URL
    private let imagesURL: URL
    private let fileURL: URL
    private var thumbnails: [String: NSImage] = [:]

    init(textLimit: Int, imageLimit: Int) {
        self.textLimit = textLimit
        self.imageLimit = imageLimit
        self.baseURL = AppPaths.supportDirectory
        self.imagesURL = baseURL.appendingPathComponent("images", isDirectory: true)
        self.fileURL = baseURL.appendingPathComponent("history.json")
        AppPaths.ensureDirectory(baseURL)
        AppPaths.ensureDirectory(imagesURL)
        load()
        prefetchThumbnails()
    }

    // MARK: - Add

    func addText(_ text: String, concealed: Bool = false) {
        let trimmed = text
        guard !trimmed.isEmpty else { return }
        let h = HistoryStore.stableHash(Array(trimmed.utf8))
        items.removeAll { $0.kind == .text && $0.hash == h && $0.text == trimmed }
        let item = ClipItem(id: UUID(), kind: .text, text: trimmed, imageFile: nil,
                            hash: h, createdAt: Date(), concealed: concealed)
        items.insert(item, at: 0)
        trim()
        save()
    }

    func addImage(_ data: Data) {
        let h = HistoryStore.stableHash(data)
        if let existing = items.first(where: { $0.kind == .image && $0.hash == h }) {
            // già presente: spostalo in cima aggiornando il timestamp
            items.removeAll { $0.id == existing.id }
            let refreshed = ClipItem(id: existing.id, kind: .image, text: nil,
                                     imageFile: existing.imageFile, hash: existing.hash, createdAt: Date())
            items.insert(refreshed, at: 0)
            save()
            return
        }
        let filename = "\(UUID().uuidString).png"
        let url = imagesURL.appendingPathComponent(filename)
        do {
            try data.write(to: url)
        } catch {
            NSLog("Klipski: impossibile salvare immagine: \(error)")
            return
        }
        if let thumb = HistoryStore.makeThumbnail(source: CGImageSourceCreateWithData(data as CFData, nil)) {
            thumbnails[filename] = NSImage(cgImage: thumb.image, size: thumb.size)
        }
        items.insert(ClipItem(id: UUID(), kind: .image, text: nil, imageFile: filename, hash: h, createdAt: Date()), at: 0)
        trim()
        save()
    }

    // MARK: - Access

    func updateLimits(textLimit: Int, imageLimit: Int) {
        self.textLimit = max(textLimit, 1)
        self.imageLimit = max(imageLimit, 1)
        trim()
        save()
    }

    func imageURL(for item: ClipItem) -> URL? {
        guard let file = item.imageFile else { return nil }
        return imagesURL.appendingPathComponent(file)
    }

    func thumbnail(for item: ClipItem) -> NSImage? {
        guard let file = item.imageFile else { return nil }
        if let cached = thumbnails[file] { return cached }
        guard let url = imageURL(for: item),
              let thumb = HistoryStore.makeThumbnail(source: CGImageSourceCreateWithURL(url as CFURL, nil)) else { return nil }
        let image = NSImage(cgImage: thumb.image, size: thumb.size)
        thumbnails[file] = image
        return image
    }

    private func prefetchThumbnails() {
        let jobs = items.compactMap { item in imageURL(for: item).flatMap { url in item.imageFile.map { ($0, url) } } }
        guard !jobs.isEmpty else { return }
        Task.detached(priority: .utility) {
            var result: [(String, ThumbnailData)] = []
            for (file, url) in jobs {
                if let thumb = HistoryStore.makeThumbnail(source: CGImageSourceCreateWithURL(url as CFURL, nil)) {
                    result.append((file, thumb))
                }
            }
            await self.storeThumbnails(result)
        }
    }

    private func storeThumbnails(_ list: [(String, ThumbnailData)]) {
        for (file, thumb) in list where thumbnails[file] == nil {
            thumbnails[file] = NSImage(cgImage: thumb.image, size: thumb.size)
        }
    }

    nonisolated private static func makeThumbnail(source: CGImageSource?, maxPoints: CGFloat = 48) -> ThumbnailData? {
        guard let source,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let ph = props[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        let maxPixel = min(maxPoints * 2, max(pw, ph))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let factor: CGFloat = max(pw, ph) > maxPoints * 2 ? 0.5 : 1
        return ThumbnailData(image: cg, size: NSSize(width: CGFloat(cg.width) * factor, height: CGFloat(cg.height) * factor))
    }

    func remove(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        if let file = item.imageFile, let url = imageURL(for: item) {
            thumbnails[file] = nil
            try? FileManager.default.removeItem(at: url)
        }
        save()
    }

    func clear() {
        thumbnails.removeAll()
        for item in items where item.kind == .image {
            if let url = imageURL(for: item) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        items.removeAll()
        save()
    }

    // MARK: - Private

    private func trim() {
        var textCount = 0
        var imageCount = 0
        var kept: [ClipItem] = []
        for item in items {
            switch item.kind {
            case .text:
                if textCount < textLimit {
                    kept.append(item)
                    textCount += 1
                }
            case .image:
                if imageCount < imageLimit {
                    kept.append(item)
                    imageCount += 1
                } else if let url = imageURL(for: item) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        items = kept
        let files = Set(kept.compactMap(\.imageFile))
        thumbnails = thumbnails.filter { files.contains($0.key) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) {
            items = decoded
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: fileURL)
        } catch {
            NSLog("Klipski: impossibile salvare history.json: \(error)")
        }
    }

    static func stableHash<S: Sequence>(_ bytes: S) -> Int where S.Element == UInt8 {
        var h = 5381
        for b in bytes { h = (h &* 33) ^ Int(b) }
        return h
    }
}
