import AppKit

// Genera lo sfondo della finestra del DMG (660x400 punti) a 1x e 2x.
// Uso: swift Tools/generate_dmg_background.swift Resources/dmg
// Le posizioni delle icone stanno in Tools/dmg_settings.py: se cambiano lì, vanno cambiate anche qui.

let width = 660.0
let height = 400.0
let appCenter = NSPoint(x: 170, y: 165)
let applicationsCenter = NSPoint(x: 490, y: 165)

func draw() {
    // Sfondo chiaro: con un'immagine di sfondo il Finder scrive i nomi in nero anche col tema scuro.
    NSGradient(colors: [
        NSColor(srgbRed: 0.97, green: 0.97, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 0.89, green: 0.87, blue: 0.98, alpha: 1)
    ])!.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

    let y = height - appCenter.y
    let start = appCenter.x + 92
    let end = applicationsCenter.x - 92
    let arrow = NSBezierPath()
    arrow.lineWidth = 7
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: start, y: y))
    arrow.line(to: NSPoint(x: end, y: y))
    arrow.move(to: NSPoint(x: end - 24, y: y + 24))
    arrow.line(to: NSPoint(x: end, y: y))
    arrow.line(to: NSPoint(x: end - 24, y: y - 24))
    NSColor(srgbRed: 0.45, green: 0.35, blue: 0.92, alpha: 1).setStroke()
    arrow.stroke()
}

let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
for scale in [1.0, 2.0] {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!.retagging(with: .sRGB)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "background.png" : "background@2x.png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
}
