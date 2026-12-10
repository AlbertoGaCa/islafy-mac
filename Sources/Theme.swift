import AppKit

enum Theme {
    static let background = NSColor(srgbHex: 0x0A0A0E)
    static let text = NSColor(srgbHex: 0xF4F4F7)
    static let muted = NSColor(srgbHex: 0x9A9AA6)
    static let faint = NSColor(srgbHex: 0x6B6B76)
    static let accent = NSColor(srgbHex: 0x1ED760)
    static let border = NSColor.white

    static func color(_ hex: UInt32, _ alpha: CGFloat) -> NSColor {
        NSColor(srgbHex: hex).withAlphaComponent(alpha)
    }

    static func mix(_ first: NSColor, _ second: NSColor, _ amount: CGFloat) -> NSColor {
        let a = first.usingColorSpace(.sRGB) ?? first
        let b = second.usingColorSpace(.sRGB) ?? second
        let t = min(max(amount, 0), 1)
        return NSColor(
            srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
            green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
            blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
            alpha: a.alphaComponent + (b.alphaComponent - a.alphaComponent) * t
        )
    }

    static func font(_ size: CGFloat, weight: Int) -> NSFont {
        switch weight {
        case 500: return .systemFont(ofSize: size, weight: .medium)
        case 600: return .systemFont(ofSize: size, weight: .semibold)
        case 700: return .systemFont(ofSize: size, weight: .bold)
        case 800: return .systemFont(ofSize: size, weight: .heavy)
        default: return .systemFont(ofSize: size, weight: .regular)
        }
    }
}

extension NSColor {
    convenience init(srgbHex hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    var cg: CGColor {
        (usingColorSpace(.sRGB) ?? self).cgColor
    }
}
