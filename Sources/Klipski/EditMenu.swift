import AppKit

/// Menu principale con le sole voci di modifica. L'app sta nella barra dei menu e non lo mostra mai, ma è da qui
/// che macOS fa passare ⌘X, ⌘C, ⌘V e ⌘A nei campi di testo: senza, funziona solo il clic destro.
enum EditMenu {
    static func make() -> NSMenu {
        let edit = NSMenu()
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return main
    }
}
