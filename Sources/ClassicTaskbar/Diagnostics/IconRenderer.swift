import AppKit

/// `--render-icon <dir.iconset>`: draws the app icon (a dark tile with a little taskbar)
/// at every size `iconutil` expects. Used by scripts/build-app.sh, so the repo carries no
/// binary art.
@MainActor
enum IconRenderer {
    static func renderIconset(to path: String) -> Int32 {
        let dir = URL(fileURLWithPath: path)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for base in [16, 32, 128, 256, 512] {
                for scale in [1, 2] {
                    let px = base * scale
                    let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                    try png(size: px).write(to: dir.appendingPathComponent(name))
                }
            }
            return 0
        } catch {
            FileHandle.standardError.write("icon render failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }

    private static func png(size px: Int) throws -> Data {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    private static func draw(in rect: NSRect) {
        let s = rect.width
        // macOS icon grid: ~10% margin, continuous-ish rounded square.
        let tile = rect.insetBy(dx: s * 0.1, dy: s * 0.1)
        let radius = tile.width * 0.22
        let path = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)
        NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.24, blue: 0.32, alpha: 1),
                   ending: NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 1))?.draw(in: path, angle: -90)

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        // The bar.
        let barH = tile.height * 0.2
        let bar = NSRect(x: tile.minX, y: tile.minY, width: tile.width, height: barH)
        NSColor(calibratedWhite: 0.02, alpha: 0.92).setFill()
        bar.fill()
        // Buttons: a start glyph and three app squares, the second one "active".
        let unit = barH * 0.42
        let y = bar.midY - unit / 2
        var x = tile.minX + tile.width * 0.1
        NSColor.white.setFill()
        let dot = unit / 3.4
        for r in 0..<3 { for c in 0..<3 {
            NSRect(x: x + CGFloat(c) * (dot + dot * 0.2), y: y + CGFloat(r) * (dot + dot * 0.2), width: dot, height: dot).fill()
        } }
        x += unit * 2.1
        let colors: [NSColor] = [.systemTeal, .systemOrange, .systemPurple]
        for (i, color) in colors.enumerated() {
            let r = NSRect(x: x, y: y, width: unit, height: unit)
            if i == 1 {
                NSColor(calibratedWhite: 1, alpha: 0.16).setFill()
                NSRect(x: r.minX - unit * 0.35, y: bar.minY, width: unit * 1.7, height: barH).fill()
            }
            color.setFill()
            NSBezierPath(roundedRect: r, xRadius: unit * 0.2, yRadius: unit * 0.2).fill()
            NSColor(srgbRed: 0.45, green: 0.75, blue: 1, alpha: 1).setFill()
            let w = i == 1 ? unit * 1.7 : unit * 1.1
            NSRect(x: r.midX - w / 2, y: bar.minY, width: w, height: max(1, barH * 0.07)).fill()
            x += unit * 1.9
        }
        // A window above the bar.
        let win = NSRect(x: tile.minX + tile.width * 0.16, y: bar.maxY + tile.height * 0.12, width: tile.width * 0.68, height: tile.height * 0.46)
        NSColor(calibratedWhite: 1, alpha: 0.9).setFill()
        NSBezierPath(roundedRect: win, xRadius: s * 0.02, yRadius: s * 0.02).fill()
        NSColor(srgbRed: 0.25, green: 0.55, blue: 0.95, alpha: 1).setFill()
        NSRect(x: win.minX, y: win.maxY - win.height * 0.16, width: win.width, height: win.height * 0.16).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
