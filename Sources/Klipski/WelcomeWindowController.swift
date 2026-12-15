import AppKit

/// Finestra del primo avvio: dice dove trovare Klipski e raccoglie scorciatoia, permesso e avvio al login.
@MainActor
final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private weak var host: SettingsHost?
    private let hotKeyRecorder = HotKeyRecorderButton()
    private let permissionLabel = WelcomeWindowController.subtitle("")
    private let permissionButton = NSButton()
    private let loginSwitch = NSSwitch()
    private var permissionTimer: Timer?

    init(host: SettingsHost) {
        self.host = host
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = L("Benvenuto in Klipski")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        super.init(window: window)
        window.delegate = self
        buildUI()
        window.center()
        refreshPermission()
        // macOS non avvisa quando il permesso viene concesso: si ricontrolla finché la finestra è aperta.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermission() }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildUI() {
        guard let host, let content = window?.contentView else { return }

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let intro = NSTextField(wrappingLabelWithString: L("Klipski vive nella barra dei menu: cerca la K in alto a destra."))
        intro.alignment = .center
        intro.textColor = .secondaryLabelColor

        hotKeyRecorder.bezelStyle = .rounded
        hotKeyRecorder.setHotKey(keyCode: host.hotKeyCode, modifiers: host.hotKeyModifiers)
        hotKeyRecorder.onCapture = { [weak self] code, mods in self?.host?.setHotKey(keyCode: code, modifiers: mods) }
        permissionButton.title = L("Concedi…")
        permissionButton.bezelStyle = .rounded
        permissionButton.target = self
        permissionButton.action = #selector(askPermission)
        loginSwitch.state = host.launchAtLogin ? .on : .off
        loginSwitch.target = self
        loginSwitch.action = #selector(loginChanged)

        let options = group(nil, [
            row(L("Scorciatoia per aprire il menu"), L("Clicca e premi la combinazione, Esc annulla"), hotKeyRecorder),
            row(L("Incolla automaticamente"), label: permissionLabel, permissionButton),
            row(L("Avvia al login"), nil, loginSwitch)
        ])
        let start = NSButton(title: L("Inizia"), target: self, action: #selector(finish))
        start.bezelStyle = .rounded
        start.controlSize = .large
        start.keyEquivalent = "\r"

        let stack = NSStackView(views: [icon, Self.title(L("Benvenuto in Klipski")), intro, options, start])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.setCustomSpacing(20, after: intro)
        stack.setCustomSpacing(20, after: options)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 80),
            icon.heightAnchor.constraint(equalToConstant: 80),
            intro.widthAnchor.constraint(equalTo: stack.widthAnchor),
            options.widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.widthAnchor.constraint(equalToConstant: 424),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 36),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])
    }

    private func refreshPermission() {
        let granted = Paster.isTrusted
        permissionLabel.stringValue = granted ? "● " + L("Permesso Accessibilità concesso") : L("Serve il permesso Accessibilità di macOS")
        permissionLabel.textColor = granted ? .systemGreen : .secondaryLabelColor
        permissionButton.isHidden = granted
    }

    @objc private func askPermission() {
        Paster.ensureAccessibility(prompt: true)
    }

    @objc private func loginChanged() {
        host?.launchAtLogin = loginSwitch.state == .on
        loginSwitch.state = host?.launchAtLogin == true ? .on : .off
    }

    @objc private func finish() {
        close()
    }

    func windowWillClose(_ notification: Notification) {
        permissionTimer?.invalidate()
    }
}
