import AppKit
import CoreGraphics

struct IslandTrackView {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var playing: Bool = false
    var spotify: Bool = false
}

struct IslandLyricLine {
    let at: Double
    let text: String
}

struct IslandLyricsView {
    var key: String = ""
    var lines: [IslandLyricLine] = []
    var plain: [String] = []
    var loading: Bool = false
    var found: Bool = false
    var attempted: Bool = false
    var error: String?

    func lineIndex(position: Double, duration: Double) -> Int? {
        if !lines.isEmpty {
            return lines.lastIndex(where: { $0.at <= position + 0.25 }) ?? 0
        }
        if !plain.isEmpty {
            let progress: Double
            if duration > 0 {
                progress = min(max(position / duration, 0), 1)
            } else {
                progress = 0
            }
            return min(Int(progress * Double(plain.count)), max(plain.count - 1, 0))
        }
        return nil
    }
}

final class IslandView: NSView {
    weak var controller: IslandController?

    var anim: CGFloat = 0
    var lyricsOpen = false
    var volume: CGFloat = 0.6
    var levelPhase: CGFloat = 0
    var track = IslandTrackView()
    var cover: CGImage?
    var lyrics = IslandLyricsView()
    var position: Double = 0
    var duration: Double = 0
    var toast: (message: String, at: Date)?
    var cardTopInset: CGFloat = IslandMetrics.cardTop

    var snapshotMode = false
    var snapshotBackground = true

    private var symbolCache: [String: NSImage] = [:]
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        canDrawConcurrently = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    var currentLayout: IslandLayout {
        IslandLayout(anim: anim, lyricsOpen: lyricsOpen)
    }

    var cardOrigin: CGPoint {
        let layout = currentLayout
        if snapshotMode {
            return CGPoint(
                x: (bounds.width - layout.card.width) / 2,
                y: IslandMetrics.cardTop
            )
        }
        return CGPoint(
            x: (bounds.width - layout.card.width) / 2,
            y: cardTopInset
        )
    }

    func cardLocalPoint(from viewPoint: CGPoint) -> CGPoint {
        let origin = cardOrigin
        return CGPoint(x: viewPoint.x - origin.x, y: viewPoint.y - origin.y)
    }

    func isInsideCard(_ viewPoint: CGPoint) -> Bool {
        currentLayout.card.contains(cardLocalPoint(from: viewPoint))
    }

    func control(at viewPoint: CGPoint) -> IslandControl? {
        let layout = currentLayout
        let point = cardLocalPoint(from: viewPoint)
        guard layout.card.contains(point) else { return nil }
        if layout.cover.contains(point) {
            return .cover
        }
        if islandExpanded(anim: anim) {
            if layout.back.contains(point) && lyricsOpen {
                return .back
            }
            if layout.play.contains(point) {
                return .play
            }
            if layout.previous.contains(point) {
                return .previous
            }
            if layout.next.contains(point) {
                return .next
            }
            if layout.like.contains(point) {
                return .like
            }
            if layout.volume.insetBy(dx: -12, dy: -10).contains(point) {
                return .volume
            }
            if layout.lyricsButton.contains(point) {
                return .lyrics
            }
        }
        return .background
    }

    func isInteractive(_ control: IslandControl?) -> Bool {
        switch control {
        case .cover, .previous, .play, .next, .like, .lyrics, .back:
            return true
        default:
            return false
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if snapshotMode && snapshotBackground {
            context.setFillColor(NSColor.black.cgColor)
            context.fill(bounds)
        } else if !snapshotMode {
            context.clear(bounds)
        }

        let layout = currentLayout
        let origin = cardOrigin
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)

        let halo = CGRect(
            x: layout.card.minX - 3,
            y: layout.card.minY + 1,
            width: layout.card.width + 6,
            height: layout.card.height + 5
        )
        fillRounded(halo, radius: 30, color: Theme.color(0x000000, 0.22))

        fillRounded(layout.card, radius: 28, color: Theme.color(0x0A0A0E, 0.96))
        strokeRounded(layout.card, radius: 28, color: Theme.color(0xFFFFFF, 0.10), width: 1)

        if islandExpanded(anim: anim) {
            drawExpanded(layout)
        } else {
            drawCollapsed(layout)
        }

        if let toast, Date().timeIntervalSince(toast.at) < 2.6 {
            drawToast(toast.message, layout: layout)
        }

        context.restoreGState()
    }

