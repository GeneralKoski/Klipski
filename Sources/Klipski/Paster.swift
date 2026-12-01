import AppKit
import ApplicationServices

enum Paster {
    /// Verifica (ed eventualmente richiede con prompt di sistema) il permesso Accessibilità.
    @discardableResult
    static func ensureAccessibility(prompt: Bool) -> Bool {
        let key = "AXTrustedCheckOptionPrompt"
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    private static let chromiumBrowsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "com.microsoft.edgemac", "com.brave.Browser", "company.thebrowser.Browser", "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera"
    ]

    /// Chrome e le app Electron (Slack, Teams...) non dicono dov'è il cursore finché non si accende la loro
    /// accessibilità, e l'albero ci mette un attimo a formarsi: per questo si accende quando l'app passa in primo piano.
    static func enableAccessibility(of app: NSRunningApplication) {
        guard isTrusted else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if let id = app.bundleIdentifier, chromiumBrowsers.contains(id) {
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    /// Punto sullo schermo (coordinate AppKit) subito sotto il cursore di testo dell'app in primo piano,
    /// o sotto il campo di testo se l'app non dà la posizione del cursore.
    /// nil se manca il permesso Accessibilità o se l'app non dichiara né cursore né campo.
    static func caretLocation() -> NSPoint? {
        guard isTrusted, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        guard let rect = caretRect(of: element) ?? smallFieldRect(of: element),
              let primary = NSScreen.screens.first else { return nil }
        // L'Accessibilità misura dall'angolo in alto a sinistra dello schermo principale, AppKit da quello in basso.
        let point = NSPoint(x: rect.minX, y: primary.frame.maxY - rect.maxY)
        guard NSScreen.screens.contains(where: { $0.frame.contains(point) }) else { return nil }
        return point
    }

    private static func caretRect(of element: AXUIElement) -> CGRect? {
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, range, &bounds) == .success,
              let bounds, CFGetTypeID(bounds) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        // Alcune app (Terminale, Slack a campo vuoto) rispondono con un rettangolo vuoto: non è una posizione valida.
        guard AXValueGetValue(bounds as! AXValue, .cgRect, &rect), rect.height > 0 else { return nil }
        return rect
    }

    /// Cornice del campo, solo se è una casella di testo: un'area grande come il Terminale lascia il menu al mouse.
    private static func smallFieldRect(of element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent),
              extent.height > 0, extent.height <= 120 else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    /// Simula un tasto senza modificatori (anche se l'utente tiene ancora premuti quelli della scorciatoia).
    static func pressKey(_ keyCode: CGKeyCode) {
        guard isTrusted else { return }
        let source = CGEventSource(stateID: .privateState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
            event?.flags = []
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Simula Cmd+V. Non fa nulla se manca il permesso Accessibilità.
    static func paste() {
        guard isTrusted else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
