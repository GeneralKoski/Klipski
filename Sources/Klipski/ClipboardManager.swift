import AppKit

@MainActor
final class ClipboardManager {
    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?

    private let history: HistoryStore
    var onChange: (() -> Void)?

    init(history: HistoryStore) {
        self.history = history
        self.lastChangeCount = pasteboard.changeCount
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    /// Scrive negli appunti senza che il polling lo ri-catturi come nuovo elemento.
    func setText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        lastChangeCount = pasteboard.changeCount
    }

    func setImage(_ data: Data) {
        pasteboard.clearContents()
        pasteboard.declareTypes([.tiff, .png], owner: nil)
        if let image = NSImage(data: data), let tiff = image.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
        pasteboard.setData(data, forType: .png)
        lastChangeCount = pasteboard.changeCount
    }

    private func poll() {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        capture()
    }

    private func isConcealed() -> Bool {
        guard let types = pasteboard.types else { return false }
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        return types.contains(concealed) || types.contains(transient)
    }

    private func capture() {
        // 1. File immagine copiato dal Finder (es. screenshot sul Desktop):
        // sostituisce sempre il file negli appunti con l'immagine vera,
        // così copiare un'immagine = avere un'immagine (Cmd+V incolla la foto, non il nome).
        if let data = imageDataFromFileURL() {
            history.addImage(data)
            setImage(data)
            onChange?()
            return
        }
        // 2. Testo (sempre solo testo semplice).
        if let str = pasteboard.string(forType: .string),
           !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            history.addText(str, concealed: isConcealed())
            onChange?()
            return
        }
        // 3. Immagine grezza negli appunti (es. Cmd+Ctrl+Shift+4, copia da Anteprima).
        if let data = Self.imageData(in: pasteboard) {
            history.addImage(data)
            onChange?()
        }
    }

    /// Immagine da incollare in uno snippet: un file immagine o un'immagine copiata, nil se negli appunti c'è del testo.
    static func imageToPaste() -> Data? {
        let pasteboard = NSPasteboard.general
        if let url = imageFileURL(in: pasteboard) { return png(ofFile: url) }
        guard pasteboard.string(forType: .string) == nil else { return nil }
        return imageData(in: pasteboard)
    }

    static func png(ofFile url: URL) -> Data? {
        guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    private static func imageFileURL(in pasteboard: NSPasteboard) -> URL? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingContentsConformToTypes: ["public.image"]
        ]
        return (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL])?.first
    }

    private func imageDataFromFileURL() -> Data? {
        guard let url = Self.imageFileURL(in: pasteboard), let fileData = try? Data(contentsOf: url) else { return nil }
        return Self.png(ofFile: url) ?? fileData
    }

    private static func imageData(in pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) {
            return png
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff) {
            return rep.representation(using: .png, properties: [:])
        }
        return nil
    }
}