    private func drawCollapsed(_ layout: IslandLayout) {
        drawCover(layout.cover, radius: 8)

        let textX = layout.card.minX + 50
        let textWidth = max(20, layout.card.maxX - textX - 46)
        drawText(
            track.title.isEmpty ? "Sin reproducir" : track.title,
            in: CGRect(x: textX, y: layout.card.minY + 4, width: textWidth, height: 17),
            size: 12.2,
            weight: 600,
            alignment: .left,
            color: Theme.color(0xF4F4F7, 0.96)
        )
        drawText(
            track.artist.isEmpty ? "Spotify" : track.artist,
            in: CGRect(x: textX, y: layout.card.minY + 20, width: textWidth, height: 13),
            size: 10.2,
            weight: 400,
            alignment: .left,
            color: Theme.color(0x9A9AA6, 0.88)
        )

        drawLevel(layout)
    }

    private func drawLevel(_ layout: IslandLayout) {
        let base = layout.card.maxX - 28
        let centerY = layout.card.minY + layout.card.height / 2
        if track.playing {
            for (index, offset) in [CGFloat(0), 1.5, 3.0].enumerated() {
                let wave = CGFloat(sin(Double(levelPhase + offset)))
                let height = 6 + (wave * 0.5 + 0.5) * 10
                fillRounded(
                    CGRect(x: base + CGFloat(index) * 6, y: centerY - height / 2, width: 3, height: height),
                    radius: 1.5,
                    color: Theme.color(0x1ED760, 0.95)
                )
            }
        } else {
            let x = base + 1
            fillRounded(
                CGRect(x: x, y: centerY - 6, width: 3, height: 12),
                radius: 1.5,
                color: Theme.color(0x9A9AA6, 0.8)
            )
            fillRounded(
                CGRect(x: x + 5, y: centerY - 6, width: 3, height: 12),
                radius: 1.5,
                color: Theme.color(0x9A9AA6, 0.8)
            )
        }
    }

