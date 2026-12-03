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
    func saveLimits(text: Int, image: Int)
    func clearHistory()
    func exportData()
    func importData()
    func checkForUpdates()
    var autoUpdateEnabled: Bool { get set }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource,
                                      NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate {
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
        (L("Snippet"), "folder"), (L("Backup"), "externaldrive")
    ]

    private let sidebarTable = NSTableView()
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

    private let foldersTable = DeletableTableView()
    private let snippetsTable = DeletableTableView()
    private let snippetsHeader = SettingsWindowController.subtitle("")
    private let titleField = NSTextField()
    private let contentTextView = NSTextView()
    private let folderActionsButton = NSButton()

    private var editingFolder: Int?
    private var editingSnippet: Int?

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

        let checkButton = NSButton(title: L("Controlla ora"), target: self, action: #selector(checkUpdates))
        checkButton.bezelStyle = .rounded
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

        return page(L("Generale"), [
            group(nil, [
                row(L("Scorciatoia per aprire il menu"), L("Clicca e premi la combinazione, Esc annulla"), hotKeyRecorder),
                row(L("Lingua"), nil, languagePopup),
                row(L("Avvia al login"), nil, loginSwitch)
            ]),
            group(L("Incolla"), [
                row(L("Incolla automaticamente"), label: permissionLabel, autoPasteSwitch),
                row(L("Apri dove sto scrivendo"), L("Il menu compare al cursore di testo invece che al mouse"), caretSwitch)
            ]),
            group(L("Aggiornamenti"), [
                row(L("Klipski %@", version), L("Controllo automatico ogni 6 ore"), checkButton),
                row(L("Aggiorna automaticamente"), L("Installa da sola le nuove versioni e riavvia Klipski"), autoUpdateSwitch)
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
        return page(L("Backup"), [
            group(nil, [
                row(L("Esporta dati"), L("Snippet e impostazioni in un file JSON"), button(L("Esporta…"), #selector(exportData))),
                row(L("Importa dati"), L("Ripristina da un file Klipski-backup.json"), button(L("Importa…"), #selector(importData))),
                row(L("Importa da Clipy"), L("Cartelle e snippet esportati da Clipy"), button(L("Importa…"), #selector(importFromClipy)))
            ])
        ])
    }

    private func snippetsPage() -> NSView {
        let title = Self.title(L("Snippet"))
        let clipy = NSButton(title: L("Importa da Clipy…"), target: self, action: #selector(importFromClipy))
        clipy.bezelStyle = .rounded
        let header = NSStackView(views: [title, NSView(), clipy])
        header.orientation = .horizontal

        configure(foldersTable, rowHeight: 28) { [weak self] in self?.removeFolder() }
        configure(snippetsTable, rowHeight: 28) { [weak self] in self?.removeSnippet() }
        // Gli snippet si rinominano dal campo Titolo dell'editor, non con il doppio clic.
        snippetsTable.doubleAction = nil
        let foldersMenu = NSMenu()
        foldersMenu.delegate = self
        foldersTable.menu = foldersMenu

        folderActionsButton.title = "⋯"
        folderActionsButton.isBordered = false
        folderActionsButton.font = .systemFont(ofSize: 15)
        folderActionsButton.setAccessibilityLabel(L("Altre azioni"))
        folderActionsButton.target = self
        folderActionsButton.action = #selector(showFolderActions(_:))

        let foldersBox = listBox(Self.subtitle(L("Cartelle")), foldersTable,
                                 [barButton("+", #selector(addFolder)), barButton("−", #selector(removeFolder)), folderActionsButton])
        let snippetsBox = listBox(snippetsHeader, snippetsTable,
                                  [barButton("+", #selector(addSnippet)), barButton("−", #selector(removeSnippet))])

        titleField.placeholderString = L("Titolo")
        titleField.delegate = self
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        contentTextView.isRichText = false
        contentTextView.font = .systemFont(ofSize: 13)
        contentTextView.textContainerInset = NSSize(width: 4, height: 6)
        contentTextView.autoresizingMask = [.width]
        scroll.documentView = contentTextView
        let editor = NSStackView(views: [Self.subtitle(L("Titolo")), titleField, Self.subtitle(L("Contenuto")), scroll])
        editor.orientation = .vertical
        editor.alignment = .leading
        editor.spacing = 6
        editor.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        editor.setCustomSpacing(12, after: titleField)
        for view in [titleField, scroll] {
            view.widthAnchor.constraint(equalTo: editor.widthAnchor, constant: -28).isActive = true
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

        let page = NSStackView(views: [header, columns])
        page.orientation = .vertical
        page.alignment = .leading
        page.spacing = 14
        header.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
        columns.widthAnchor.constraint(equalTo: page.widthAnchor).isActive = true
        return page
    }

    // MARK: - Mattoni dell'interfaccia

    private static func title(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 20, weight: .bold)
        return label
    }

    private static func subtitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11.5)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    private static func roundedBox(_ inner: NSView) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.contentViewMargins = .zero
        inner.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(inner)
        if let container = box.contentView {
            NSLayoutConstraint.activate([
                inner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                inner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                inner.topAnchor.constraint(equalTo: container.topAnchor),
                inner.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
        return box
    }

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

    private func group(_ header: String?, _ rows: [NSView]) -> NSView {
        var views: [NSView] = []
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = NSBox()
                line.boxType = .separator
                views.append(line)
            }
            views.append(row)
        }
        let list = NSStackView(views: views)
        list.orientation = .vertical
        list.spacing = 0
        for view in views {
            view.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        let box = Self.roundedBox(list)
        guard let header else { return box }
        let label = NSTextField(labelWithString: header)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [label, box])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        box.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func row(_ title: String, _ subtitle: String?, _ control: NSView) -> NSView {
        row(title, label: subtitle.map { Self.subtitle($0) }, control)
    }

    private func row(_ title: String, label subtitleLabel: NSTextField?, _ control: NSView) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13)
        let texts = NSStackView(views: [titleLabel] + (subtitleLabel.map { [$0] } ?? []))
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [texts, spacer, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return row
    }

    private func configure(_ table: DeletableTableView, rowHeight: CGFloat, onDelete: @escaping () -> Void) {
        table.onDelete = onDelete
        table.addTableColumn(NSTableColumn(identifier: .init("col")))
        table.headerView = nil
        table.style = .inset
        table.rowHeight = rowHeight
        table.backgroundColor = .clear
        table.target = self
        table.doubleAction = #selector(beginRename(_:))
        table.registerForDraggedTypes([Self.rowDragType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.draggingDestinationFeedbackStyle = .gap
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
        let stack = NSStackView(views: [header, scroll, line, bar])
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
        pageSizeControl.selectedSegment = (pagePresets.firstIndex(of: host.textPageSize) ?? -1) + 1
        foldersTable.reloadData()
        snippetsTable.reloadData()
        refreshSnippetsHeader()
        clearEditor()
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
        titleField.stringValue = ""
        contentTextView.string = ""
        updateEditorEnabled(false)
    }

    private func updateEditorEnabled(_ enabled: Bool) {
        titleField.isEnabled = enabled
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
        titleField.stringValue = snippet.title
        contentTextView.string = snippet.content
        updateEditorEnabled(true)
    }

    /// Salva l'editor corrente sul modello (auto-salvataggio prima di cambiare selezione).
    private func commitEditor() {
        guard let f = editingFolder, let s = editingSnippet else { return }
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        snippets.updateSnippet(folderIndex: f, snippetIndex: s, title: title, content: contentTextView.string)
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

    @objc private func autoUpdateChanged() { host?.autoUpdateEnabled = autoUpdateSwitch.state == .on }

    /// 0 = tutti i testi in un'unica lista.
    @objc private func pageSizeChanged() {
        let index = pageSizeControl.selectedSegment
        host?.textPageSize = index > 0 ? pagePresets[index - 1] : 0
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
            self.foldersTable.reloadData()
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
        reload(foldersTable, selecting: index)
        reload(snippetsTable, selecting: last)
        populateEditor(folderIndex: index, snippetIndex: last)
        window?.makeFirstResponder(titleField)
    }

    @objc private func removeSnippet() {
        guard let folder = selectedFolder, snippetsTable.selectedRow >= 0 else { return }
        let row = snippetsTable.selectedRow
        clearEditor()
        snippets.deleteSnippet(folderIndex: folder, snippetIndex: row)
        reload(foldersTable, selecting: folder)
        snippetsTable.reloadData()
        refreshSnippetsHeader()
    }

    @objc private func showFolderActions(_ sender: NSButton) {
        let menu = NSMenu()
        fillFolderActions(menu, folder: selectedFolder)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    /// Azioni sulla cartella: dal pulsante ⋯ e dal clic destro sulla cartella.
    private func fillFolderActions(_ menu: NSMenu, folder: Int?) {
        menu.removeAllItems()
        guard let folder, snippets.folders.indices.contains(folder) else {
            let none = NSMenuItem(title: L("Seleziona prima una cartella."), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
            return
        }
        func item(_ title: String, _ action: Selector, enabled: Bool = true) {
            let entry = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: "")
            entry.target = self
            entry.tag = folder
            menu.addItem(entry)
        }
        let hasHotKey = snippets.folders[folder].hotKeyCode != nil
        item(L("Rinomina"), #selector(renameFolderAction(_:)))
        item(L("Imposta scorciatoia…"), #selector(setFolderHotKeyAction(_:)))
        item(L("Rimuovi scorciatoia"), #selector(removeFolderHotKeyAction(_:)), enabled: hasHotKey)
        menu.addItem(.separator())
        item(L("Sposta su"), #selector(moveFolderUpAction(_:)), enabled: folder > 0)
        item(L("Sposta giù"), #selector(moveFolderDownAction(_:)), enabled: folder < snippets.folders.count - 1)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let row = foldersTable.clickedRow
        if row >= 0, row != foldersTable.selectedRow {
            foldersTable.selectRowIndexes([row], byExtendingSelection: false)
        }
        fillFolderActions(menu, folder: row >= 0 ? row : selectedFolder)
    }

    @objc private func renameFolderAction(_ sender: NSMenuItem) { startRename(in: foldersTable, row: sender.tag) }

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
        alert.informativeText = L("Clicca il pulsante e premi la combinazione. Esc annulla.")
        alert.accessoryView = recorder
        alert.addButton(withTitle: L("Fatto"))
        alert.addButton(withTitle: L("Annulla"))
        guard alert.runModal() == .alertFirstButtonReturn, let picked else { return }
        snippets.setFolderHotKey(at: index, keyCode: picked.0, modifiers: picked.1)
        reload(foldersTable, selecting: index)
    }

    @objc private func removeFolderHotKeyAction(_ sender: NSMenuItem) {
        snippets.setFolderHotKey(at: sender.tag, keyCode: nil, modifiers: nil)
        reload(foldersTable, selecting: sender.tag)
    }

    @objc private func moveFolderUpAction(_ sender: NSMenuItem) { moveFolder(from: sender.tag, to: sender.tag - 1) }
    @objc private func moveFolderDownAction(_ sender: NSMenuItem) { moveFolder(from: sender.tag, to: sender.tag + 1) }

    /// Sposta una cartella e mantiene selezionata la cartella spostata.
    private func moveFolder(from source: Int, to destination: Int) {
        guard snippets.folders.indices.contains(destination), destination != source else { return }
        commitEditor()
        snippets.moveFolder(from: source, to: destination)
        clearEditor()
        reload(foldersTable, selecting: destination)
        snippetsTable.reloadData()
    }

    /// Sposta uno snippet nella cartella selezionata e lo mantiene selezionato.
    private func moveSnippet(from source: Int, to destination: Int) {
        guard let folder = selectedFolder,
              snippets.folders[folder].snippets.indices.contains(destination),
              destination != source else { return }
        commitEditor()
        snippets.moveSnippet(folderIndex: folder, from: source, to: destination)
        clearEditor()
        reload(snippetsTable, selecting: destination)
    }

    // MARK: - Rinomina con doppio clic

    @objc private func beginRename(_ sender: NSTableView) {
        startRename(in: sender, row: sender.clickedRow)
    }

    private func startRename(in table: NSTableView, row: Int) {
        guard row >= 0, let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView,
              let field = cell.textField else { return }
        field.isEditable = true
        field.delegate = self
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === titleField {
            commitEditor()
            if let row = editingSnippet { reload(snippetsTable, selecting: row) }
            return
        }
        field.isEditable = false
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let row = rowOf(field, in: foldersTable) {
            if !text.isEmpty { snippets.renameFolder(at: row, to: text) }
            reload(foldersTable, selecting: row)
            refreshSnippetsHeader()
        } else if let row = rowOf(field, in: snippetsTable), let folder = selectedFolder,
                  snippets.folders[folder].snippets.indices.contains(row) {
            if !text.isEmpty {
                let content = snippets.folders[folder].snippets[row].content
                snippets.updateSnippet(folderIndex: folder, snippetIndex: row, title: text, content: content)
            }
            reload(snippetsTable, selecting: row)
            populateEditor(folderIndex: folder, snippetIndex: row)
        }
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
        let cell = Self.cell(in: tableView, id: "snippet", detail: false)
        cell.textField?.stringValue = snippet.title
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

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                   proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard dropOperation == .above, (info.draggingSource as? NSTableView) === tableView else { return [] }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
                   row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let source = Int(info.draggingPasteboard.pasteboardItems?.first?.string(forType: Self.rowDragType) ?? "") else {
            return false
        }
        // `row` è l'indice di inserimento: se si sposta in basso va corretto di uno.
        let destination = row > source ? row - 1 : row
        if tableView === foldersTable {
            moveFolder(from: source, to: destination)
        } else {
            moveSnippet(from: source, to: destination)
        }
        return true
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

/// Tabella che elimina la riga selezionata con Backspace o Canc.
final class DeletableTableView: NSTableView {
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        // 51 = backspace, 117 = canc.
        if (event.keyCode == 51 || event.keyCode == 117), selectedRow >= 0 {
            onDelete?()
            return
        }
        super.keyDown(with: event)
    }
}
