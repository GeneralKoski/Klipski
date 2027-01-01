import AppKit
import UniformTypeIdentifiers

/// Quello che la finestra Impostazioni chiede all'app (lo implementa AppDelegate).
@MainActor
protocol SettingsHost: AnyObject {
    var hotKeyCode: UInt32 { get }
    var hotKeyModifiers: UInt32 { get }
    func setHotKey(keyCode: UInt32, modifiers: UInt32)
    var languageCode: String? { get }
    func setLanguage(_ code: String?)
    var autoPasteEnabled: Bool { get set }
    var openAtCaretEnabled: Bool { get set }
    var launchAtLogin: Bool { get set }
    var textPageSize: Int { get set }
    var snippetPreview: SnippetPreviewMode { get set }
    func saveLimits(text: Int, image: Int)
    func clearHistory()
    func exportData()
    func importData()
    func checkForUpdates()
    var updateStatus: UpdateStatus { get }
    func showReleaseNotes()
    var autoUpdateEnabled: Bool { get set }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource,
                                      NSTableViewDelegate, NSTextFieldDelegate, NSTextViewDelegate, NSMenuDelegate {
    private let snippets: SnippetStore
    private let history: HistoryStore
    private weak var host: SettingsHost?

    private let textPresets = [10, 25, 50, 100, 200]
    private let imagePresets = [5, 10, 20, 50]
    private let pagePresets = [10, 20, 30, 50]
    private let languages: [(code: String, name: String)] = [
        ("it", "Italiano"), ("en", "English"), ("es", "Español"), ("fr", "Français"),
        ("de", "Deutsch"), ("pt", "Português"), ("ru", "Русский"), ("ja", "日本語"),
        ("zh-Hans", "简体中文"), ("ar", "العربية")
    ]
    private let sections: [(title: String, symbol: String)] = [
        (L("Generale"), "gearshape"), (L("Cronologia"), "clock"),
        (L("Snippet"), "folder"), (L("Dati"), "externaldrive")
    ]

    private let sidebarTable = KeyTableView()
    private let pageContainer = NSView()
    private var pages: [NSView] = []

    private let hotKeyRecorder = HotKeyRecorderButton()
    private let languagePopup = NSPopUpButton()
    private let loginSwitch = NSSwitch()
    private let autoPasteSwitch = NSSwitch()
    private let caretSwitch = NSSwitch()
    private let autoUpdateSwitch = NSSwitch()
    private let permissionLabel = SettingsWindowController.subtitle("")
    private let textLimitPopup = NSPopUpButton()
    private let imageLimitPopup = NSPopUpButton()
    private let pageSizeControl = NSSegmentedControl()
    private let snippetPreviewControl = NSSegmentedControl()

    private let foldersTable = KeyTableView()
    private let snippetsTable = KeyTableView()
    private let snippetsHeader = SettingsWindowController.subtitle("")
    private let contentTextView = SnippetTextView()
    private let contentImageView = NSImageView()
    private let imageButton = NSButton()
    private let checkButton = NSButton()
    private let checkSpinner = NSProgressIndicator()

    private var editingFolder: Int?
    private var editingSnippet: Int?
    /// Durante un riordino la selezione si sposta con la riga: non è un cambio di scelta dell'utente.
    private var isReordering = false

    private static let rowDragType = NSPasteboard.PasteboardType("com.klipski.settings.row")

    init(snippets: SnippetStore, history: HistoryStore, host: SettingsHost) {
        self.snippets = snippets
        self.history = history
        self.host = host
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = L("Klipski - Preferenze")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.center()
        super.init(window: window)
        window.delegate = self
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Struttura

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(sidebar)

        let sidebarScroll = NSScrollView()
        sidebarScroll.drawsBackground = false
        sidebarScroll.documentView = sidebarTable
        sidebarScroll.translatesAutoresizingMaskIntoConstraints = false
        sidebarTable.style = .sourceList
        sidebarTable.headerView = nil
        sidebarTable.rowHeight = 30
        sidebarTable.backgroundColor = .clear
        sidebarTable.addTableColumn(NSTableColumn(identifier: .init("section")))
        sidebarTable.dataSource = self
        sidebarTable.delegate = self
        sidebar.addSubview(sidebarScroll)

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let versionLabel = Self.subtitle(L("Klipski %@", version))
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(versionLabel)

        pageContainer.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(pageContainer)

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: content.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 200),
            sidebarScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 8),
            sidebarScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -8),
            sidebarScroll.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 44),
            sidebarScroll.bottomAnchor.constraint(equalTo: versionLabel.topAnchor, constant: -8),
            versionLabel.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 20),
            versionLabel.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -14),
            pageContainer.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            pageContainer.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pageContainer.topAnchor.constraint(equalTo: content.topAnchor),
            pageContainer.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])

        pages = [generalPage(), historyPage(), snippetsPage(), backupPage()]
        for page in pages {
            page.translatesAutoresizingMaskIntoConstraints = false
            pageContainer.addSubview(page)
            NSLayoutConstraint.activate([
                page.leadingAnchor.constraint(equalTo: pageContainer.leadingAnchor, constant: 26),
                page.trailingAnchor.constraint(equalTo: pageContainer.trailingAnchor, constant: -26),
                page.topAnchor.constraint(equalTo: pageContainer.topAnchor, constant: 22),
                page.bottomAnchor.constraint(lessThanOrEqualTo: pageContainer.bottomAnchor, constant: -20)
            ])
        }
        // Rinomina, aggiunta, scorciatoie: le tabelle si ricaricano solo ora che esistono entrambe.
        for table in [foldersTable, snippetsTable] {
            table.dataSource = self
            table.delegate = self
        }
        sidebarTable.selectRowIndexes([0], byExtendingSelection: false)
        showPage(0)
        updateEditorEnabled(false)
    }

    private func showPage(_ index: Int) {
        for (i, page) in pages.enumerated() {
            page.isHidden = i != index
        }
    }

    // MARK: - Pagine

    private func generalPage() -> NSView {
        hotKeyRecorder.bezelStyle = .rounded
        hotKeyRecorder.onCapture = { [weak self] code, mods in self?.host?.setHotKey(keyCode: code, modifiers: mods) }

        languagePopup.addItem(withTitle: L("Automatica (sistema)"))
        languages.forEach { languagePopup.addItem(withTitle: $0.name) }
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)

        for (toggle, action) in [(loginSwitch, #selector(loginChanged)), (autoPasteSwitch, #selector(autoPasteChanged)),
                                 (caretSwitch, #selector(caretChanged)), (autoUpdateSwitch, #selector(autoUpdateChanged))] {
            toggle.target = self
            toggle.action = action
        }

        let previewModes = [L("Mai"), L("Con ritardo"), L("Subito")]
        snippetPreviewControl.segmentCount = previewModes.count
        for (i, title) in previewModes.enumerated() { snippetPreviewControl.setLabel(title, forSegment: i) }
        snippetPreviewControl.target = self
        snippetPreviewControl.action = #selector(snippetPreviewChanged)

        checkButton.target = self
        checkButton.action = #selector(checkUpdates)
        checkButton.bezelStyle = .rounded
        checkSpinner.style = .spinning
        checkSpinner.controlSize = .small
        checkSpinner.isDisplayedWhenStopped = false
        let checkControl = NSStackView(views: [checkSpinner, checkButton])
        checkControl.spacing = 8
        refreshUpdateStatus()
        let notesButton = NSButton(title: L("Mostra"), target: self, action: #selector(showReleaseNotes))
        notesButton.bezelStyle = .rounded
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

        return page(L("Generale"), [
            group(nil, [
                row(L("Scorciatoia per aprire il menu"), L("Clicca e premi la combinazione, Esc annulla"), hotKeyRecorder),
                row(L("Anteprima degli snippet"), L("Il testo compare accanto alla voce mentre scorri il menu"), snippetPreviewControl),
                row(L("Lingua"), nil, languagePopup),
                row(L("Avvia al login"), nil, loginSwitch)
            ]),
            group(L("Incolla"), [
                row(L("Incolla automaticamente"), label: permissionLabel, autoPasteSwitch),
                row(L("Apri dove sto scrivendo"), L("Il menu compare al cursore di testo invece che al mouse"), caretSwitch)
            ]),
            group(L("Aggiornamenti"), [
                row(L("Klipski %@", version), L("Controllo automatico ogni 6 ore"), checkControl),
                row(L("Aggiorna automaticamente"), L("Installa da sola le nuove versioni e riavvia Klipski"), autoUpdateSwitch),
                row(L("Novità"), L("Cosa è cambiato in ogni versione"), notesButton)
            ])
        ])
    }

    private func historyPage() -> NSView {
        for (popup, presets) in [(textLimitPopup, textPresets), (imageLimitPopup, imagePresets)] {
            popup.addItems(withTitles: presets.map(String.init))
            popup.target = self
            popup.action = #selector(limitsChanged)
        }
        pageSizeControl.segmentCount = pagePresets.count + 1
        pageSizeControl.setLabel(L("Non paginato"), forSegment: 0)
        for (i, size) in pagePresets.enumerated() {
            pageSizeControl.setLabel(String(size), forSegment: i + 1)
        }
        pageSizeControl.target = self
        pageSizeControl.action = #selector(pageSizeChanged)

        let clearButton = NSButton(title: L("Pulisci"), target: self, action: #selector(clearHistory))
        clearButton.bezelStyle = .rounded
        clearButton.contentTintColor = .systemRed

        return page(L("Cronologia"), [
            group(nil, [
                row(L("Testi da tenere"), nil, textLimitPopup),
                row(L("Immagini da tenere"), nil, imageLimitPopup),
                row(L("Testi per pagina"), nil, pageSizeControl)
            ]),
            group(nil, [
                row(L("Pulisci cronologia"), L("Cancella testi e immagini copiati. Gli snippet restano."), clearButton)
            ])
        ])
    }

    private func backupPage() -> NSView {
        func button(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            b.bezelStyle = .rounded
            return b
        }
        return page(L("Dati"), [
            group(L("Esporta"), [
                row(L("Esporta dati"), L("Snippet e impostazioni in un file JSON"), button(L("Esporta…"), #selector(exportData)))
            ]),
            group(L("Importa"), [
                row(L("Importa dati"), L("Ripristina da un file Klipski-backup.json"), button(L("Importa…"), #selector(importData))),
                row(L("Importa da Clipy"), L("Cartelle e snippet esportati da Clipy"), button(L("Importa…"), #selector(importFromClipy)))
            ])
        ])
    }

    private func snippetsPage() -> NSView {
        configure(foldersTable, rowHeight: 28) { [weak self] in self?.removeFolder() }
        configure(snippetsTable, rowHeight: 28) { [weak self] in self?.removeSnippet() }
        // Frecce destra e sinistra tra le colonne: sezioni, cartelle, snippet, contenuto (da cui si esce con Esc).
        sidebarTable.onForward = { [weak self] in
            guard let self, self.sidebarTable.selectedRow == 2 else { return }
            self.focus(self.foldersTable)
        }
        foldersTable.onBack = { [weak self] in self.map { $0.focus($0.sidebarTable) } }
        foldersTable.onForward = { [weak self] in self.map { $0.focus($0.snippetsTable) } }
        snippetsTable.onBack = { [weak self] in self.map { $0.focus($0.foldersTable) } }
        snippetsTable.onForward = { [weak self] in
            guard let self, self.editingSnippet != nil, self.contentImageView.isHidden else { return }
            self.window?.makeFirstResponder(self.contentTextView)
        }

        let foldersBox = listBox(Self.subtitle(L("Cartelle")), foldersTable,
                                 [barButton("+", #selector(addFolder)), barButton("−", #selector(removeFolder))])
        imageButton.image = NSImage(systemSymbolName: "photo", accessibilityDescription: L("Aggiungi un'immagine"))
        imageButton.toolTip = L("Aggiungi un'immagine")
        imageButton.isBordered = false
        imageButton.target = self
        imageButton.action = #selector(showImageMenu)
        let snippetsBox = listBox(snippetsHeader, snippetsTable,
                                  [barButton("+", #selector(addSnippet)), barButton("−", #selector(removeSnippet)), imageButton])
        // ⌘V con un'immagine copiata, sull'elenco o nel contenuto.
        snippetsTable.onPasteImage = { [weak self] in self?.insertImage($0, title: L("Immagine")) }
        contentTextView.onPasteImage = snippetsTable.onPasteImage

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        contentTextView.drawsBackground = false
        contentTextView.isRichText = false
        contentTextView.font = .systemFont(ofSize: 13)
        contentTextView.textContainerInset = NSSize(width: 8, height: 12)
        contentTextView.autoresizingMask = [.width]
        contentTextView.delegate = self
        scroll.documentView = contentTextView
        contentImageView.imageScaling = .scaleProportionallyDown
        contentImageView.isHidden = true
        let editor = NSView()
        for (view, inset) in [(scroll, 0), (contentImageView, 12)] as [(NSView, CGFloat)] {
            view.translatesAutoresizingMaskIntoConstraints = false
            editor.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: editor.leadingAnchor, constant: inset),
                view.trailingAnchor.constraint(equalTo: editor.trailingAnchor, constant: -inset),
                view.topAnchor.constraint(equalTo: editor.topAnchor, constant: inset),
                view.bottomAnchor.constraint(equalTo: editor.bottomAnchor, constant: -inset)
            ])
        }
        // L'immagine si adatta al riquadro, non il contrario.
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            contentImageView.setContentCompressionResistancePriority(.init(1), for: axis)
            contentImageView.setContentHuggingPriority(.init(1), for: axis)
        }
        let editorBox = Self.roundedBox(editor)

        let columns = NSStackView(views: [foldersBox, snippetsBox, editorBox])
        columns.orientation = .horizontal
        columns.spacing = 10
        columns.alignment = .top
        columns.distribution = .fill
        foldersBox.widthAnchor.constraint(equalToConstant: 180).isActive = true
        snippetsBox.widthAnchor.constraint(equalToConstant: 200).isActive = true
        for box in [foldersBox, snippetsBox, editorBox] {
            box.heightAnchor.constraint(equalToConstant: 470).isActive = true
        }

        return page(L("Snippet"), [columns])
    }

    // MARK: - Mattoni dell'interfaccia

    private func page(_ title: String, _ groups: [NSView]) -> NSView {
        let stack = NSStackView(views: [Self.title(title)] + groups)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        for group in groups {
            group.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    private func configure(_ table: KeyTableView, rowHeight: CGFloat, onDelete: @escaping () -> Void) {
        table.onDelete = onDelete
        table.addTableColumn(NSTableColumn(identifier: .init("col")))
        table.headerView = nil
        table.style = .inset
        table.rowHeight = rowHeight
        table.backgroundColor = .clear
        table.target = self
        table.doubleAction = #selector(beginRename(_:))
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.onReturn = { [weak self, weak table] in
            guard let self, let table else { return }
            self.startRename(in: table, row: table.selectedRow)
        }
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu
    }

    private func barButton(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.font = .systemFont(ofSize: 15)
        return button
    }

    private func listBox(_ header: NSTextField, _ table: NSTableView, _ buttons: [NSButton]) -> NSBox {
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let line = NSBox()
        line.boxType = .separator
        let bar = NSStackView(views: buttons)
        bar.orientation = .horizontal
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 6, right: 10)
        bar.heightAnchor.constraint(equalToConstant: 32).isActive = true
        let stack = ReorderColumn(views: [header, scroll, line, bar])
        stack.accept(Self.rowDragType, in: table) { [weak self] source, destination in
            self?.moveRow(in: table, from: source, to: destination)
        }
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 0, right: 0)
        stack.setCustomSpacing(0, after: scroll)
        stack.setCustomSpacing(0, after: line)
        header.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            line.widthAnchor.constraint(equalTo: stack.widthAnchor),
            header.leadingAnchor.constraint(equalTo: stack.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor, constant: -10)
        ])
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        return Self.roundedBox(stack)
    }

    // MARK: - Stato

    func reloadAll() {
        guard let host else { return }
        hotKeyRecorder.setHotKey(keyCode: host.hotKeyCode, modifiers: host.hotKeyModifiers)
        if let code = host.languageCode, let idx = languages.firstIndex(where: { $0.code == code }) {
            languagePopup.selectItem(at: idx + 1)
        } else {
            languagePopup.selectItem(at: 0)
        }
        loginSwitch.state = host.launchAtLogin ? .on : .off
        autoPasteSwitch.state = host.autoPasteEnabled ? .on : .off
        caretSwitch.state = host.openAtCaretEnabled ? .on : .off
        autoUpdateSwitch.state = host.autoUpdateEnabled ? .on : .off
        refreshPermission()
        textLimitPopup.selectItem(withTitle: String(history.textLimit))
        imageLimitPopup.selectItem(withTitle: String(history.imageLimit))
        snippetPreviewControl.selectedSegment = host.snippetPreview.rawValue
        pageSizeControl.selectedSegment = (pagePresets.firstIndex(of: host.textPageSize) ?? -1) + 1
        foldersTable.reloadData()
        snippetsTable.reloadData()
        refreshSnippetsHeader()
        clearEditor()
    }

    /// Finché si controlla o si installa il pulsante è spento, con la rotellina accanto.
    func refreshUpdateStatus() {
        let status = host?.updateStatus ?? .idle
        switch status {
        case .idle: checkButton.title = L("Controlla ora")
        case .checking: checkButton.title = L("Controllo in corso…")
        case .installing: checkButton.title = L("Aggiornamento in corso…")
        }
        checkButton.isEnabled = status == .idle
        if status == .idle { checkSpinner.stopAnimation(nil) } else { checkSpinner.startAnimation(nil) }
    }

    private func refreshPermission() {
        if Paster.isTrusted {
            permissionLabel.stringValue = "● " + L("Permesso Accessibilità concesso")
            permissionLabel.textColor = .systemGreen
        } else {
            permissionLabel.stringValue = L("Manca il permesso Accessibilità")
            permissionLabel.textColor = .systemOrange
        }
    }

    private var selectedFolder: Int? {
        let row = foldersTable.selectedRow
        return row >= 0 && snippets.folders.indices.contains(row) ? row : nil
    }

    private func refreshSnippetsHeader() {
        guard let index = selectedFolder else {
            snippetsHeader.stringValue = L("Snippet")
            return
        }
        let folder = snippets.folders[index]
        snippetsHeader.stringValue = L("%@ · %d snippet", folder.name, folder.snippets.count)
    }

    private func clearEditor() {
        editingFolder = nil
        editingSnippet = nil
        contentTextView.string = ""
        showImage(nil)
        updateEditorEnabled(false)
    }

    private func updateEditorEnabled(_ enabled: Bool) {
        contentTextView.isEditable = enabled
    }

    private func populateEditor(folderIndex: Int, snippetIndex: Int) {
        guard snippets.folders.indices.contains(folderIndex),
              snippets.folders[folderIndex].snippets.indices.contains(snippetIndex) else {
            clearEditor()
            return
        }
        editingFolder = folderIndex
        editingSnippet = snippetIndex
        let snippet = snippets.folders[folderIndex].snippets[snippetIndex]
        contentTextView.string = snippet.content
        showImage(snippets.imageURL(for: snippet))
        updateEditorEnabled(snippet.imageFile == nil)
    }

    /// Uno snippet immagine mostra l'immagine al posto del testo.
    private func showImage(_ url: URL?) {
        contentImageView.image = url.flatMap { NSImage(contentsOf: $0) }
        contentImageView.isHidden = url == nil
        contentTextView.enclosingScrollView?.isHidden = url != nil
    }

    /// Salva l'editor corrente sul modello (auto-salvataggio prima di cambiare selezione).
    private func commitEditor() {
        guard let f = editingFolder, let s = editingSnippet, snippets.folders.indices.contains(f),
              snippets.folders[f].snippets.indices.contains(s) else { return }
        let snippet = snippets.folders[f].snippets[s]
        guard snippet.content != contentTextView.string else { return }
        snippets.updateSnippet(folderIndex: f, snippetIndex: s, title: snippet.title, content: contentTextView.string)
    }

    /// Ricarica una tabella lasciando selezionata la riga indicata.
    private func reload(_ table: NSTableView, selecting row: Int?) {
        table.reloadData()
        if let row, row >= 0, row < table.numberOfRows {
            table.selectRowIndexes([row], byExtendingSelection: false)
        }
    }

    // MARK: - Azioni generali

    @objc private func languageChanged() {
        let idx = languagePopup.indexOfSelectedItem
        host?.setLanguage(idx == 0 ? nil : languages[idx - 1].code)
    }

    @objc private func loginChanged() { host?.launchAtLogin = loginSwitch.state == .on }

    @objc private func autoPasteChanged() {
        host?.autoPasteEnabled = autoPasteSwitch.state == .on
        refreshPermission()
    }

    @objc private func caretChanged() { host?.openAtCaretEnabled = caretSwitch.state == .on }

    @objc private func checkUpdates() { host?.checkForUpdates() }

    @objc private func showReleaseNotes() { host?.showReleaseNotes() }

    @objc private func autoUpdateChanged() { host?.autoUpdateEnabled = autoUpdateSwitch.state == .on }

    /// 0 = tutti i testi in un'unica lista.
    @objc private func pageSizeChanged() {
        let index = pageSizeControl.selectedSegment
        host?.textPageSize = index > 0 ? pagePresets[index - 1] : 0
    }

    @objc private func snippetPreviewChanged() {
        host?.snippetPreview = SnippetPreviewMode(rawValue: snippetPreviewControl.selectedSegment) ?? .immediate
    }

    @objc private func limitsChanged() {
        let textLimit = Int(textLimitPopup.titleOfSelectedItem ?? "") ?? history.textLimit
        let imageLimit = Int(imageLimitPopup.titleOfSelectedItem ?? "") ?? history.imageLimit
        history.updateLimits(textLimit: textLimit, imageLimit: imageLimit)
        host?.saveLimits(text: textLimit, image: imageLimit)
    }

    @objc private func clearHistory() { host?.clearHistory() }
    @objc private func exportData() { host?.exportData() }
    @objc private func importData() { host?.importData() }

    @objc private func importFromClipy() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.xml]
        panel.allowsMultipleSelection = false
        panel.prompt = L("Importa")
        panel.message = L("In Clipy: icona nella barra → Edit Snippets… → menu Snippets → Export Snippets… e salva il file (consigliato: sul Desktop). Poi selezionalo qui.")
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let imported = ClipyImporter.importFolders(from: url), !imported.isEmpty else {
            beep(L("Nessuno snippet trovato nel file selezionato."))
            return
        }
        snippets.importFolders(imported)
        foldersTable.reloadData()
        let total = imported.reduce(0) { $0 + $1.snippets.count }
        beep(L("Importate %d cartelle (%d snippet).", imported.count, total))
    }

    // MARK: - Azioni cartelle e snippet

    @objc private func addFolder() {
        guard let name = prompt(message: L("Nuova cartella"), placeholder: L("Nome (es. Mails)")), !name.isEmpty else { return }
        snippets.addFolder(name: name)
        reload(foldersTable, selecting: snippets.folders.count - 1)
    }

    @objc private func removeFolder() {
        guard let index = selectedFolder, let window else { return }
        let alert = NSAlert()
        alert.messageText = L("Eliminare la cartella \"%@\"?", snippets.folders[index].name)
        alert.informativeText = L("Verranno rimossi tutti gli snippet contenuti.")
        alert.addButton(withTitle: L("Elimina"))
        alert.addButton(withTitle: L("Annulla"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            // Prima svuoto l'editor: il reload azzera la selezione e farebbe
            // ricadere commitEditor() su indici che non esistono più.
            self.clearEditor()
            self.snippets.deleteFolder(at: index)
            self.reload(self.foldersTable, selecting: min(index, self.snippets.folders.count - 1))
            self.snippetsTable.reloadData()
            self.refreshSnippetsHeader()
        }
    }

    @objc private func addSnippet() {
        guard let index = selectedFolder else {
            beep(L("Seleziona prima una cartella."))
            return
        }
        commitEditor()
        snippets.addSnippet(folderIndex: index, title: L("Nuovo snippet"), content: "")
        let last = snippets.folders[index].snippets.count - 1
        refreshFolderRow(index)
        reload(snippetsTable, selecting: last)
        populateEditor(folderIndex: index, snippetIndex: last)
        startRename(in: snippetsTable, row: last)
    }

    /// Immagini copiate di recente, oppure un file.
    @objc private func showImageMenu() {
        let menu = NSMenu()
        for item in history.imageItems.prefix(10) {
            guard let url = history.imageURL(for: item), let thumb = history.thumbnail(for: item) else { continue }
            let entry = NSMenuItem(title: L("Immagine"), action: #selector(addRecentImage(_:)), keyEquivalent: "")
            entry.attributedTitle = AppDelegate.titleWithTimestamp(L("Immagine"), date: item.createdAt)
            entry.image = thumb
            entry.target = self
            entry.representedObject = url
            menu.addItem(entry)
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let file = NSMenuItem(title: L("Scegli un file…"), action: #selector(addImageFile), keyEquivalent: "")
        file.target = self
        menu.addItem(file)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: imageButton.bounds.maxY + 4), in: imageButton)
    }

    @objc private func addRecentImage(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL, let data = try? Data(contentsOf: url) else { return }
        insertImage(data, title: L("Immagine"))
    }

    @objc private func addImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = ClipboardManager.png(ofFile: url) else {
            beep(L("Il file non è un'immagine leggibile."))
            return
        }
        insertImage(data, title: url.deletingPathExtension().lastPathComponent)
    }

    /// L'immagine riempie lo snippet scelto se è ancora vuoto, altrimenti ne crea uno nuovo. Poi si scrive il nome.
    private func insertImage(_ png: Data, title: String) {
        guard let folder = selectedFolder else {
            beep(L("Seleziona prima una cartella."))
            return
        }
        commitEditor()
        let row: Int
        var needsName = true
        if let index = editingSnippet, editingFolder == folder,
           case let current = snippets.folders[folder].snippets[index], current.content.isEmpty, current.imageFile == nil {
            needsName = current.title == L("Nuovo snippet")
            guard snippets.setImage(folderIndex: folder, snippetIndex: index, title: needsName ? title : current.title, png: png) else { return }
            row = index
        } else {
            guard snippets.addImageSnippet(folderIndex: folder, title: title, png: png) else { return }
            row = snippets.folders[folder].snippets.count - 1
        }
        refreshFolderRow(folder)
        reload(snippetsTable, selecting: row)
        populateEditor(folderIndex: folder, snippetIndex: row)
        focus(snippetsTable)
        if needsName { startRename(in: snippetsTable, row: row) }
    }

    @objc private func removeSnippet() {
        guard let folder = selectedFolder, snippetsTable.selectedRow >= 0 else { return }
        let row = snippetsTable.selectedRow
        clearEditor()
        snippets.deleteSnippet(folderIndex: folder, snippetIndex: row)
        refreshFolderRow(folder)
        let next = min(row, snippets.folders[folder].snippets.count - 1)
        reload(snippetsTable, selecting: next)
        if next >= 0 { populateEditor(folderIndex: folder, snippetIndex: next) }
    }

    /// Numero di snippet o scorciatoia a destra della cartella, e intestazione della colonna accanto.
    private func refreshFolderRow(_ index: Int) {
        foldersTable.reloadData(forRowIndexes: [index], columnIndexes: [0])
        refreshSnippetsHeader()
    }

    /// Clic destro su una cartella o su uno snippet: seleziona la riga e mostra le sue azioni.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let table: NSTableView = menu === foldersTable.menu ? foldersTable : snippetsTable
        let row = table.clickedRow
        guard row >= 0 else { return }
        if row != table.selectedRow { table.selectRowIndexes([row], byExtendingSelection: false) }
        func item(_ title: String, _ action: Selector, enabled: Bool = true) {
            let entry = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: "")
            entry.target = self
            entry.tag = row
            entry.representedObject = table
            menu.addItem(entry)
        }
        item(L("Rinomina"), #selector(renameAction(_:)))
        if table === foldersTable {
            item(L("Imposta scorciatoia…"), #selector(setFolderHotKeyAction(_:)))
            item(L("Rimuovi scorciatoia"), #selector(removeFolderHotKeyAction(_:)), enabled: snippets.folders[row].hotKeyCode != nil)
        }
        menu.addItem(.separator())
        item(L("Sposta su"), #selector(moveUpAction(_:)), enabled: row > 0)
        item(L("Sposta giù"), #selector(moveDownAction(_:)), enabled: row < table.numberOfRows - 1)
    }

    @objc private func renameAction(_ sender: NSMenuItem) {
        guard let table = sender.representedObject as? NSTableView else { return }
        startRename(in: table, row: sender.tag)
    }

    @objc private func setFolderHotKeyAction(_ sender: NSMenuItem) {
        let index = sender.tag
        guard snippets.folders.indices.contains(index) else { return }
        let folder = snippets.folders[index]
        let recorder = HotKeyRecorderButton(frame: NSRect(x: 0, y: 0, width: 180, height: 28))
        recorder.bezelStyle = .rounded
        recorder.emptyTitle = L("Scorciatoia")
        if let code = folder.hotKeyCode, let mods = folder.hotKeyModifiers {
            recorder.setHotKey(keyCode: code, modifiers: mods)
        } else {
            recorder.clearHotKey()
        }
        var picked: (UInt32, UInt32)?
        recorder.onCapture = { code, mods in picked = (code, mods) }
        let alert = NSAlert()
        alert.messageText = L("Scorciatoia per «%@»", folder.name)
        alert.informativeText = L("Premi la combinazione. Esc annulla.")
        alert.accessoryView = recorder
        alert.addButton(withTitle: L("Fatto"))
        alert.addButton(withTitle: L("Annulla"))
        RunLoop.main.perform(inModes: [.modalPanel]) { MainActor.assumeIsolated { recorder.startRecording() } }
        guard alert.runModal() == .alertFirstButtonReturn, let picked else { return }
        snippets.setFolderHotKey(at: index, keyCode: picked.0, modifiers: picked.1)
        reload(foldersTable, selecting: index)
    }

    @objc private func removeFolderHotKeyAction(_ sender: NSMenuItem) {
        snippets.setFolderHotKey(at: sender.tag, keyCode: nil, modifiers: nil)
        reload(foldersTable, selecting: sender.tag)
    }

    @objc private func moveUpAction(_ sender: NSMenuItem) { move(sender, by: -1) }
    @objc private func moveDownAction(_ sender: NSMenuItem) { move(sender, by: 1) }

    private func move(_ sender: NSMenuItem, by offset: Int) {
        guard let table = sender.representedObject as? NSTableView else { return }
        moveRow(in: table, from: sender.tag, to: sender.tag + offset)
    }

    /// Sposta una cartella o uno snippet. Selezione ed editor restano su quello che era scelto, qualunque riga si sposti.
    private func moveRow(in table: NSTableView, from source: Int, to destination: Int) {
        guard source != destination, (0..<table.numberOfRows).contains(source),
              (0..<table.numberOfRows).contains(destination) else { return }
        func moved(_ index: Int) -> Int {
            if index == source { return destination }
            if source < index, index <= destination { return index - 1 }
            if destination <= index, index < source { return index + 1 }
            return index
        }
        commitEditor()
        let selected = table.selectedRow
        if table === foldersTable {
            snippets.moveFolder(from: source, to: destination)
            editingFolder = editingFolder.map(moved)
        } else {
            guard let folder = selectedFolder else { return }
            snippets.moveSnippet(folderIndex: folder, from: source, to: destination)
            editingSnippet = editingSnippet.map(moved)
        }
        isReordering = true
        table.moveRow(at: source, to: destination)
        if selected >= 0 { table.selectRowIndexes([moved(selected)], byExtendingSelection: false) }
        isReordering = false
        table.scrollRowToVisible(destination)
    }

    // MARK: - Tastiera e rinomina sul posto (Invio o doppio clic)

    private func focus(_ table: NSTableView) {
        if table.selectedRow < 0, table.numberOfRows > 0 { table.selectRowIndexes([0], byExtendingSelection: false) }
        window?.makeFirstResponder(table)
    }

    @objc private func beginRename(_ sender: NSTableView) {
        startRename(in: sender, row: sender.clickedRow)
    }

    private func startRename(in table: NSTableView, row: Int) {
        guard row >= 0 else { return }
        table.scrollRowToVisible(row)
        guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView,
              let field = cell.textField else { return }
        field.isEditable = true
        field.delegate = self
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    /// Esc durante la rinomina rimette il nome di prima.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)), let field = control as? NSTextField else { return false }
        field.abortEditing()
        endRename(of: field, newName: nil)
        return true
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        commitEditor()
        focus(snippetsTable)
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        endRename(of: field, newName: name.isEmpty ? nil : name,
                  refocus: (notification.userInfo?["NSTextMovement"] as? Int) == NSTextMovement.return.rawValue)
    }

    private func endRename(of field: NSTextField, newName: String?, refocus: Bool = true) {
        field.isEditable = false
        let table: NSTableView
        if let row = rowOf(field, in: foldersTable) {
            table = foldersTable
            if let newName { snippets.renameFolder(at: row, to: newName) }
            field.stringValue = snippets.folders[row].name
            refreshSnippetsHeader()
        } else if let row = rowOf(field, in: snippetsTable), let folder = selectedFolder,
                  snippets.folders[folder].snippets.indices.contains(row) {
            table = snippetsTable
            let snippet = snippets.folders[folder].snippets[row]
            if let newName {
                snippets.updateSnippet(folderIndex: folder, snippetIndex: row, title: newName, content: snippet.content)
            }
            field.stringValue = newName ?? snippet.title
        } else {
            return
        }
        // Le frecce e un altro Invio devono tornare all'elenco, ma solo quando la rinomina finisce da tastiera.
        if refocus { DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(table) } }
    }

    private func rowOf(_ field: NSTextField, in table: NSTableView) -> Int? {
        let row = table.row(for: field)
        return row >= 0 ? row : nil
    }

    // MARK: - Dialoghi

    private func prompt(message: String, placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("OK"))
        alert.addButton(withTitle: L("Annulla"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func beep(_ message: String) {
        NSSound.beep()
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
    }

    // MARK: - Tabelle

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === sidebarTable { return sections.count }
        if tableView === foldersTable { return snippets.folders.count }
        guard let folder = selectedFolder else { return 0 }
        return snippets.folders[folder].snippets.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === sidebarTable {
            let cell = Self.cell(in: tableView, id: "section", detail: false)
            cell.textField?.stringValue = sections[row].title
            cell.imageView?.image = NSImage(systemSymbolName: sections[row].symbol, accessibilityDescription: nil)
            return cell
        }
        if tableView === foldersTable {
            guard snippets.folders.indices.contains(row) else { return nil }
            let folder = snippets.folders[row]
            let cell = Self.cell(in: tableView, id: "folder", detail: false)
            cell.textField?.stringValue = folder.name
            cell.imageView?.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            var trailing = "\(folder.snippets.count)"
            if let code = folder.hotKeyCode, let mods = folder.hotKeyModifiers {
                trailing = HotKeyFormatter.string(keyCode: code, modifiers: mods)
            }
            (cell as? DetailCellView)?.trailing.stringValue = trailing
            return cell
        }
        guard let folder = selectedFolder, snippets.folders[folder].snippets.indices.contains(row) else { return nil }
        let snippet = snippets.folders[folder].snippets[row]
        // Solo il titolo: il contenuto può essere una password o un testo da non mostrare.
        let cell = Self.cell(in: tableView, id: snippet.imageFile == nil ? "snippet" : "image", detail: false)
        cell.textField?.stringValue = snippet.title
        cell.imageView?.image = NSImage(systemSymbolName: "photo", accessibilityDescription: L("Immagine"))
        return cell
    }

    private static func cell(in table: NSTableView, id: String, detail: Bool) -> NSTableCellView {
        let identifier = NSUserInterfaceItemIdentifier(id)
        if let reused = table.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView {
            return reused
        }
        let cell = DetailCellView(withPreview: detail, withIcon: id != "snippet")
        cell.identifier = identifier
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let table = notification.object as? NSTableView else { return }
        if table === sidebarTable {
            showPage(max(sidebarTable.selectedRow, 0))
            return
        }
        guard !isReordering else { return }
        commitEditor()
        if table === foldersTable {
            snippetsTable.reloadData()
            clearEditor()
            refreshSnippetsHeader()
        } else if table === snippetsTable {
            if let folder = selectedFolder, snippetsTable.selectedRow >= 0 {
                populateEditor(folderIndex: folder, snippetIndex: snippetsTable.selectedRow)
            } else {
                clearEditor()
            }
        }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard tableView !== sidebarTable else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.rowDragType)
        return item
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        commitEditor()
    }
}

/// Cella con icona facoltativa, nome, testo a destra (numero o scorciatoia) e anteprima facoltativa.
private final class DetailCellView: NSTableCellView {
    let trailing = NSTextField(labelWithString: "")
    let preview = NSTextField(labelWithString: "")

    init(withPreview: Bool, withIcon: Bool) {
        super.init(frame: .zero)
        let name = NSTextField(labelWithString: "")
        name.font = .systemFont(ofSize: 13)
        name.lineBreakMode = .byTruncatingTail
        name.isEditable = false
        textField = name
        trailing.font = .systemFont(ofSize: 11, weight: .medium)
        trailing.textColor = .secondaryLabelColor
        preview.font = .systemFont(ofSize: 11.5)
        preview.textColor = .secondaryLabelColor
        preview.lineBreakMode = .byTruncatingTail

        let texts = NSStackView(views: withPreview ? [name, preview] : [name])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 1
        var views: [NSView] = []
        if withIcon {
            let icon = NSImageView()
            icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
            icon.contentTintColor = .controlAccentColor
            imageView = icon
            views.append(icon)
        }
        views.append(texts)
        if !withPreview { views.append(trailing) }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 7
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            row.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// Tabella usabile da tastiera: Backspace o Canc elimina la riga, Invio la rinomina, le frecce laterali cambiano colonna.
final class KeyTableView: NSTableView, NSMenuItemValidation {
    var onPasteImage: ((Data) -> Void)?
    var onDelete: (() -> Void)?
    var onReturn: (() -> Void)?
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let rightToLeft = userInterfaceLayoutDirection == .rightToLeft
        let action: (() -> Void)?
        switch event.keyCode {
        case 51, 117: action = selectedRow >= 0 ? onDelete : nil
        case 36, 76: action = selectedRow >= 0 ? onReturn : nil
        case 123: action = rightToLeft ? onForward : onBack
        case 124: action = rightToLeft ? onBack : onForward
        default: action = nil
        }
        if let action { action() } else { super.keyDown(with: event) }
    }

    @objc func paste(_ sender: Any?) {
        guard let onPasteImage, let png = ClipboardManager.imageToPaste() else { return }
        onPasteImage(png)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(paste(_:)) || onPasteImage != nil
    }
}

/// Contenuto di uno snippet: solo testo, ma un'immagine incollata diventa uno snippet immagine.
final class SnippetTextView: NSTextView {
    var onPasteImage: ((Data) -> Void)?

    override func paste(_ sender: Any?) {
        if let onPasteImage, let png = ClipboardManager.imageToPaste() {
            onPasteImage(png)
        } else {
            super.paste(sender)
        }
    }

    /// Senza, con una sola immagine negli appunti macOS spegne Incolla.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable { return true }
        return super.validateUserInterfaceItem(item)
    }
}

/// Colonna con un elenco che si riordina trascinando. Vale tutta la colonna, anche intestazione e barra in basso:
/// la riga prende il posto di quella alla stessa altezza del mouse, e fuori dall'elenco il primo o l'ultimo.
/// Non usa il trascinamento di NSTableView, che non ricalcola la posizione finché il mouse resta nella stessa zona.
final class ReorderColumn: NSStackView {
    private weak var table: NSTableView?
    private var type = NSPasteboard.PasteboardType("")
    private var move: ((Int, Int) -> Void)?
    private let line = NSView()
    private var lastScroll = Date.distantPast

    func accept(_ type: NSPasteboard.PasteboardType, in table: NSTableView, move: @escaping (Int, Int) -> Void) {
        self.type = type
        self.table = table
        self.move = move
        registerForDraggedTypes([type])
        line.wantsLayer = true
        line.layer?.cornerRadius = 1
        line.isHidden = true
        addSubview(line)
    }

    private func rows(_ info: NSDraggingInfo) -> (table: NSTableView, source: Int, destination: Int)? {
        guard let table, (info.draggingSource as? NSTableView) === table, table.numberOfRows > 0,
              let source = info.draggingPasteboard.pasteboardItems?.first?.string(forType: type).flatMap({ Int($0) }) else { return nil }
        let y = table.convert(info.draggingLocation, from: nil).y
        let last = table.numberOfRows - 1
        let destination = y < table.rect(ofRow: 0).minY ? 0 : y >= table.rect(ofRow: last).maxY ? last : table.row(at: NSPoint(x: table.bounds.midX, y: y))
        return destination < 0 ? nil : (table, source, destination)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        line.isHidden = true
        guard let (table, source, destination) = rows(sender) else { return [] }
        scroll(table, y: table.convert(sender.draggingLocation, from: nil).y)
        guard source != destination else { return [] }
        let row = table.rect(ofRow: destination)
        let edge = convert(NSRect(x: row.minX, y: destination < source ? row.minY : row.maxY, width: row.width, height: 0), from: table)
        line.frame = NSRect(x: edge.minX + 10, y: edge.midY - 1, width: edge.width - 20, height: 2)
        line.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        line.isHidden = false
        return .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { line.isHidden = true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        line.isHidden = true
        guard let (_, source, destination) = rows(sender), source != destination else { return false }
        move?(source, destination)
        return true
    }

    /// Vicino ai bordi l'elenco scorre, una riga alla volta.
    private func scroll(_ table: NSTableView, y: CGFloat) {
        let visible = table.visibleRect
        guard Date().timeIntervalSince(lastScroll) > 0.12 else { return }
        let rows = table.rows(in: visible)
        if y < visible.minY + 16, rows.location > 0 {
            table.scrollRowToVisible(rows.location - 1)
        } else if y > visible.maxY - 16, rows.upperBound < table.numberOfRows {
            table.scrollRowToVisible(rows.upperBound)
        } else {
            return
        }
        lastScroll = Date()
    }
}
