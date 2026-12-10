import AppKit
import Foundation

enum Snapshots {
    static func run(directory: String, coverPath: String?) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let cover = loadCover(coverPath)

        var playing = IslandTrackView()
        playing.title = "Wings On Fire"
        playing.artist = "Interpol"
        playing.album = "This Mirror Weighs a Ton"
        playing.playing = true
        playing.spotify = true

        var paused = playing
        paused.playing = false

        let lyrics = IslandLyricsView(
            key: "demo",
            lines: [
                IslandLyricLine(at: 0, text: "And I say"),
                IslandLyricLine(at: 10, text: "Wings on fire"),
                IslandLyricLine(at: 20, text: "Is the reason why"),
                IslandLyricLine(at: 30, text: "These insects around me know"),
                IslandLyricLine(at: 40, text: "They strove on this earth together")
            ],
            plain: [],
            loading: false,
            found: true,
            attempted: true,
            error: nil
        )

        render(
            name: "collapsed",
            directory: output,
            anim: 0,
            lyricsOpen: false,
            track: playing,
            cover: cover,
            lyrics: lyrics,
            position: 25,
            duration: 240,
            phase: 1.3
        )
        render(
            name: "expanded",
            directory: output,
            anim: 1,
            lyricsOpen: false,
            track: playing,
            cover: cover,
            lyrics: lyrics,
            position: 25,
            duration: 240,
            phase: 1.3
        )
        render(
            name: "lyrics",
            directory: output,
            anim: 1,
            lyricsOpen: true,
            track: playing,
            cover: cover,
            lyrics: lyrics,
            position: 25,
            duration: 240,
            phase: 1.3
        )
        render(
            name: "paused",
            directory: output,
            anim: 0,
            lyricsOpen: false,
            track: paused,
            cover: cover,
            lyrics: lyrics,
            position: 0,
            duration: 240,
            phase: 1.3
        )
        render(
            name: "toast",
            directory: output,
            anim: 1,
            lyricsOpen: false,
            track: playing,
            cover: cover,
            lyrics: lyrics,
            position: 25,
            duration: 240,
            phase: 1.3,
            toast: "Me gusta actualizado"
        )

        print("Snapshots written to \(output.path)")
    }

    private static func loadCover(_ path: String?) -> CGImage? {
        let url: URL?
        if let path {
            url = URL(fileURLWithPath: path)
        } else {
            url = Bundle.main.url(forResource: "DemoCover", withExtension: "jpg")
        }
        guard let url, let image = NSImage(contentsOf: url) else { return nil }
        var rect = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private static func render(
        name: String,
        directory: URL,
        anim: CGFloat,
        lyricsOpen: Bool,
        track: IslandTrackView,
        cover: CGImage?,
        lyrics: IslandLyricsView,
        position: Double,
        duration: Double,
        phase: CGFloat,
        toast: String? = nil
    ) {
        let size = NSSize(width: IslandMetrics.canvasWidth, height: IslandMetrics.canvasHeight)
        let scale: CGFloat = 2
        let view = IslandView(frame: NSRect(origin: .zero, size: size))
        view.snapshotMode = true
        view.anim = anim
        view.lyricsOpen = lyricsOpen
        view.track = track
        view.cover = cover
        view.lyrics = lyrics
        view.position = position
        view.duration = duration
        view.volume = 0.62
        view.levelPhase = phase
        if let toast {
            view.toast = (toast, Date())
        }

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale),
            pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            print("Could not encode \(name)")
            return
        }
        let url = directory.appendingPathComponent("\(name).png")
        do {
            try data.write(to: url)
            print("wrote \(url.path)")
        } catch {
            print("could not write \(url.path): \(error)")
        }
    }
}
