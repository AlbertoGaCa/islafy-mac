import AppKit
import CoreGraphics
import Foundation

final class IslandController {
    var onContextMenu: (() -> Void)?

    private(set) var panel: IslandPanel
    private(set) var view: IslandView
    let media = MediaRemoteService()
    let lyricsService = LyricsService()
    let automation = SpotifyAutomation()
    let actions = SpotifyUIActions()

    private var anim: CGFloat = 0
    private var target: CGFloat = 0
    private var pinned = false
    private var hover = false
    private var lyricsOpen = false
    private var volumeDrag = false
    private var volume: CGFloat = 0.6
    private var levelPhase: CGFloat = 0
    private var toast: (message: String, at: Date)?
    private var track = IslandTrackView()
    private var cover: CGImage?
    private var coverKey = ""
    private var lyrics = IslandLyricsView()
    private var position: Double = 0
    private var duration: Double = 0
    private var mediaUpdated = Date()
    private var lastLyricIndex: Int?
    private var lastWindowFrame = NSRect.zero
    private var frameTimer: Timer?
    private var barsTimer: Timer?
    private var lyricsTimer: Timer?
    private var hoverWork: DispatchWorkItem?
    private var leaveWork: DispatchWorkItem?
    private var toastWork: DispatchWorkItem?
    private var volumeRefreshPending = false
    private var denialToastShown = false
    private let demo: Bool
    private var demoStarted = Date()
    private var started = false