    private func drawExpanded(_ layout: IslandLayout) {
        drawCover(layout.cover, radius: 16)
        fillRounded(layout.grip, radius: 2, color: Theme.color(0xFFFFFF, 0.18))

        let textX = layout.cover.maxX + 14
        let textWidth = max(40, layout.card.maxX - textX - 18)

        if lyricsOpen {
            drawText(
                track.title.isEmpty ? "Sin reproducir" : track.title,
                in: CGRect(x: textX, y: layout.card.minY + 13, width: max(20, textWidth - 36), height: 18),
                size: 12.5,
                weight: 600,
                alignment: .left,
                color: Theme.color(0xF4F4F7, 0.96)
            )
            drawText(
                track.artist.isEmpty ? "Spotify" : track.artist,
                in: CGRect(x: textX, y: layout.card.minY + 31, width: max(20, textWidth - 36), height: 14),
                size: 10.2,
                weight: 400,
                alignment: .left,
                color: Theme.color(0x9A9AA6, 0.9)
            )
            drawSymbol(
                "chevron.left",
                in: layout.back,
                pointSize: 13,
                weight: .regular,
                color: Theme.color(0x9A9AA6, 0.85)
            )

            drawLyrics(layout: layout, baseY: layout.card.minY + 70)

            drawText(
                "Clic en la portada para abrir Spotify",
                in: CGRect(
                    x: layout.card.minX + 18,
                    y: layout.card.maxY - 22,
                    width: layout.card.width - 36,
                    height: 14
                ),
                size: 9.4,
                weight: 400,
                alignment: .center,
                color: Theme.color(0x6B6B76, 0.7)
            )
            return
        }

        drawText(
            track.title.isEmpty ? "Sin reproducir" : track.title,
            in: CGRect(x: textX, y: layout.card.minY + 17, width: textWidth, height: 22),
            size: 15,
            weight: 700,
            alignment: .left,
            color: Theme.color(0xF4F4F7, 0.98)
        )
        drawText(
            track.artist.isEmpty ? "Spotify" : track.artist,
            in: CGRect(x: textX, y: layout.card.minY + 41, width: textWidth, height: 17),
            size: 11.6,
            weight: 400,
            alignment: .left,
            color: Theme.color(0x9A9AA6, 0.92)
        )
        drawText(
            track.album.isEmpty ? "macOS media session" : track.album,
            in: CGRect(x: textX, y: layout.card.minY + 60, width: textWidth, height: 15),
            size: 9.8,
            weight: 400,
            alignment: .left,
            color: Theme.color(0x6B6B76, 0.88)
        )

        line(
            from: CGPoint(x: layout.card.minX + 18, y: layout.card.minY + 92),
            to: CGPoint(x: layout.card.maxX - 18, y: layout.card.minY + 92),
            color: Theme.color(0xFFFFFF, 0.07),
            width: 1
        )

        fillCircle(
            center: CGPoint(x: layout.play.midX, y: layout.play.midY),
            radius: 20,
            color: Theme.color(0x1ED760, 0.96)
        )
        drawSymbol(
            track.playing ? "pause.fill" : "play.fill",
            in: layout.play.offsetBy(dx: 0, dy: 1),
            pointSize: 13.5,
            weight: .medium,
            color: Theme.color(0x061006, 0.95)
        )
        drawSymbol(
            "backward.end.fill",
            in: layout.previous,
            pointSize: 14.5,
            weight: .light,
            color: Theme.color(0x9A9AA6, 0.9)
        )
        drawSymbol(
            "forward.end.fill",
            in: layout.next,
            pointSize: 14.5,
            weight: .light,
            color: Theme.color(0x9A9AA6, 0.9)
        )
        drawSymbol(
            "heart",
            in: layout.like,
            pointSize: 15,
            weight: .regular,
            color: Theme.color(0x1ED760, 0.95)
        )

        drawSymbol(
            "speaker.wave.2.fill",
            in: CGRect(x: layout.volume.minX - 20, y: layout.volume.minY - 8, width: 20, height: 28),
            pointSize: 12,
            weight: .regular,
            color: Theme.color(0x9A9AA6, 0.9)
        )
        let trackRect = CGRect(
            x: layout.volume.minX,
            y: layout.volume.minY + 4,
            width: layout.volume.width,
            height: 4
        )
        fillRounded(trackRect, radius: 2, color: Theme.color(0xFFFFFF, 0.10))
        fillRounded(
            CGRect(
                x: trackRect.minX,
                y: trackRect.minY,
                width: trackRect.width * min(max(volume, 0), 1),
                height: trackRect.height
            ),
            radius: 2,
            color: Theme.color(0x1ED760, 0.85)
        )
        fillCircle(
            center: CGPoint(x: trackRect.minX + trackRect.width * min(max(volume, 0), 1), y: trackRect.midY),
            radius: 5,
            color: Theme.color(0xF4F4F7, 0.95)
        )

        fillRounded(layout.lyricsButton, radius: 15, color: Theme.color(0xFFFFFF, 0.06))
        strokeRounded(layout.lyricsButton, radius: 15, color: Theme.color(0xFFFFFF, 0.10), width: 1)
        drawText(
            "Letras",
            in: layout.lyricsButton,
            size: 10.4,
            weight: 600,
            alignment: .center,
            color: Theme.color(0xF4F4F7, 0.86)
        )

        if track.spotify {
            fillCircle(
                center: CGPoint(x: layout.card.maxX - 22, y: layout.card.minY + 20),
                radius: 3,
                color: Theme.color(0x1ED760, 0.9)
            )
        }
    }

