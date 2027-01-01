import AppKit

/// Delegate dei sottomenu delle cartelle: accanto allo snippet evidenziato (mouse o frecce) mostra l'inizio del testo o l'immagine.
@MainActor
final class SnippetMenuDelegate: NSObject, NSMenuDelegate {
    enum Content {
        case text(String)
        case image(URL)
    }

    /// Testo o immagine dello snippet di una voce, nil se non c'è nulla da mostrare.
    var content: ((NSMenuItem) -> Content?)?
    /// Secondi prima di mostrarlo, nil = mai.
    var delay: (() -> TimeInterval?)?

    private static let maxWidth: CGFloat = 340
    private static let maxLines = 14
    private var panel: NSPanel?
    private var timer: Timer?
    private var pendingItem: NSMenuItem?

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        hide()
        guard let item, let delay = delay?(), let content = content?(item) else { return }
        // Anche "subito" passa dal timer: quando arriva questa chiamata la voce non è ancora sullo schermo.
        pendingItem = item
        let timer = Timer(timeInterval: max(delay, 0.01), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let item = self.pendingItem else { return }
                self.show(content, beside: item)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func menuDidClose(_ menu: NSMenu) { hide() }

    private func hide() {
        timer?.invalidate()
        timer = nil
        pendingItem = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func textView(_ text: String) -> NSView {
        let label = NSTextField(wrappingLabelWithString: String(text.prefix(2000)))
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = Self.maxLines
        label.cell?.truncatesLastVisibleLine = true
        label.preferredMaxLayoutWidth = Self.maxWidth
        let fitting = label.sizeThatFits(NSSize(width: Self.maxWidth, height: .greatestFiniteMagnitude))
        label.frame.size = NSSize(width: ceil(min(fitting.width, Self.maxWidth)), height: ceil(fitting.height))
        return label
    }

    private func imageView(_ url: URL) -> NSView? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(Self.maxWidth / image.size.width, Self.maxWidth / image.size.height, 1)
        let view = NSImageView(image: image)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.frame.size = NSSize(width: max(ceil(image.size.width * scale), 1), height: max(ceil(image.size.height * scale), 1))
        return view
    }

    private func show(_ content: Content, beside item: NSMenuItem) {
        let row = item.accessibilityFrame()
        guard row.width > 0 else { return }

        let inner: NSView
        switch content {
        case .text(let text): inner = textView(text)
        case .image(let url):
            guard let view = imageView(url) else { return }
            inner = view
        }
        let inset: CGFloat = 10
        let size = NSSize(width: inner.frame.width + inset * 2, height: inner.frame.height + inset * 2)
        inner.frame.origin = NSPoint(x: inset, y: inset)

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 8
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        background.layer?.borderColor = NSColor.separatorColor.cgColor
        background.addSubview(inner)

        // A destra dei due menu se c'è posto, altrimenti a sinistra: mai sopra alle voci.
        let parentRow = item.menu?.supermenu?.highlightedItem?.accessibilityFrame() ?? row
        let menus = row.union(parentRow)
        let screen = NSScreen.screens.first { $0.frame.intersects(row) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        let gap: CGFloat = 12
        var x = menus.maxX + gap
        if x + size.width > area.maxX { x = menus.minX - gap - size.width }
        let y = min(max(row.maxY - size.height + 4, area.minY), area.maxY - size.height)

        let panel = NSPanel(contentRect: NSRect(x: max(x, area.minX), y: y, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .popUpMenu
        panel.contentView = background
        panel.orderFront(nil)
        self.panel = panel
    }
}