    init(demo: Bool = false) {
        self.demo = demo
        let initial = NSRect(
            x: 0,
            y: 0,
            width: IslandMetrics.collapsedWidth + IslandMetrics.sidePadding * 2,
            height: IslandMetrics.collapsedHeight + 24
        )
        panel = IslandPanel(
            contentRect: initial,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.worksWhenModal = true

        view = IslandView(frame: NSRect(origin: .zero, size: initial.size))
        view.autoresizingMask = [.width, .height]
        view.controller = self
        panel.contentView = view

        automation.onPermissionDenied = { [weak self] in
            guard let self, !self.denialToastShown else { return }
            self.denialToastShown = true
            self.showToast("Concede permiso para controlar Spotify")
        }

        lyricsService.onUpdate = { [weak self] state in
            self?.applyLyrics(state)
        }
    }

    deinit {
        stop()
    }

    func start() {
        guard !started else { return }
        started = true

        if demo {
            setupDemo()
        } else {
            media.onUpdate = { [weak self] snapshot in
                self?.applySnapshot(snapshot)
            }
            media.start()
        }

        updateView()
        updateWindowFrame(force: true)
        panel.orderFrontRegardless()
        syncBarsTimer()
        Log.info("started: mode=\(demo ? "demo" : "media"), frame=\(panel.frame)")
    }

    func stop() {
        frameTimer?.invalidate()
        frameTimer = nil
        barsTimer?.invalidate()
        barsTimer = nil
        lyricsTimer?.invalidate()
        lyricsTimer = nil
        hoverWork?.cancel()
        leaveWork?.cancel()
        toastWork?.cancel()
        media.stop()
    }

    func open() {
        pinned = true
        target = 1
        if lyricsOpen {
            startLyricsTimer()
        }
        syncBarsTimer()
        startAnimation()
    }

    func reposition() {
        updateWindowFrame(force: true)
        syncBarsTimer()
        updateView()
    }

    func showContextMenu() {
        onContextMenu?()
    }

    func displayToast(_ message: String) {
        showToast(message)
    }

    // MARK: - Developer hooks

    func debugOpen() {
        open()
    }

    func debugClose() {
        hover = false
        pinned = false
        target = 0
        syncBarsTimer()
        startAnimation()
        updateView()
    }

    func debugOpenLyrics() {
        if !lyricsOpen {
            toggleLyrics()
        } else {
            pinned = true
            target = 1
            startAnimation()
        }
    }

    func debugCloseLyrics() {
        guard lyricsOpen else { return }
        lyricsOpen = false
        stopLyricsTimer()
        updateView()
    }

    func debugSnapshot(to path: String) {
        let scale: CGFloat = 2
        let size = view.bounds.size
        guard size.width > 0, size.height > 0,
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
              ) else {
            return
        }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        Log.info("debug snapshot: \(path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    }

    // MARK: - Media

    private func applySnapshot(_ snapshot: MediaSnapshot) {
        let titleChanged = track.title != snapshot.title
        let visibleChanged =
            track.title != snapshot.title ||
            track.artist != snapshot.artist ||
            track.album != snapshot.album ||
            track.playing != snapshot.playing ||
            track.spotify != snapshot.spotify ||
            coverKey != snapshot.coverKey

        if titleChanged {
            lastLyricIndex = nil
            if lyricsOpen {
                requestLyrics()
            }
        }

        track.title = snapshot.title
        track.artist = snapshot.artist
        track.album = snapshot.album
        track.playing = snapshot.playing
        track.spotify = snapshot.spotify
        cover = snapshot.cover
        coverKey = snapshot.coverKey
        position = snapshot.position
        duration = snapshot.duration
        mediaUpdated = snapshot.updated

        if visibleChanged {
            updateView()
        }
        syncBarsTimer()
        if lyricsOpen {
            tickLyrics(force: false)
        }
    }

    private func applyLyrics(_ state: IslandLyricsView) {
        lyrics = state
        lastLyricIndex = nil
        if lyricsOpen {
            updateView()
            tickLyrics(force: true)
        }
    }

    private func currentPosition() -> Double {
        let elapsed = track.playing ? Date().timeIntervalSince(mediaUpdated) : 0
        let current = position + max(0, elapsed)
        if duration > 0 {
            return min(current, duration)
        }
        return max(current, 0)
    }

    private func requestLyrics() {
        lyricsService.request(
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: duration
        )
    }

    private func tickLyrics(force: Bool) {
        guard lyricsOpen else { return }
        let index = lyrics.lineIndex(position: currentPosition(), duration: duration)
        if force || index != lastLyricIndex {
            lastLyricIndex = index
            updateView()
        }
    }

    // MARK: - Animation

    private func startAnimation() {
        guard frameTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tickFrame()
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func tickFrame() {
        let diff = target - anim
        if abs(diff) < 0.004 {
            anim = target
            frameTimer?.invalidate()
            frameTimer = nil
            if target == 0 {
                stopLyricsTimer()
            } else if lyricsOpen {
                startLyricsTimer()
            }
            syncBarsTimer()
            updateView()
            return
        }

        anim += diff * 0.26
        updateView()
        syncBarsTimer()
    }

    private func expanded() -> Bool {
        islandExpanded(anim: anim)
    }

    // MARK: - Bars

    private func syncBarsTimer() {
        let shouldRun = track.playing && target == 0 && !expanded()
        if shouldRun && barsTimer == nil {
            let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.tickBars()
            }
            timer.tolerance = 0.005
            RunLoop.main.add(timer, forMode: .common)
            barsTimer = timer
        } else if !shouldRun {
            barsTimer?.invalidate()
            barsTimer = nil
        }
    }

    private func tickBars() {
        if !track.playing || target != 0 || expanded() {
            syncBarsTimer()
            return
        }
        levelPhase = (levelPhase + 0.45).truncatingRemainder(dividingBy: .pi * 2)
        updateView()
    }

    // MARK: - Lyrics timer

    private func startLyricsTimer() {
        guard lyricsOpen, lyricsTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tickLyrics(force: false)
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        lyricsTimer = timer
    }

    private func stopLyricsTimer() {
        lyricsTimer?.invalidate()
        lyricsTimer = nil
    }

    // MARK: - Hover

    func pointerMoved(inside: Bool) {
        if inside {
            if !hover {
                hover = true
                hoverWork?.cancel()
                leaveWork?.cancel()
                refreshVolumeIfNeeded()
                scheduleHoverExpansion()
            }
        } else if hover {
            hover = false
            hoverWork?.cancel()
            if !pinned && !volumeDrag {
                scheduleCollapse()
            }
        }
    }

    private func scheduleHoverExpansion() {
        hoverWork?.cancel()
        guard !pinned, target < 1 else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hover, !self.pinned, self.target < 1 else { return }
            self.target = 1
            self.refreshVolumeIfNeeded()
            if self.lyricsOpen {
                self.startLyricsTimer()
            }
            self.syncBarsTimer()
            self.startAnimation()
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: work)
    }

    private func scheduleCollapse() {
        leaveWork?.cancel()
        guard !pinned, !volumeDrag else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.hover, !self.pinned, !self.volumeDrag else { return }
            if self.pointerIsInsideCard() {
                self.hover = true
                return
            }
            self.target = 0
            self.syncBarsTimer()
            self.startAnimation()
        }
        leaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: work)
    }

    private func pointerIsInsideCard() -> Bool {
        let screenPoint = NSEvent.mouseLocation
        let windowPoint = panel.convertPoint(fromScreen: screenPoint)
        let viewPoint = view.convert(windowPoint, from: nil)
        return view.isInsideCard(viewPoint)
    }

    private func refreshVolumeIfNeeded() {
        guard !volumeRefreshPending else { return }
        volumeRefreshPending = true
        automation.refreshVolume { [weak self] level in
            guard let self else { return }
            self.volumeRefreshPending = false
            guard !self.volumeDrag, let level else { return }
            if abs(self.volume - CGFloat(level)) > 0.005 {
                self.volume = CGFloat(level)
                self.updateView()
            }
        }
    }

    // MARK: - Mouse

    func islandMouseDown(at point: CGPoint, control: IslandControl) {
        switch control {
        case .cover:
            showToast("Abriendo Spotify y sus letras…")
            guard actions.spotifyIsRunning() else {
                showToast("Spotify no está abierto")
                return
            }
            actions.openSpotifyLyrics { [weak self] ok in
                self?.showToast(ok ? "Letras abiertas en Spotify" : "No pude abrir las letras en Spotify")
            }
        case .play:
            media.send(.togglePlayPause)
        case .previous:
            media.send(.previous)
        case .next:
            media.send(.next)
        case .like:
            guard actions.spotifyIsRunning() else {
                showToast("Spotify no está abierto")
                return
            }
            guard SpotifyUIActions.accessibilityTrusted(prompt: true) else {
                showToast("Concede Acceso de Accesibilidad a Islafy")
                return
            }
            showToast("Me gusta actualizado")
            actions.toggleLike { [weak self] ok in
                if !ok {
                    self?.showToast("No pude actualizar Me gusta")
                }
            }
        case .volume:
            volumeDrag = true
            setVolume(at: point)
        case .lyrics:
            toggleLyrics()
        case .back:
            lyricsOpen = false
            pinned = true
            stopLyricsTimer()
            updateView()
        case .background:
            pinned.toggle()
            target = pinned ? 1 : 0
            syncBarsTimer()
            startAnimation()
            updateView()
        }
    }

    func islandMouseDragged(at point: CGPoint) {
        guard volumeDrag else { return }
        setVolume(at: point)
    }

    func islandMouseUp(at point: CGPoint) {
        guard volumeDrag else { return }
        volumeDrag = false
        updateView()
        if !pinned && !hover && !pointerIsInsideCard() {
            scheduleCollapse()
        }
    }

    private func setVolume(at point: CGPoint) {
        let layout = IslandLayout(anim: anim, lyricsOpen: lyricsOpen)
        let local = view.cardLocalPoint(from: point)
        let fraction = min(max((local.x - layout.volume.minX) / max(layout.volume.width, 1), 0), 1)
        volume = fraction
        automation.setVolume(Float(fraction))
        updateView()
    }

    private func toggleLyrics() {
        lyricsOpen.toggle()
        pinned = true
        target = 1
        if lyricsOpen {
            requestLyrics()
            startLyricsTimer()
        } else {
            stopLyricsTimer()
        }
        syncBarsTimer()
        startAnimation()
        updateView()
    }

    // MARK: - Toast

    private func showToast(_ message: String) {
        toast = (message, Date())
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.toast = nil
            self.updateView()
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.7, execute: work)
        updateView()
    }

    // MARK: - Rendering / window

    private func updateView() {
        view.anim = anim
        view.lyricsOpen = lyricsOpen
        view.volume = volume
        view.levelPhase = levelPhase
        view.track = track
        view.cover = cover
        view.lyrics = lyrics
        view.position = currentPosition()
        view.duration = duration
        view.toast = toast
        view.cardTopInset = topInset()

        let frame = desiredFrame()
        if frame != lastWindowFrame {
            lastWindowFrame = frame
            view.needsDisplay = true
            panel.setFrame(frame, display: true)
        } else {
            view.needsDisplay = true
        }
    }

    private func updateWindowFrame(force: Bool) {
        let frame = desiredFrame()
        if force || frame != lastWindowFrame {
            lastWindowFrame = frame
            view.needsDisplay = true
            panel.setFrame(frame, display: true)
        }
    }

    private func desiredFrame() -> NSRect {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else {
            return panel.frame
        }
        let layout = IslandLayout(anim: anim, lyricsOpen: lyricsOpen)
        let top = topInset(screen)
        let toastVisible = toast.map { Date().timeIntervalSince($0.at) < 2.6 } ?? false
        let width = layout.card.width + IslandMetrics.sidePadding * 2
        let height = top + layout.card.height + IslandMetrics.bottomPadding +
            (toastVisible ? IslandMetrics.toastExtra : 0)
        return NSRect(
            x: screen.frame.midX - width / 2,
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
    }

    private func topInset(_ screen: NSScreen? = nil) -> CGFloat {
        let screen = screen ?? NSScreen.screens.first ?? NSScreen.main
        let safeTop = screen?.safeAreaInsets.top ?? 0
        if safeTop > 0 {
            return safeTop + 4
        }
        return IslandMetrics.cardTop
    }

    // MARK: - Demo

    private func setupDemo() {
        track.title = "Wings On Fire"
        track.artist = "Interpol"
        track.album = "This Mirror Weighs a Ton"
        track.playing = true
        track.spotify = true
        duration = 240
        position = 28
        mediaUpdated = Date()
        demoStarted = Date()

        lyrics = IslandLyricsView(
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
        position = 25
        if let url = Bundle.main.url(forResource: "DemoCover", withExtension: "jpg"),
           let image = NSImage(contentsOf: url) {
            var rect = NSRect(origin: .zero, size: image.size)
            cover = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }

        pinned = true
        target = 1
        startAnimation()
        startLyricsTimer()

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.demo else { return }
            self.position = 25 + Date().timeIntervalSince(self.demoStarted).truncatingRemainder(dividingBy: 60)
            self.mediaUpdated = Date()
            self.tickLyrics(force: false)
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}