    private func drawLyrics(layout: IslandLayout, baseY: CGFloat) {
        let width = layout.card.width - 60
        let x = layout.card.minX + 30

        if lyrics.loading {
            drawText(
                "Buscando letra…",
                in: CGRect(x: x, y: baseY + 30, width: width, height: 60),
                size: 12,
                weight: 400,
                alignment: .center,
                color: Theme.color(0x9A9AA6, 0.75)
            )
            return
        }

        if !lyrics.lines.isEmpty {
            let index = lyrics.lines.lastIndex(where: { $0.at <= position + 0.25 }) ?? 0
            let visible = 5
            let start = max(0, index - 2)
            let limitedStart = min(start, max(0, lyrics.lines.count - visible))
            let end = min(limitedStart + visible, lyrics.lines.count)
            for (slot, i) in (limitedStart..<end).enumerated() {
                let line = lyrics.lines[i]
                let active = i == index
                let distance = abs(CGFloat(i) - CGFloat(index))
                let alpha = active ? 1.0 : max(0.18, 0.52 - distance * 0.10)
                drawText(
                    line.text,
                    in: CGRect(
                        x: x,
                        y: baseY + CGFloat(slot) * 20,
                        width: width,
                        height: 20
                    ),
                    size: active ? 13.4 : 11.5,
                    weight: active ? 600 : 400,
                    alignment: .center,
                    color: active ? Theme.color(0x1ED760, 0.98) : Theme.color(0xF4F4F7, alpha)
                )
            }
            return
        }

        if !lyrics.plain.isEmpty {
            let progress: Double
            if duration > 0 {
                progress = min(max(position / duration, 0), 1)
            } else {
                progress = 0
            }
            let index = min(Int(progress * Double(lyrics.plain.count)), max(lyrics.plain.count - 1, 0))
            let visible = 5
            let start = max(0, index - 2)
            let limitedStart = min(start, max(0, lyrics.plain.count - visible))
            let end = min(limitedStart + visible, lyrics.plain.count)
            for (slot, i) in (limitedStart..<end).enumerated() {
                let active = i == index
                drawText(
                    lyrics.plain[i],
                    in: CGRect(
                        x: x,
                        y: baseY + CGFloat(slot) * 20,
                        width: width,
                        height: 20
                    ),
                    size: active ? 12.8 : 11.2,
                    weight: active ? 600 : 400,
                    alignment: .center,
                    color: active ? Theme.color(0xF4F4F7, 0.95) : Theme.color(0x9A9AA6, 0.42)
                )
            }
            return
        }

        drawText(
            lyrics.error ?? "Letra no disponible",
            in: CGRect(x: x, y: baseY + 28, width: width, height: 60),
            size: 11.5,
            weight: 400,
            alignment: .center,
            color: Theme.color(0x9A9AA6, 0.7)
        )
    }

    private func drawToast(_ message: String, layout: IslandLayout) {
        let width = min(
            max(90, CGFloat(message.utf8.count) * 6.2 + 28),
            layout.card.width - 24
        )
        let rect = CGRect(
            x: layout.card.minX + (layout.card.width - width) / 2,
            y: layout.card.maxY + IslandMetrics.toastGap,
            width: width,
            height: IslandMetrics.toastHeight
        )
        fillRounded(rect, radius: 13, color: Theme.color(0x16161C, 0.96))
        strokeRounded(rect, radius: 13, color: Theme.color(0xFFFFFF, 0.10), width: 1)
        drawText(
            message,
            in: rect.insetBy(dx: 10, dy: 0),
            size: 10.5,
            weight: 500,
            alignment: .center,
            color: Theme.color(0xF4F4F7, 0.92)
        )
    }

