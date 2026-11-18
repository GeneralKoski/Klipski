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

    /// Punto sullo schermo (coordinate AppKit) subito sotto il cursore di testo dell'app in primo piano.
    /// nil se manca il permesso Accessibilità o se l'app non dichiara dove si trova il cursore.
    static func caretLocation() -> NSPoint? {
        guard isTrusted, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, range, &bounds) == .success,
              let bounds, CFGetTypeID(bounds) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        // Alcune app (es. Terminale) rispondono con un rettangolo vuoto: non è una posizione valida.
        guard AXValueGetValue(bounds as! AXValue, .cgRect, &rect), rect.height > 0,
              let primary = NSScreen.screens.first else { return nil }
        // L'Accessibilità misura dall'angolo in alto a sinistra dello schermo principale, AppKit da quello in basso.
        let point = NSPoint(x: rect.minX, y: primary.frame.maxY - rect.maxY)
        guard NSScreen.screens.contains(where: { $0.frame.contains(point) }) else { return nil }
        return point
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
