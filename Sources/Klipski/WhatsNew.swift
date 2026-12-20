import AppKit

/// Novità di ogni versione, lette da Resources/changelog.json (lo stesso file del client Windows).
@MainActor
enum WhatsNew {
    struct Release {
        let version: String
        let items: [String]
    }

    private struct Entry: Decodable {
        let version: String
        let items: [[String: String]]
    }

    /// Versioni successive a `version` (tutte se nil) fino a quella installata, dalla più recente.
    /// Una versione uscita solo per Windows compare con una riga che lo dice.
    static func releases(after version: String?) -> [Release] {
        guard let url = Bundle.main.url(forResource: "changelog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let mine = entries.map { entry in entry.items.filter { ($0["os"] ?? "mac") == "mac" }.compactMap { $0[language] ?? $0["en"] } }
        guard let oldest = mine.lastIndex(where: { !$0.isEmpty }) else { return [] }
        return entries.indices.compactMap { index in
            let entry = entries[index]
            guard index <= oldest,
                  entry.version.compare(Updater.currentVersion, options: .numeric) != .orderedDescending,
                  version.map({ entry.version.compare($0, options: .numeric) == .orderedDescending }) ?? true else { return nil }
            return Release(version: entry.version, items: mine[index].isEmpty ? [L("Modifiche solo per Windows")] : mine[index])
        }
    }
}

/// Finestra "Novità di Klipski": dopo un aggiornamento, o da Impostazioni › Generale.
@MainActor
final class WhatsNewWindowController: NSWindowController {
    private static let textWidth: CGFloat = 424
    private let scroll = NSScrollView()
    private let fade = FadeView()
    private var scrollObserver: NSObjectProtocol?

    init(releases: [WhatsNew.Release]) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = L("Novità di Klipski")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildUI(releases)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI(_ releases: [WhatsNew.Release]) {
        guard let content = window?.contentView else { return }
        let notes = Self.notes(releases)
        let height = ceil(notes.boundingRect(with: NSSize(width: Self.textWidth, height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 4
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: Self.textWidth, height: height))
        text.autoresizingMask = [.width]
        text.isHorizontallyResizable = false
        text.textContainer?.widthTracksTextView = true
        text.isEditable = false
        text.isSelectable = false
        text.drawsBackground = false
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        text.textStorage?.setAttributedString(notes)
        scroll.documentView = text
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false

        let ok = NSButton(title: L("OK"), target: self, action: #selector(finish))
        ok.bezelStyle = .rounded
        ok.controlSize = .large
        ok.keyEquivalent = "\r"

        let stack = NSStackView(views: [Self.title(L("Novità di Klipski")), scroll, ok])
        stack.orientation = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        fade.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(fade)
        NSLayoutConstraint.activate([
            fade.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            fade.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            fade.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            fade.heightAnchor.constraint(equalToConstant: 36),
            scroll.widthAnchor.constraint(equalToConstant: Self.textWidth),
            scroll.heightAnchor.constraint(equalToConstant: min(height, 380)),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 36),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])
        window?.setContentSize(content.fittingSize)
        fade.isHidden = height <= 380
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateFade() }
        }
    }

    /// L'ombra in fondo dice che c'è altro sotto: sparisce arrivati in fondo.
    private func updateFade() {
        guard let document = scroll.documentView else { return }
        fade.isHidden = scroll.contentView.bounds.maxY >= document.frame.height - 1
    }

    static func notes(_ releases: [WhatsNew.Release]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let bullet = NSMutableParagraphStyle()
        bullet.headIndent = 14
        bullet.paragraphSpacing = 6
        bullet.tabStops = [NSTextTab(textAlignment: .natural, location: 14)]
        for (index, release) in releases.enumerated() {
            let heading = NSMutableParagraphStyle()
            heading.paragraphSpacingBefore = index == 0 ? 0 : 12
            heading.paragraphSpacing = 6
            result.append(NSAttributedString(string: L("Versione %@", release.version) + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor, .paragraphStyle: heading
            ]))
            for item in release.items {
                result.append(NSAttributedString(string: "•\t" + item + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: bullet
                ]))
            }
        }
        if result.string.hasSuffix("\n") { result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1)) }
        return result
    }

    @objc private func finish() {
        close()
    }
}

private final class FadeView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: .windowBackgroundColor, ending: NSColor.windowBackgroundColor.withAlphaComponent(0))?.draw(in: bounds, angle: 90)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
