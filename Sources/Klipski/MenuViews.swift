import AppKit

/// Evidenzia programmaticamente una voce di menu (usa l'API privata highlightItem:, con guardia).
@MainActor
enum MenuHighlighter {
    static func highlightFirstResult(in menu: NSMenu) {
        guard menu.items.count > 1 else { return }
        highlight(menu.items[1], in: menu) // item 0 = campo di ricerca
    }

    static func highlight(_ item: NSMenuItem, in menu: NSMenu) {
        guard item.isEnabled else { return }
        let selector = NSSelectorFromString("highlightItem:")
        guard menu.responds(to: selector) else { return }
        menu.perform(selector, with: item)
    }
}

/// Campo di ricerca da inserire come vista di una voce di menu.
///
/// Il first responder se lo prende solo quando il sottomenu viene davvero evidenziato,
/// cioè quando ci si è entrati. Aprendosi, la finestra del sottomenu lo darebbe al campo
/// già solo passando sul genitore: da lì in poi le frecce finiscono nel field editor e il
/// menu principale, che è ancora quello navigato, smette di rispondere.
@MainActor
final class MenuSearchField: NSView, NSSearchFieldDelegate {
    private let field = NSSearchField()
    var onChange: ((String) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let h: CGFloat = 24
        field.frame = NSRect(x: 8, y: (frameRect.height - h) / 2, width: frameRect.width - 16, height: h)
        field.autoresizingMask = [.width]
        field.delegate = self
        field.placeholderString = L("Cerca…")
        field.controlSize = .regular
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.refusesFirstResponder = true
        addSubview(field)
    }

    required init?(coder: NSCoder) { fatalError() }

    func noteHighlight(_ item: NSMenuItem?) {
        guard item != nil else {
            field.refusesFirstResponder = true
            return
        }
        guard let window, field.currentEditor() == nil else { return }
        field.refusesFirstResponder = false
        window.makeFirstResponder(field)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        field.refusesFirstResponder = true
    }

    func controlTextDidChange(_ obj: Notification) {
        onChange?(field.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        // Su/giù il menu li gestisce da sé anche mentre il campo ha il first responder,
        // la freccia sinistra no: qui la rilanciamo dopo aver mollato il fuoco, così con
        // una sola pressione si torna al menu padre.
        guard commandSelector == #selector(NSResponder.moveLeft(_:)), field.stringValue.isEmpty else {
            return false
        }
        let win = window
        field.refusesFirstResponder = true
        win?.makeFirstResponder(nil)
        DispatchQueue.main.async {
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: win?.windowNumber ?? 0, context: nil,
                                            characters: "", charactersIgnoringModifiers: "",
                                            isARepeat: false, keyCode: 123) {
                NSApp.postEvent(event, atStart: true)
            }
        }
        return true
    }
}

/// Delegate del sottomenu Testi: gira i cambi di evidenziazione al campo di ricerca,
/// che li usa per sapere quando è il momento di prendere il first responder.
@MainActor
final class TextMenuDelegate: NSObject, NSMenuDelegate {
    // Ogni pagina ha il suo campo di ricerca come prima voce.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        (menu.items.first?.view as? MenuSearchField)?.noteHighlight(item)
    }
}

/// Delegate del sottomenu Immagini: mostra un'anteprima ingrandita dell'immagine
/// evidenziata (sia col mouse sia con le frecce), accanto al cursore.
@MainActor
final class ImageMenuHighlightDelegate: NSObject, NSMenuDelegate {
    private var previewWindow: NSWindow?

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        if let url = item?.representedObject as? URL {
            showPreview(url)
        } else {
            hidePreview()
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        hidePreview()
    }

    private func showPreview(_ url: URL) {
        hidePreview()
        guard let image = NSImage(contentsOf: url) else { return }

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 800)

        // Si adatta allo schermo: usa fino al 90% del lato più corto dell'area
        // visibile, così l'anteprima resta sempre contenuta in entrambe le dimensioni.
        let inset: CGFloat = 8
        let maxSide = min(vf.width, vf.height) * 0.90
        let s = image.size
        // Permette anche l'ingrandimento (fino a 3x) per le immagini piccole.
        let scale = min(maxSide / max(s.width, 1), maxSide / max(s.height, 1), 3)
        let imgSize = NSSize(width: max(s.width * scale, 1), height: max(s.height * scale, 1))
        let winSize = NSSize(width: imgSize.width + inset * 2, height: imgSize.height + inset * 2)

        let container = NSView(frame: NSRect(origin: .zero, size: winSize))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        container.layer?.cornerRadius = 8
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.separatorColor.cgColor

        let imageView = NSImageView(frame: NSRect(x: inset, y: inset, width: imgSize.width, height: imgSize.height))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.minificationFilter = .trilinear
        imageView.layer?.magnificationFilter = .trilinear
        container.addSubview(imageView)

        let originX = vf.midX - winSize.width / 2
        let originY = vf.midY - winSize.height / 2

        let win = NSWindow(contentRect: NSRect(x: originX, y: originY, width: winSize.width, height: winSize.height),
                           styleMask: .borderless, backing: .buffered, defer: false)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.ignoresMouseEvents = true
        win.level = .popUpMenu
        win.contentView = container
        win.orderFront(nil)
        previewWindow = win
    }

    private func hidePreview() {
        previewWindow?.orderOut(nil)
        previewWindow = nil
    }
}

/// Giro infinito su/giù nel menu principale.
///
/// Durante il tracking NSMenu non passa i tasti né agli event monitor né al first
/// responder, quindi le frecce si leggono con un event tap di sessione (serve il
/// permesso Accessibilità, lo stesso dell'auto-incolla), attivo solo a menu aperto.
@MainActor
final class MenuArrowWrapper {
    private let menu: NSMenu
    private var tap: CFMachPort?
    /// Scorciatoie a menu aperto: restituisce true se ha gestito il tasto (che allora non va oltre).
    var onShortcut: ((Int, CGEventFlags) -> Bool)?
    private var active = false

    init(menu: NSMenu) {
        self.menu = menu
    }

    func start() {
        active = true
        if tap == nil {
            createTap()
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    func stop() {
        active = false
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    private func createTap() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let wrapper = Unmanaged<MenuArrowWrapper>.fromOpaque(userInfo).takeUnretainedValue()
            let consumed = MainActor.assumeIsolated { wrapper.handle(type: type, event: event) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        tap = port
    }

    private func handle(type: CGEventType, event: CGEvent) -> Bool {
        // Il tap va riacceso solo a menu aperto: riacceso a menu chiuso si mangerebbe la scorciatoia.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if active, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard active, type == .keyDown else { return false }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        // La scorciatoia a menu aperto lo chiude (toggle) invece di finire in coda e riaprirlo dopo.
        if onShortcut?(Int(keyCode), event.flags) == true {
            return true
        }
        guard keyCode == 125 || keyCode == 126 else { return false } // giù, su

        let selectable = menu.items.filter { !$0.isSeparatorItem && $0.isEnabled && !$0.isHidden }
        guard let first = selectable.first, let last = selectable.last,
              let current = menu.highlightedItem else { return false }
        // Se si sta navigando un sottomenu le frecce sono sue.
        if current.submenu?.highlightedItem != nil { return false }

        let target: NSMenuItem
        if keyCode == 125, current === last {
            target = first
        } else if keyCode == 126, current === first {
            target = last
        } else {
            return false
        }
        let selector = NSSelectorFromString("highlightItem:")
        guard menu.responds(to: selector) else { return false }
        menu.perform(selector, with: target)
        return true
    }
}
