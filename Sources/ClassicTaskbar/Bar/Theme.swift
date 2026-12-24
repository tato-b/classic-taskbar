import AppKit

/// Win10 dark-theme colors and metrics.
enum Theme {
    static let darkAppearance = NSAppearance(named: .darkAqua)

    /// Tint laid over the blur so the bar reads as near-black, like the Win10 dark taskbar.
    static let barTint = NSColor(calibratedWhite: 0.05, alpha: 0.78)
    static let flyoutTint = NSColor(calibratedWhite: 0.12, alpha: 0.86)
    static let cardBackground = NSColor(calibratedWhite: 1, alpha: 0.06)
    static let cardHover = NSColor(calibratedWhite: 1, alpha: 0.14)

    static let hover = NSColor(calibratedWhite: 1, alpha: 0.10)
    static let pressed = NSColor(calibratedWhite: 1, alpha: 0.06)
    static let activeBackground = NSColor(calibratedWhite: 1, alpha: 0.15)
    static let activeHover = NSColor(calibratedWhite: 1, alpha: 0.21)
    static let stackSeparator = NSColor(calibratedWhite: 0, alpha: 0.45)

    static let text = NSColor.white
    static let secondaryText = NSColor(calibratedWhite: 1, alpha: 0.65)
    static let glyph = NSColor.white

    /// The running-app underline: the user's accent color, lightened like Win10's.
    static var accent: NSColor {
        let base = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return base.blended(withFraction: 0.35, of: .white) ?? base
    }

    static var accentSolid: NSColor { NSColor.controlAccentColor }

    static let underlineHeight: CGFloat = 2
    static let barFont = NSFont.systemFont(ofSize: 12)
    static let clockFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
}

extension NSImage {
    /// A white monochrome SF Symbol at the given point size.
    static func glyph(_ name: String, size: CGFloat = 15, weight: NSFont.Weight = .regular, variableValue: Double? = nil) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(.init(paletteColors: [Theme.glyph]))
        let base: NSImage?
        if let v = variableValue {
            base = NSImage(systemSymbolName: name, variableValue: v, accessibilityDescription: nil)
        } else {
            base = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        }
        return base?.withSymbolConfiguration(config)
    }
}

/// App icons, cached per path.
@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(forPath path: String?, bundleID: String? = nil) -> NSImage {
        let key = path ?? bundleID ?? "?"
        if let img = cache[key] { return img }
        var img: NSImage
        if let path, FileManager.default.fileExists(atPath: path) {
            img = NSWorkspace.shared.icon(forFile: path)
        } else if let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            img = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            img = NSWorkspace.shared.icon(for: .application)
        }
        cache[key] = img
        return img
    }
}

/// A view that fills itself with a color (and optional 1 px border) in draw(_:), so it also
/// shows up in offscreen renders, unlike layer background colors.
final class FillView: NSView {
    var color: NSColor { didSet { needsDisplay = true } }
    var borderColor: NSColor? { didSet { needsDisplay = true } }

    init(color: NSColor, borderColor: NSColor? = nil) {
        self.color = color
        self.borderColor = borderColor
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
        if let borderColor {
            borderColor.setStroke()
            NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
    }
}
