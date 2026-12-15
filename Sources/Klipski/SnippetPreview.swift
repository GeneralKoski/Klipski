import AppKit

/// Delegate dei sottomenu delle cartelle: accanto allo snippet evidenziato (mouse o frecce) mostra l'inizio del testo.
@MainActor
final class SnippetMenuDelegate: NSObject, NSMenuDelegate {
    /// Testo dello snippet di una voce.
    var content: ((NSMenuItem) -> String?)?
    /// Secondi prima di mostrarlo, nil = mai.
    var delay: (() -> TimeInterval?)?

    private static let maxWidth: CGFloat = 340
    private static let maxLines = 14
    private var panel: NSPanel?
    private var timer: Timer?
    private var pendingItem: NSMenuItem?

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        hide()
        guard let item, let delay = delay?(),
              let text = content?(item)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        // Anche "subito" passa dal timer: quando arriva questa chiamata la voce non è ancora sullo schermo.
        pendingItem = item
        let timer = Timer(timeInterval: max(delay, 0.01), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let item = self.pendingItem else { return }
                self.show(text, beside: item)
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

    private func show(_ text: String, beside item: NSMenuItem) {
        let row = item.accessibilityFrame()
        guard row.width > 0 else { return }

        let label = NSTextField(wrappingLabelWithString: String(text.prefix(2000)))
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = Self.maxLines
        label.cell?.truncatesLastVisibleLine = true
        label.preferredMaxLayoutWidth = Self.maxWidth
        let inset: CGFloat = 10
        let fitting = label.sizeThatFits(NSSize(width: Self.maxWidth, height: .greatestFiniteMagnitude))
        let size = NSSize(width: ceil(min(fitting.width, Self.maxWidth)) + inset * 2, height: ceil(fitting.height) + inset * 2)
        label.frame = NSRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .menu
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 8
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        background.layer?.borderColor = NSColor.separatorColor.cgColor
        background.addSubview(label)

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