    private func drawCover(_ rect: CGRect, radius: CGFloat) {
        if let cover {
            NSGraphicsContext.current?.saveGraphicsState()
            let path = CGPath(
                roundedRect: rect,
                cornerWidth: min(radius, rect.width / 2),
                cornerHeight: min(radius, rect.height / 2),
                transform: nil
            )
            NSGraphicsContext.current?.cgContext.addPath(path)
            NSGraphicsContext.current?.cgContext.clip()
            let image = NSImage(cgImage: cover, size: rect.size)
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.current?.restoreGraphicsState()
            strokeRounded(rect, radius: radius, color: Theme.color(0xFFFFFF, 0.14), width: 1)
            return
        }

        fillRounded(rect, radius: radius, color: Theme.color(0x1DB954, 0.16))
        strokeRounded(rect, radius: radius, color: Theme.color(0x1ED760, 0.22), width: 1)
        drawSymbol(
            "music.note",
            in: rect.offsetBy(dx: 0, dy: -1),
            pointSize: rect.height * 0.42,
            weight: .regular,
            color: Theme.mix(Theme.color(0x1ED760, 0.75), Theme.color(0xF4F4F7, 0.9), 0.2)
        )
    }

    // MARK: - Primitives

    private func fillRounded(_ rect: CGRect, radius: CGFloat, color: NSColor) {
        guard rect.width > 0, rect.height > 0,
              let context = NSGraphicsContext.current?.cgContext else { return }
        let clamped = min(radius, rect.width / 2, rect.height / 2)
        context.addPath(CGPath(
            roundedRect: rect,
            cornerWidth: max(0, clamped),
            cornerHeight: max(0, clamped),
            transform: nil
        ))
        context.setFillColor(color.cg)
        context.fillPath()
    }

    private func strokeRounded(_ rect: CGRect, radius: CGFloat, color: NSColor, width: CGFloat) {
        guard rect.width > 0, rect.height > 0,
              let context = NSGraphicsContext.current?.cgContext else { return }
        let clamped = min(radius, rect.width / 2, rect.height / 2)
        context.addPath(CGPath(
            roundedRect: rect,
            cornerWidth: max(0, clamped),
            cornerHeight: max(0, clamped),
            transform: nil
        ))
        context.setStrokeColor(color.cg)
        context.setLineWidth(width)
        context.strokePath()
    }

    private func fillCircle(center: CGPoint, radius: CGFloat, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(color.cg)
        context.fillEllipse(in: CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
    }

    private func line(from start: CGPoint, to end: CGPoint, color: NSColor, width: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setStrokeColor(color.cg)
        context.setLineWidth(width)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
    }

    private func drawText(
        _ text: String,
        in rect: CGRect,
        size: CGFloat,
        weight: Int,
        alignment: NSTextAlignment,
        color: NSColor
    ) {
        guard !text.isEmpty, rect.width > 0, rect.height > 0 else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Theme.font(size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let measured = string.boundingRect(
            with: NSSize(width: rect.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let height = max(measured.height, size)
        let drawRect = CGRect(
            x: rect.minX,
            y: rect.midY - height / 2,
            width: rect.width,
            height: height
        )
        string.draw(
            with: drawRect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
    }

    private func drawSymbol(
        _ name: String,
        in rect: CGRect,
        pointSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) {
        guard let image = symbolImage(name: name, pointSize: pointSize, weight: weight, color: color) else {
            return
        }
        let size = image.size
        let drawRect = CGRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        image.draw(
            in: drawRect,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    private func symbolImage(
        name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) -> NSImage? {
        let key = "\(name)|\(pointSize)|\(weight.rawValue)|\(color.description)"
        if let cached = symbolCache[key] {
            return cached
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else {
            return nil
        }
        let size = NSSize(width: max(base.size.width, 1), height: max(base.size.height, 1))
        let tinted = NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        symbolCache[key] = tinted
        return tinted
    }

    // MARK: - Mouse

    override func mouseEntered(with event: NSEvent) {
        updateCursor(with: event)
        controller?.pointerMoved(inside: isInsideCard(convert(event.locationInWindow, from: nil)))
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(with: event)
        controller?.pointerMoved(inside: isInsideCard(convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        controller?.pointerMoved(inside: false)
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(with: event)
    }

    private func updateCursor(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isInteractive(control(at: point)) {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let control = control(at: point) {
            controller?.islandMouseDown(at: point, control: control)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        controller?.islandMouseDragged(at: point)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        controller?.islandMouseUp(at: point)
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.showContextMenu()
    }
}
