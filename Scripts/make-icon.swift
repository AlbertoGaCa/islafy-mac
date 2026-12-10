import AppKit
import Foundation

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    var cgColorSRGB: CGColor {
        (usingColorSpace(.sRGB) ?? self).cgColor
    }
}

let output = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "assets/icon-1024.png"

let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size, flipped: false) { rect in
    guard let context = NSGraphicsContext.current?.cgContext else { return false }
    context.setShouldAntialias(true)

    // Background
    let background = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(
        roundedRect: background,
        cornerWidth: 186,
        cornerHeight: 186,
        transform: nil
    )
    context.saveGState()
    context.addPath(path)
    context.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(hex: 0x191922).cgColorSRGB,
            NSColor(hex: 0x07070A).cgColorSRGB
        ] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: []
    )
    context.restoreGState()

    context.addPath(path)
    context.setStrokeColor(NSColor.white.withAlphaComponent(0.08).cgColorSRGB)
    context.setLineWidth(6)
    context.strokePath()

    // Soft green glow under the pill
    context.saveGState()
    context.setShadow(
        offset: .zero,
        blur: 80,
        color: NSColor(hex: 0x1ED760).withAlphaComponent(0.35).cgColorSRGB
    )
    let glow = CGPath(
        roundedRect: CGRect(x: 212, y: 438, width: 600, height: 148),
        cornerWidth: 74,
        cornerHeight: 74,
        transform: nil
    )
    context.addPath(glow)
    context.setFillColor(NSColor(hex: 0x1ED760).cgColorSRGB)
    context.fillPath()
    context.restoreGState()

    // Green pill
    let pill = CGRect(x: 212, y: 452, width: 600, height: 120)
    let pillPath = CGPath(
        roundedRect: pill,
        cornerWidth: 60,
        cornerHeight: 60,
        transform: nil
    )
    context.addPath(pillPath)
    context.setFillColor(NSColor(hex: 0x1ED760).cgColorSRGB)
    context.fillPath()

    // Equalizer bars in the pill
    let bars: [(CGFloat, CGFloat)] = [(432, 64), (492, 96), (552, 76)]
    for (x, height) in bars {
        let bar = CGRect(
            x: x,
            y: 512 - height / 2,
            width: 32,
            height: height
        )
        let barPath = CGPath(
            roundedRect: bar,
            cornerWidth: 16,
            cornerHeight: 16,
            transform: nil
        )
        context.addPath(barPath)
        context.setFillColor(NSColor(hex: 0x061006).cgColorSRGB)
        context.fillPath()
    }

    _ = rect
    return true
}

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else {
    fputs("could not render icon\n", stderr)
    exit(1)
}

let url = URL(fileURLWithPath: output)
try? FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: url)
print(url.path)
