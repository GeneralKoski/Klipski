import AppKit
import Carbon

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()

    private let history: HistoryStore
    private let snippets = SnippetStore()
    private let clipboard: ClipboardManager
    private var hotKey: HotKeyManager!
    private var settingsController: SettingsWindowController?
    private var welcomeController: WelcomeWindowController?
    private var whatsNewController: WhatsNewWindowController?
    private let isFirstLaunch: Bool
    private let imageMenuDelegate = ImageMenuHighlightDelegate()
    private let textMenuDelegate = TextMenuDelegate()
    private let snippetMenuDelegate = SnippetMenuDelegate()
    /// Sottomenu di testi del menu aperto: uno per pagina, oppure uno solo con start nil.
    private struct TextPage {
        let item: NSMenuItem
        let start: Int?
        let search: MenuSearchField
    }
    private var textPages: [TextPage] = []
    private lazy var arrowWrapper = MenuArrowWrapper(menu: menu)
    private let updater = Updater()
    private var isCheckingUpdates = false {
        didSet { settingsController?.refreshUpdateStatus() }
    }
    private var menuIsOpen = false
    private var menuClosedAt = Date.distantPast
    private var folderHotKeys: [HotKeyManager] = []
    private static let folderTagBase = 1000

    /// Cosa evidenziare quando il menu si apre da una scorciatoia.
    private enum OpenTarget {
        case first
        case folder(Int)
    }
    private var openTarget: OpenTarget?

    private let defaults = UserDefaults.standard
    private let autoPasteKey = "autoPaste"
    private let openAtCaretKey = "openAtCaret"
    private let textLimitKey = "textLimit"
    private let imageLimitKey = "imageLimit"
    private let hotKeyCodeKey = "hotKeyCode"
    private let hotKeyModifiersKey = "hotKeyModifiers"
    private let languageOverrideKey = "languageOverride"
    private let whatsNewKey = "whatsNewVersion"
    private let textPageSizeKey = "textPageSize"
    private let autoUpdateKey = "autoUpdate"
    private let snippetPreviewKey = "snippetPreview"

    private var autoPaste: Bool {
        get { defaults.bool(forKey: autoPasteKey) }
        set { defaults.set(newValue, forKey: autoPasteKey) }
    }

    private var openAtCaret: Bool {
        get { defaults.bool(forKey: openAtCaretKey) }
        set { defaults.set(newValue, forKey: openAtCaretKey) }
    }

    override init() {
        isFirstLaunch = defaults.object(forKey: textLimitKey) == nil
        if defaults.object(forKey: textLimitKey) == nil {
            defaults.set(50, forKey: textLimitKey)
        }
        if defaults.object(forKey: imageLimitKey) == nil {
            defaults.set(10, forKey: imageLimitKey)
        }
        if defaults.object(forKey: textPageSizeKey) == nil {
            defaults.set(20, forKey: textPageSizeKey)
        }
        if defaults.object(forKey: snippetPreviewKey) == nil {
            defaults.set(SnippetPreviewMode.immediate.rawValue, forKey: snippetPreviewKey)
        }
        if defaults.object(forKey: autoUpdateKey) == nil {
            defaults.set(true, forKey: autoUpdateKey)
        }
        if defaults.object(forKey: autoPasteKey) == nil {
            defaults.set(true, forKey: autoPasteKey)
        }
        if defaults.object(forKey: hotKeyCodeKey) == nil {
            defaults.set(9, forKey: hotKeyCodeKey) // V
        }
        if defaults.object(forKey: hotKeyModifiersKey) == nil {
            defaults.set(Int(cmdKey | shiftKey), forKey: hotKeyModifiersKey)
        }
        let textLimit = max(defaults.integer(forKey: textLimitKey), 1)
        let imageLimit = max(defaults.integer(forKey: imageLimitKey), 1)
        self.history = HistoryStore(textLimit: textLimit, imageLimit: imageLimit)
        self.clipboard = ClipboardManager(history: history)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = AppDelegate.statusBarIcon()
        }
        menu.delegate = self
        statusItem.menu = menu

        clipboard.onChange = { [weak self] in self?.flashCapture() }
        clipboard.start()

        let code = UInt32(defaults.integer(forKey: hotKeyCodeKey))
        let mods = UInt32(defaults.integer(forKey: hotKeyModifiersKey))
        hotKey = HotKeyManager(keyCode: code, modifiers: mods) { [weak self] in
            self?.showMenu()
        }
        hotKey.register()
        // A menu aperto la scorciatoia principale lo chiude, quella di una cartella salta a quella cartella.
        arrowWrapper.onShortcut = { [weak self] keyCode, flags in
            guard let self else { return false }
            let mods = Self.carbonModifiers(flags)
            if keyCode == self.defaults.integer(forKey: self.hotKeyCodeKey),
               mods == self.defaults.integer(forKey: self.hotKeyModifiersKey) {
                self.menu.cancelTracking()
                return true
            }
            guard let index = self.snippets.folders.firstIndex(where: { folder in
                guard let code = folder.hotKeyCode, let folderMods = folder.hotKeyModifiers else { return false }
                return keyCode == Int(code) && mods == Int(folderMods)
            }) else { return false }
            self.openFolder(at: index)
            return true
        }

        arrowWrapper.onRemove = { [weak self] forwardDelete, isRepeat in
            self?.removeHighlightedItem(forwardDelete: forwardDelete, isRepeat: isRepeat) ?? false
        }

        arrowWrapper.onPreview = { [weak self] isRepeat in
            guard let self, let submenu = self.menu.highlightedItem?.submenu,
                  submenu.delegate === self.imageMenuDelegate, let item = submenu.highlightedItem else { return false }
            if !isRepeat { self.imageMenuDelegate.togglePreview(of: item) }
            return true
        }
        snippetMenuDelegate.content = { [weak self] item in
            guard let self, let snippet = self.snippet(of: item) else { return nil }
            if let url = self.snippets.imageURL(for: snippet) { return .image(url) }
            let text = snippet.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .text(text)
        }
        snippetMenuDelegate.delay = { [weak self] in self?.snippetPreview.delay }

        snippets.onChange = { [weak self] in self?.registerFolderHotKeys() }
        registerFolderHotKeys()
        updater.onInstallingChange = { [weak self] in self?.settingsController?.refreshUpdateStatus() }
        updater.onUpdateFound = { [weak self] update in self?.installInBackground(update) }
        updater.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                guard self?.openAtCaret == true else { return }
                Paster.enableAccessibility(of: app)
            }
        }

        // Auto-incolla attivo di default: registra l'app tra le app Accessibilità
        // (mostra il prompt di sistema se il permesso non è ancora stato concesso).
        // Al primo avvio lo chiede la finestra di benvenuto, che spiega a cosa serve.
        if isFirstLaunch {
            let welcome = WelcomeWindowController(host: self)
            welcomeController = welcome
            NSApp.activate(ignoringOtherApps: true)
            welcome.showWindow(nil)
        } else if autoPaste {
            Paster.ensureAccessibility(prompt: true)
        }

        // Chi arriva da una versione senza questa chiave aveva la 1.2.4 o una precedente.
        let seen = defaults.string(forKey: whatsNewKey) ?? "1.2.4"
        defaults.set(Updater.currentVersion, forKey: whatsNewKey)
        if !isFirstLaunch { showWhatsNew(WhatsNew.releases(after: seen)) }
    }

    private func showWhatsNew(_ releases: [WhatsNew.Release]) {
        guard !releases.isEmpty else { return }
        whatsNewController?.close()
        let controller = WhatsNewWindowController(releases: releases)
        whatsNewController = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
    }

    /// Icona "K" nitida e template (si adatta a barra chiara/scura).
    private static func statusBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let font = NSFont.systemFont(ofSize: 15, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black,
                .paragraphStyle: style
            ]
            let letter = "K" as NSString
            let textSize = letter.size(withAttributes: attrs)
            let point = NSPoint(x: 0, y: (rect.height - textSize.height) / 2)
            letter.draw(in: NSRect(x: point.x, y: point.y, width: rect.width, height: textSize.height),
                        withAttributes: attrs)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Lampo discreto dell'icona nella barra di stato alla cattura di un nuovo elemento.
    private func flashCapture() {
        guard let button = statusItem.button else { return }
        button.image = AppDelegate.statusBarIconFilled()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.statusItem.button?.image = AppDelegate.statusBarIcon()
        }
    }

    /// Variante piena (non-template) usata per il lampo di conferma.
    private static func statusBarIconFilled() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            NSColor.white.setFill()
            circle.fill()
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: NSColor.black,
                .paragraphStyle: style
            ]
            let letter = "K" as NSString
            let textSize = letter.size(withAttributes: attrs)
            let point = NSPoint(x: 0, y: (rect.height - textSize.height) / 2)
            letter.draw(in: NSRect(x: point.x, y: point.y, width: rect.width, height: textSize.height),
                        withAttributes: attrs)
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Menu

    private func showMenu(_ target: OpenTarget = .first) {
        if menuIsOpen {
            menu.cancelTracking()
            return
        }
        // Le pressioni arrivate mentre il menu era aperto non devono riaprirlo appena si chiude.
        guard Date().timeIntervalSince(menuClosedAt) > 0.3 else { return }
        openTarget = target
        guard openAtCaret else {
            statusItem.button?.performClick(nil)
            return
        }
        menu.popUp(positioning: nil, at: Paster.caretLocation() ?? NSEvent.mouseLocation, in: nil)
    }

    /// Una scorciatoia per ogni cartella che ne ha una: apre solo quella cartella.
    private func registerFolderHotKeys() {
        folderHotKeys.forEach { $0.unregister() }
        folderHotKeys = snippets.folders.enumerated().compactMap { index, folder in
            guard let code = folder.hotKeyCode, let mods = folder.hotKeyModifiers else { return nil }
            let manager = HotKeyManager(id: UInt32(100 + index), keyCode: code, modifiers: mods) { [weak self] in
                self?.showFolderMenu(index)
            }
            manager.register()
            return manager
        }
    }

    /// Apre il menu completo con la cartella già aperta e il primo snippet evidenziato.
    private func showFolderMenu(_ index: Int) {
        guard snippets.folders.indices.contains(index) else { return }
        showMenu(.folder(index))
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        arrowWrapper.start()
        guard let target = openTarget else { return }
        openTarget = nil
        // Dalla scorciatoia la prima voce (Testi) parte evidenziata: freccia destra entra subito nello storico.
        // Dalla scorciatoia di una cartella si evidenzia la cartella e la freccia destra simulata la apre.
        RunLoop.main.perform(inModes: [.eventTracking]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch target {
                case .first:
                    if let first = self.menu.items.first {
                        MenuHighlighter.highlight(first, in: self.menu)
                    }
                case .folder(let index):
                    self.openFolder(at: index)
                }
            }
        }
    }

    /// Evidenzia la cartella nel menu aperto e la apre con una freccia destra simulata.
    private func openFolder(at index: Int) {
        guard let item = menu.item(withTag: Self.folderTagBase + index) else { return }
        MenuHighlighter.highlight(item, in: menu)
        Paster.pressKey(124)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        menuClosedAt = Date()
        openTarget = nil
        arrowWrapper.stop()
    }

    private static func carbonModifiers(_ flags: CGEventFlags) -> Int {
        var result = 0
        if flags.contains(.maskCommand) { result |= cmdKey }
        if flags.contains(.maskShift) { result |= shiftKey }
        if flags.contains(.maskAlternate) { result |= optionKey }
        if flags.contains(.maskControl) { result |= controlKey }
        return result
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        addTextMenus(to: menu)
        menu.addItem(makeImageMenu())

        menu.addItem(.separator())
        addSnippetFolders(to: menu)
        menu.addItem(.separator())

        // Selettore volutamente neutro (non "settings"/"preferences") per evitare
        // l'icona automatica che macOS Tahoe assegna alle voci riconosciute come Impostazioni.
        let prefsItem = NSMenuItem(title: L("Impostazioni…"), action: #selector(openCustomizer), keyEquivalent: "v")
        prefsItem.target = self
        menu.addItem(prefsItem)

        // Il controllo manuale sta nelle Impostazioni: nel menu compare solo quando c'è una versione nuova.
        if updater.isInstalling || updater.available != nil {
            let title = updater.available.map { L("Aggiorna alla versione %@", $0.version) } ?? L("Aggiornamento in corso…")
            let updateItem = NSMenuItem(title: title, action: updater.isInstalling ? nil : #selector(updateNow), keyEquivalent: "")
            updateItem.target = self
            menu.addItem(updateItem)
        }

        let quitItem = NSMenuItem(title: L("Esci"), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        showFolderShortcuts(in: menu)
    }

    /// Le voci con sottomenu non mostrano il keyEquivalent (al suo posto c'è la freccia): la scorciatoia della
    /// cartella va nel titolo, in grigio, allineata a destra dopo la voce più larga, accanto alla colonna di ⌘V e ⌘Q.
    private func showFolderShortcuts(in menu: NSMenu) {
        let font = NSFont.menuFont(ofSize: 0)
        let widest = menu.items.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: widest + 40)]
        for (index, folder) in snippets.folders.enumerated() {
            guard let code = folder.hotKeyCode, let mods = folder.hotKeyModifiers,
                  let item = menu.item(withTag: Self.folderTagBase + index) else { continue }
            let title = NSMutableAttributedString(string: folder.name + "\t",
                                                  attributes: [.font: font, .paragraphStyle: style])
            title.append(NSAttributedString(string: HotKeyFormatter.string(keyCode: code, modifiers: mods),
                                            attributes: [.font: font, .paragraphStyle: style,
                                                         .foregroundColor: NSColor.secondaryLabelColor]))
            item.attributedTitle = title
        }
    }

    /// Con la paginazione le pagine ("1–20", "21–40"...) stanno direttamente nel menu al posto di "Testi (N)".
    private func addTextMenus(to menu: NSMenu) {
        textPages = []
        let count = history.textItems.count
        guard textPageSize > 0, count > 0 else {
            menu.addItem(makeTextMenu(start: nil))
            return
        }
        for start in stride(from: 0, to: count, by: textPageSize) {
            menu.addItem(makeTextMenu(start: start))
        }
    }

    private func textMenuTitle(start: Int?) -> String {
        let count = history.textItems.count
        guard let start, count > 0 else { return L("Testi (%d)", count) }
        return "\(start + 1)–\(min(start + textPageSize, count))"
    }

    private func makeTextMenu(start: Int?) -> NSMenuItem {
        let parent = NSMenuItem(title: textMenuTitle(start: start), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.delegate = textMenuDelegate

        let searchItem = NSMenuItem()
        let searchView = MenuSearchField(frame: NSRect(x: 0, y: 0, width: 260, height: 36))
        searchView.onChange = { [weak self, weak submenu] query in
            guard let self, let submenu else { return }
            self.populateTextMenu(submenu, query: query, start: start, highlightFirst: true)
        }
        searchItem.view = searchView
        submenu.addItem(searchItem)

        populateTextMenu(submenu, query: "", start: start, highlightFirst: false)
        parent.submenu = submenu
        textPages.append(TextPage(item: parent, start: start, search: searchView))
        return parent
    }

    /// Riempie il sottomenu sotto il campo di ricerca (item 0): senza ricerca i testi della pagina
    /// (o tutti), con la ricerca i risultati di tutto lo storico.
    /// `highlightFirst` solo mentre si digita: all'apertura automatica del sottomenu
    /// evidenziare il primo risultato darebbe due selezioni colorate insieme.
    private func populateTextMenu(_ submenu: NSMenu, query: String, start: Int?, highlightFirst: Bool) {
        while submenu.items.count > 1 {
            submenu.removeItem(at: 1)
        }
        let entries = history.textItems
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered: [ClipItem]
        if !q.isEmpty {
            filtered = entries.filter { ($0.text ?? "").lowercased().contains(q) }
        } else if let start {
            filtered = Array(entries.dropFirst(start).prefix(textPageSize))
        } else {
            filtered = entries
        }

        if filtered.isEmpty {
            let empty = NSMenuItem(title: q.isEmpty ? L("Vuoto") : L("Nessun risultato"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for item in filtered {
                submenu.addItem(makeHistoryItem(item))
            }
            addHint(L("%@ rimuove la voce evidenziata", "⌘⌫"), to: submenu)
            if highlightFirst {
                MenuHighlighter.highlightFirstResult(in: submenu)
            }
        }
    }

    private func makeImageMenu() -> NSMenuItem {
        let entries = history.items.enumerated().filter { $0.element.kind == .image }
        let parent = NSMenuItem(title: L("Immagini (%d)", entries.count), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.delegate = imageMenuDelegate
        if entries.isEmpty {
            let empty = NSMenuItem(title: L("Vuoto"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for (_, item) in entries {
                guard let url = history.imageURL(for: item), let thumb = history.thumbnail(for: item) else { continue }
                let menuItem = NSMenuItem(title: L("Immagine"), action: #selector(selectHistoryItem(_:)), keyEquivalent: "")
                menuItem.attributedTitle = Self.titleWithTimestamp(L("Immagine"), date: item.createdAt)
                menuItem.target = self
                menuItem.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
                menuItem.image = thumb
                menuItem.representedObject = url // usata dal delegate per l'anteprima
                submenu.addItem(menuItem)
            }
            addHint(L("Spazio ingrandisce, %@ rimuove la voce evidenziata", "⌘⌫"), to: submenu)
        }
        parent.submenu = submenu
        return parent
    }

    /// Suggerimento in fondo alle voci; senza permesso Accessibilità il tasto non arriva, quindi non si mostra.
    private func addHint(_ text: String, to submenu: NSMenu) {
        guard Paster.isTrusted else { return }
        let hint = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        hint.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        hint.isEnabled = false
        submenu.addItem(.separator())
        submenu.addItem(hint)
    }

    /// Toglie dallo storico la voce evidenziata lasciando il menu aperto; false se il tasto non è per lei.
    private func removeHighlightedItem(forwardDelete: Bool, isRepeat: Bool) -> Bool {
        guard let parent = menu.highlightedItem, let submenu = parent.submenu,
              let item = submenu.highlightedItem,
              let id = item.identifier.flatMap({ UUID(uuidString: $0.rawValue) }) else { return false }
        // Canc serve anche a correggere la ricerca, finché c'è testo dopo il cursore.
        let search = submenu.items.first?.view as? MenuSearchField
        if forwardDelete, search?.hasTextAfterCursor == true { return false }
        // Tenendo premuto se ne toglie comunque una sola.
        guard !isRepeat else { return true }

        // Subito dopo una rimozione il menu può indicare ancora la voce appena tolta.
        guard item.menu === submenu else { return true }
        let siblings = submenu.items.filter { $0.identifier != nil }
        let index = siblings.firstIndex(of: item) ?? 0
        history.remove(id: id)
        if submenu.delegate === imageMenuDelegate {
            removeImageItem(item, from: submenu, next: index + 1 < siblings.count ? siblings[index + 1] : (index > 0 ? siblings[index - 1] : nil))
            parent.title = L("Immagini (%d)", history.imageItems.count)
        } else {
            refreshTextMenus(current: parent, row: index)
        }
        return true
    }

    private func removeImageItem(_ item: NSMenuItem, from submenu: NSMenu, next: NSMenuItem?) {
        submenu.removeItem(item)
        if let next {
            MenuHighlighter.highlight(next, in: submenu)
            return
        }
        submenu.removeAllItems()
        let empty = NSMenuItem(title: L("Vuoto"), action: nil, keyEquivalent: "")
        empty.isEnabled = false
        submenu.addItem(empty)
        imageMenuDelegate.menu(submenu, willHighlight: nil)
    }

    /// Dopo una rimozione i testi scorrono tra le pagine: si aggiornano tutte, con i titoli, e l'ultima sparisce se resta vuota.
    private func refreshTextMenus(current: NSMenuItem, row: Int) {
        let count = history.textItems.count
        for (index, page) in textPages.enumerated() {
            guard let submenu = page.item.submenu else { continue }
            if let start = page.start, start > 0, start >= count {
                if page.item === current { MenuHighlighter.highlight(textPages[index - 1].item, in: menu) }
                page.item.isHidden = true
                continue
            }
            page.item.title = textMenuTitle(start: page.start)
            populateTextMenu(submenu, query: page.search.query, start: page.start, highlightFirst: false)
            guard page.item === current else { continue }
            let items = submenu.items.filter { $0.identifier != nil }
            if !items.isEmpty { MenuHighlighter.highlight(items[min(row, items.count - 1)], in: submenu) }
        }
    }

    private func makeHistoryItem(_ item: ClipItem) -> NSMenuItem {
        switch item.kind {
        case .text:
            // Elemento riservato (es. password da un password manager): titolo oscurato,
            // ma il contenuto reale resta e si incolla normalmente.
            if item.concealed == true {
                let masked = maskedTitle(item.text ?? "")
                let menuItem = NSMenuItem(title: masked, action: #selector(selectHistoryItem(_:)), keyEquivalent: "")
                menuItem.attributedTitle = Self.titleWithTimestamp(masked, date: item.createdAt)
                menuItem.target = self
                menuItem.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
                return menuItem
            }
            let menuItem = NSMenuItem(title: truncate(item.text ?? ""), action: #selector(selectHistoryItem(_:)), keyEquivalent: "")
            menuItem.attributedTitle = Self.titleWithTimestamp(truncate(item.text ?? ""), date: item.createdAt)
            menuItem.target = self
            menuItem.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
            return menuItem
        case .image:
            let menuItem = NSMenuItem(title: L("Immagine"), action: #selector(selectHistoryItem(_:)), keyEquivalent: "")
            menuItem.attributedTitle = Self.titleWithTimestamp(L("Immagine"), date: item.createdAt)
            menuItem.target = self
            menuItem.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
            menuItem.image = history.thumbnail(for: item)
            return menuItem
        }
    }

    private func addSnippetFolders(to menu: NSMenu) {
        guard !snippets.folders.isEmpty else {
            let empty = NSMenuItem(title: L("Nessuno snippet (crea da Impostazioni…)"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        for (folderIndex, folder) in snippets.folders.enumerated() {
            menu.addItem(makeFolderMenu(folder, folderIndex: folderIndex))
        }
    }

    private func makeFolderMenu(_ folder: SnippetFolder, folderIndex: Int) -> NSMenuItem {
        let parent = NSMenuItem(title: folder.name, action: nil, keyEquivalent: "")
        parent.tag = Self.folderTagBase + folderIndex
        parent.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        let submenu = NSMenu()
        submenu.delegate = snippetMenuDelegate

        if folder.snippets.isEmpty {
            let empty = NSMenuItem(title: L("Vuota"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for (snippetIndex, snippet) in folder.snippets.enumerated() {
                let item = NSMenuItem(title: snippet.title, action: #selector(selectSnippet(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = "\(folderIndex):\(snippetIndex)"
                item.image = snippets.thumbnail(for: snippet)
                submenu.addItem(item)
            }
        }

        parent.submenu = submenu
        return parent
    }

    // MARK: - Actions

    @objc private func selectHistoryItem(_ sender: NSMenuItem) {
        guard let item = history.items.first(where: { $0.id.uuidString == sender.identifier?.rawValue }) else { return }
        switch item.kind {
        case .text:
            clipboard.setText(item.text ?? "")
            history.addText(item.text ?? "", concealed: item.concealed ?? false)
        case .image:
            if let url = history.imageURL(for: item), let data = try? Data(contentsOf: url) {
                clipboard.setImage(data)
                history.addImage(data)
            }
        }
        pasteIfNeeded()
    }

    private func snippet(of item: NSMenuItem) -> Snippet? {
        guard let ref = item.representedObject as? String else { return nil }
        let parts = ref.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2,
              snippets.folders.indices.contains(parts[0]),
              snippets.folders[parts[0]].snippets.indices.contains(parts[1]) else { return nil }
        return snippets.folders[parts[0]].snippets[parts[1]]
    }

    @objc private func selectSnippet(_ sender: NSMenuItem) {
        guard let snippet = snippet(of: sender) else { return }
        if let url = snippets.imageURL(for: snippet) {
            guard let data = try? Data(contentsOf: url) else { return }
            clipboard.setImage(data)
            history.addImage(data)
        } else {
            clipboard.setText(snippet.content)
            history.addText(snippet.content, concealed: false)
        }
        pasteIfNeeded()
    }

    /// Imposta la lingua dell'app (nil = automatica da sistema) e riavvia per applicarla.
    func setLanguage(_ code: String?) {
        if let code {
            defaults.set(code, forKey: languageOverrideKey)
            defaults.set([code], forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: languageOverrideKey)
            defaults.removeObject(forKey: "AppleLanguages")
        }
        defaults.synchronize()
        relaunch()
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; open \"\(path)\""]
        try? process.run()
        NSApp.terminate(nil)
    }

    @objc private func openCustomizer() {
        if settingsController == nil {
            settingsController = SettingsWindowController(snippets: snippets, history: history, host: self)
        }
        settingsController?.reloadAll()
        NSApp.activate(ignoringOtherApps: true)
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
    }

    private struct KlipskiBackup: Codable {
        var snippets: [SnippetFolder]
        var textLimit: Int
        var imageLimit: Int
        var autoPaste: Bool
        var openAtCaret: Bool?
        var textPageSize: Int?
        var snippetPreview: Int?
        var hotKeyCode: Int
        var hotKeyModifiers: Int
    }

    func exportData() {
        let backup = KlipskiBackup(
            snippets: snippets.foldersForBackup(),
            textLimit: history.textLimit,
            imageLimit: history.imageLimit,
            autoPaste: autoPaste,
            openAtCaret: openAtCaret,
            textPageSize: defaults.integer(forKey: textPageSizeKey),
            snippetPreview: snippetPreview.rawValue,
            hotKeyCode: defaults.integer(forKey: hotKeyCodeKey),
            hotKeyModifiers: defaults.integer(forKey: hotKeyModifiersKey)
        )
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Klipski-backup.json"
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            try encoder.encode(backup).write(to: url)
        } catch {
            showAlert(title: L("Esportazione fallita"), text: "\(error.localizedDescription)")
        }
    }

    func importData() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = L("Seleziona un file Klipski-backup.json")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              let backup = try? JSONDecoder().decode(KlipskiBackup.self, from: data) else {
            showAlert(title: L("Importazione fallita"), text: L("Il file non è un backup di Klipski valido."))
            return
        }
        snippets.replaceAll(backup.snippets)
        defaults.set(backup.textLimit, forKey: textLimitKey)
        defaults.set(backup.imageLimit, forKey: imageLimitKey)
        defaults.set(backup.hotKeyCode, forKey: hotKeyCodeKey)
        defaults.set(backup.hotKeyModifiers, forKey: hotKeyModifiersKey)
        autoPaste = backup.autoPaste
        if let value = backup.openAtCaret {
            openAtCaret = value
        }
        if let value = backup.textPageSize {
            defaults.set(value, forKey: textPageSizeKey)
        }
        if let mode = backup.snippetPreview.flatMap(SnippetPreviewMode.init) {
            snippetPreview = mode
        }

        history.updateLimits(textLimit: backup.textLimit, imageLimit: backup.imageLimit)
        hotKey.update(keyCode: UInt32(backup.hotKeyCode), modifiers: UInt32(backup.hotKeyModifiers))

        settingsController?.reloadAll()
        showAlert(title: L("Importazione completata"), text: L("Snippet e impostazioni ripristinati."))
    }

    private func showAlert(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: L("OK"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Aggiornamento automatico: non a menu, Impostazioni o benvenuto aperti, lì si riprova al controllo successivo.
    private func installInBackground(_ update: Updater.Update) {
        guard defaults.bool(forKey: autoUpdateKey), !menuIsOpen,
              settingsController?.window?.isVisible != true,
              welcomeController?.window?.isVisible != true else { return }
        Task { try? await updater.install(update) }
    }

    @objc private func updateNow() {
        // Un clic alla volta: finché si controlla o si installa gli altri non fanno nulla.
        guard updateStatus == .idle else { return }
        isCheckingUpdates = true
        Task {
            do {
                // Si ricontrolla sempre: la versione trovata all'ultimo controllo potrebbe non essere più l'ultima.
                let found = try await updater.check()
                isCheckingUpdates = false
                guard let update = found else {
                    showAlert(title: L("Klipski è aggiornato"), text: L("Hai già l'ultima versione (%@).", Updater.currentVersion))
                    return
                }
                try await updater.install(update)
            } catch {
                isCheckingUpdates = false
                showAlert(title: L("Aggiornamento non riuscito"), text: error.localizedDescription)
            }
        }
    }

    @objc func clearHistory() {
        history.clear()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Helpers

    private func pasteIfNeeded() {
        guard autoPaste, Paster.isTrusted else { return }
        // Piccolo ritardo per lasciare che la chiusura del menu restituisca il focus all'app precedente.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            Paster.paste()
        }
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    /// Titolo con il tempo trascorso (grigio, più piccolo) in coda.
    static func titleWithTimestamp(_ text: String, date: Date) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.menuFont(ofSize: 0)
        ])
        let elapsed = Date().timeIntervalSince(date)
        let relative = elapsed < 3 ? L("adesso") : AppDelegate.relativeFormatter.localizedString(for: date, relativeTo: Date())
        let stamp = "   " + relative
        result.append(NSAttributedString(string: stamp, attributes: [
            .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor
        ]))
        return result
    }

    /// Oscura un elemento riservato lasciando la prima e l'ultima lettera come riferimento.
    private func maskedTitle(_ text: String) -> String {
        let count = text.count
        guard count > 2 else { return String(repeating: "•", count: max(count, 1)) }
        let first = text.prefix(1)
        let last = text.suffix(1)
        let dots = String(repeating: "•", count: min(count - 2, 10))
        return "\(first)\(dots)\(last)"
    }

    private func truncate(_ text: String, max: Int = 50) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        if oneLine.count <= max { return oneLine }
        return String(oneLine.prefix(max)) + "…"
    }

}

/// Anteprima degli snippet nel menu (Impostazioni › Generale).
enum SnippetPreviewMode: Int, CaseIterable {
    case never, delayed, immediate

    var delay: TimeInterval? {
        switch self {
        case .never: nil
        case .delayed: 0.7
        case .immediate: 0
        }
    }
}

extension AppDelegate: SettingsHost {
    var hotKeyCode: UInt32 { UInt32(defaults.integer(forKey: hotKeyCodeKey)) }
    var hotKeyModifiers: UInt32 { UInt32(defaults.integer(forKey: hotKeyModifiersKey)) }

    func setHotKey(keyCode: UInt32, modifiers: UInt32) {
        defaults.set(Int(keyCode), forKey: hotKeyCodeKey)
        defaults.set(Int(modifiers), forKey: hotKeyModifiersKey)
        hotKey.update(keyCode: keyCode, modifiers: modifiers)
    }

    var languageCode: String? { defaults.string(forKey: languageOverrideKey) }

    /// Come la spunta del menu: attivo solo con il permesso concesso.
    var autoPasteEnabled: Bool {
        get { autoPaste && Paster.isTrusted }
        set {
            autoPaste = newValue
            if newValue { Paster.ensureAccessibility(prompt: true) }
        }
    }

    var openAtCaretEnabled: Bool {
        get { openAtCaret }
        set {
            openAtCaret = newValue
            if newValue { Paster.ensureAccessibility(prompt: true) }
        }
    }

    var launchAtLogin: Bool {
        get { LoginItemManager.isEnabled }
        set { LoginItemManager.setEnabled(newValue) }
    }

    var snippetPreview: SnippetPreviewMode {
        get { SnippetPreviewMode(rawValue: defaults.integer(forKey: snippetPreviewKey)) ?? .immediate }
        set { defaults.set(newValue.rawValue, forKey: snippetPreviewKey) }
    }

    var textPageSize: Int {
        get { defaults.integer(forKey: textPageSizeKey) }
        set { defaults.set(newValue, forKey: textPageSizeKey) }
    }

    func saveLimits(text: Int, image: Int) {
        defaults.set(text, forKey: textLimitKey)
        defaults.set(image, forKey: imageLimitKey)
    }


    func checkForUpdates() { updateNow() }

    var updateStatus: UpdateStatus {
        updater.isInstalling ? .installing : isCheckingUpdates ? .checking : .idle
    }

    func showReleaseNotes() { showWhatsNew(WhatsNew.releases(after: nil)) }

    var autoUpdateEnabled: Bool {
        get { defaults.bool(forKey: autoUpdateKey) }
        set { defaults.set(newValue, forKey: autoUpdateKey) }
    }
}
