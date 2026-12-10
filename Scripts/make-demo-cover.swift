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

let size = NSSize(width: 512, height: 512)
let image = NSImage(size: size, flipped: false) { rect in
    guard let context = NSGraphicsContext.current?.cgContext else { return false }

    let background = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(hex: 0x111D18).cgColorSRGB,
            NSColor(hex: 0x050608).cgColorSRGB
        ] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 256, y: 512),
        end: CGPoint(x: 256, y: 0),
        options: []
    )

    context.saveGState()
    context.setShadow(
        offset: .zero,
        blur: 90,
        color: NSColor(hex: 0x1ED760).withAlphaComponent(0.35).cgColorSRGB
    )
    context.setFillColor(NSColor(hex: 0x1ED760).withAlphaComponent(0.16).cgColorSRGB)
    context.fillEllipse(in: CGRect(x: 96, y: 96, width: 320, height: 320))
    context.restoreGState()

    let pill = CGPath(
        roundedRect: CGRect(x: 70, y: 176, width: 372, height: 160),
        cornerWidth: 80,
        cornerHeight: 80,
        transform: nil
    )
    context.addPath(pill)
    context.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColorSRGB)
    context.setLineWidth(2)
    context.strokePath()

    let bars: [(CGFloat, CGFloat, CGFloat)] = [
        (176, 246, 84),
        (232, 156, 200),
        (288, 206, 126)
    ]
    for (x, y, height) in bars {
        let bar = CGPath(
            roundedRect: CGRect(x: x, y: y, width: 48, height: height),
            cornerWidth: 24,
            cornerHeight: 24,
            transform: nil
        )
        context.addPath(bar)
        context.setFillColor(NSColor(hex: 0x1ED760).cgColorSRGB)
        context.fillPath()
    }

    _ = rect
    return true
}

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let jpeg = rep.representation(
        using: NSBitmapImageRep.FileType.jpeg,
        properties: [.compressionFactor: 0.9]
      ) else {
    fputs("could not render demo cover\n", stderr)
    exit(1)
}

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/DemoCover.jpg"
let url = URL(fileURLWithPath: output)
try? FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try jpeg.write(to: url)
print(url.path)
