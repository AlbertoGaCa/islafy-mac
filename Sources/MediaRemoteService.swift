import AppKit
import Foundation
import ImageIO

struct MediaSnapshot {
    var title = ""
    var artist = ""
    var album = ""
    var playing = false
    var spotify = false
    var duration: Double = 0
    var position: Double = 0
    var updated = Date()
    var cover: CGImage?
    var coverKey = ""
    var sourcePID: Int32 = 0
    var sourceBundleIdentifier = ""
}

enum MediaCommand: Int32 {
    case togglePlayPause = 2
    case next = 4
    case previous = 5
}

struct AdapterPaths {
    let script: URL
    let framework: URL
    let testClient: URL?

    static func locate() -> AdapterPaths? {
        var roots: [URL] = []
        if let resources = Bundle.main.resourceURL {
            roots.append(resources)
        }

        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        for base in [cwd, executable] {
            var directory = base
            for _ in 0..<6 {
                roots.append(directory)
                let parent = directory.deletingLastPathComponent()
                if parent.path == directory.path { break }
                directory = parent
            }
        }

        // Bundled layout: Resources/mediaremote-adapter.pl and Resources/MediaRemoteAdapter.framework
        for root in roots {
            let script = root.appendingPathComponent("mediaremote-adapter.pl")
            let framework = root.appendingPathComponent("MediaRemoteAdapter.framework")
            if exists(script), exists(framework) {
                let test = root.appendingPathComponent("MediaRemoteAdapterTestClient")
                return AdapterPaths(
                    script: script,
                    framework: framework,
                    testClient: exists(test) ? test : nil
                )
            }
        }

        // Vendored source layout used while developing.
        for root in roots {
            let vendor = root.appendingPathComponent("ThirdParty/mediaremote-adapter")
            let script = vendor.appendingPathComponent("bin/mediaremote-adapter.pl")
            let framework = vendor.appendingPathComponent("prebuilt/MediaRemoteAdapter.framework")
            if exists(script), exists(framework) {
                let test = vendor.appendingPathComponent("prebuilt/MediaRemoteAdapterTestClient")
                return AdapterPaths(
                    script: script,
                    framework: framework,
                    testClient: exists(test) ? test : nil
                )
            }
        }

        return nil
    }

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

final class MediaRemoteService {
    var onUpdate: ((MediaSnapshot) -> Void)?

    private var paths: AdapterPaths?
    private var process: Process?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var lineBuffer = Data()
    private var latest = MediaSnapshot()
    private var latestKey = ""
    private var coverCache: [String: CGImage] = [:]
    private var coverOrder: [String] = []
    private var artworkInFlight: Set<String> = []
    private let artworkQueue = DispatchQueue(
        label: "com.albertogaca.islafy.artwork",
        qos: .utility,
        attributes: .concurrent
    )
    private let commandQueue = DispatchQueue(
        label: "com.albertogaca.islafy.commands",
        qos: .userInitiated
    )
    private var started = false
    private var stopping = false
    private var restartWork: DispatchWorkItem?
    private var restartDelay: TimeInterval = 1
    private let isoFormatter: ISO8601DateFormatter
    private let isoFractionalFormatter: ISO8601DateFormatter

    init() {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        isoFormatter = plain

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        isoFractionalFormatter = fractional
    }

    deinit {
        stop()
    }

    func start() {
        guard !started else { return }
        started = true
        guard let located = AdapterPaths.locate() else {
            Log.info("media: MediaRemoteAdapter not found")
            return
        }
        paths = located
        Log.info("media: adapter at \(located.script.path)")
        startStream()
    }

    func stop() {
        stopping = true
        restartWork?.cancel()
        restartWork = nil
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        if let process, process.isRunning {
            process.terminate()
        }
        process = nil
    }

    func send(_ command: MediaCommand) {
        guard let paths else { return }
        let identifier = command.rawValue
        commandQueue.async { [weak self] in
            guard let self else { return }
            let result = self.runAdapter(
                paths: paths,
                arguments: ["send", "\(identifier)", "--force"],
                timeout: 5
            )
            if result.status != 0 {
                Log.info("media: send \(identifier) failed with \(result.status)")
            }
        }
    }

    // MARK: - Stream

    private func startStream() {
        guard let paths, !stopping else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [
            paths.script.path,
            paths.framework.path,
            "stream",
            "--no-diff",
            "--no-artwork",
            "--debounce=60"
        ]

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async {
                self?.ingest(data)
            }
        }

        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    Log.info("adapter: \(trimmed)")
                }
            }
        }

        process.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                self?.handleTermination(status: proc.terminationStatus)
            }
        }

        do {
            try process.run()
            self.process = process
            stdoutPipe = stdout
            stderrPipe = stderr
            Log.info("media: stream started (pid \(process.processIdentifier))")
        } catch {
            Log.info("media: could not start adapter: \(error)")
            scheduleRestart()
        }
    }

    private func handleTermination(status: Int32) {
        process = nil
        stdoutPipe = nil
        stderrPipe = nil
        guard !stopping else { return }
        Log.info("media: stream exited with status \(status)")
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard !stopping else { return }
        restartWork?.cancel()
        let delay = restartDelay
        restartDelay = min(restartDelay * 2, 30)
        let work = DispatchWorkItem { [weak self] in
            self?.startStream()
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        Log.info("media: stream restart in \(delay)s")
    }

    private func ingest(_ data: Data) {
        lineBuffer.append(data)
        if lineBuffer.count > 4 * 1024 * 1024 {
            lineBuffer.removeAll(keepingCapacity: true)
        }

        while let newline = lineBuffer.firstIndex(of: 0x0A) {
            let line = lineBuffer[lineBuffer.startIndex..<newline]
            lineBuffer.removeSubrange(lineBuffer.startIndex...newline)
            if line.isEmpty { continue }
            handleLine(Data(line))
        }
    }

    private func handleLine(_ data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            Log.info("media: invalid JSON line")
            return
        }
        restartDelay = 1

        if object["type"] as? String == "data" {
            apply(payload: object["payload"] as? [String: Any])
        } else {
            apply(payload: object)
        }
    }

    // MARK: - Snapshot

    private func apply(payload: [String: Any]?) {
        guard let payload, !payload.isEmpty else {
            clearIfNeeded()
            return
        }

        let title = payload["title"] as? String ?? ""
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            clearIfNeeded()
            return
        }

        var snapshot = MediaSnapshot()
        snapshot.title = title
        snapshot.artist = payload["artist"] as? String ?? ""
        snapshot.album = payload["album"] as? String ?? ""
        snapshot.playing = payload["playing"] as? Bool ?? false
        snapshot.duration = (payload["duration"] as? NSNumber)?.doubleValue ?? 0
        snapshot.sourcePID = (payload["processIdentifier"] as? NSNumber)?.int32Value ?? 0
        snapshot.sourceBundleIdentifier = payload["bundleIdentifier"] as? String ?? ""
        snapshot.spotify = snapshot.sourceBundleIdentifier.lowercased() == BuildInfo.spotifyBundleIdentifier

        let elapsed = (payload["elapsedTime"] as? NSNumber)?.doubleValue ?? 0
        var position = elapsed
        if snapshot.playing, let timestamp = parseTimestamp(payload["timestamp"]) {
            let age = Date().timeIntervalSince(timestamp)
            if age >= 0, age < 24 * 3600 {
                position += age
            }
        }
        if snapshot.duration > 0 {
            position = min(max(position, 0), snapshot.duration)
        } else {
            position = max(position, 0)
        }
        snapshot.position = position
        snapshot.updated = Date()

        let key = trackKey(
            title: snapshot.title,
            artist: snapshot.artist,
            album: snapshot.album
        )

        if key != latestKey {
            latestKey = key
            Log.info("media: \(snapshot.title) — \(snapshot.artist.isEmpty ? "?" : snapshot.artist) (\(snapshot.playing ? "playing" : "paused"))")
            if let cached = coverCache[key] {
                snapshot.cover = cached
                snapshot.coverKey = key
            } else {
                snapshot.cover = nil
                snapshot.coverKey = ""
                requestArtwork(key: key, paths: paths)
            }
        } else {
            snapshot.cover = latest.cover
            snapshot.coverKey = latest.coverKey
            if latest.cover == nil {
                requestArtwork(key: key, paths: paths)
            }
        }

        latest = snapshot
        onUpdate?(snapshot)
    }

    private func clearIfNeeded() {
        guard !latest.title.isEmpty || latest.cover != nil || !latestKey.isEmpty else { return }
        latest = MediaSnapshot()
        latestKey = ""
        onUpdate?(latest)
    }

    private func trackKey(title: String, artist: String, album: String) -> String {
        "\(title)|\(artist)|\(album)"
    }

    private func parseTimestamp(_ value: Any?) -> Date? {
        if let string = value as? String {
            if let date = isoFractionalFormatter.date(from: string) {
                return date
            }
            if let date = isoFormatter.date(from: string) {
                return date
            }
            return nil
        }
        if let number = value as? NSNumber {
            return Date(timeIntervalSince1970: number.doubleValue)
        }
        return nil
    }

    // MARK: - Artwork

    private func requestArtwork(key: String, paths: AdapterPaths?) {
        guard let paths,
              !artworkInFlight.contains(key),
              coverCache[key] == nil else {
            return
        }
        artworkInFlight.insert(key)

        artworkQueue.async { [weak self] in
            guard let self else { return }
            for attempt in 0..<3 {
                guard let result = self.fetchArtwork(paths: paths) else {
                    Thread.sleep(forTimeInterval: 0.6)
                    continue
                }
                if result.key != key {
                    break
                }
                if let image = result.image {
                    DispatchQueue.main.async {
                        self.artworkInFlight.remove(key)
                        self.storeCover(image, key: key)
                        if self.latestKey == key {
                            self.latest.cover = image
                            self.latest.coverKey = key
                            self.onUpdate?(self.latest)
                        }
                    }
                    return
                }
                if attempt < 2 {
                    Thread.sleep(forTimeInterval: 0.7)
                }
            }
            DispatchQueue.main.async {
                self.artworkInFlight.remove(key)
            }
        }
    }

    private struct ArtworkResult {
        let key: String
        let image: CGImage?
    }

    private func fetchArtwork(paths: AdapterPaths) -> ArtworkResult? {
        let result = runAdapter(paths: paths, arguments: ["get"], timeout: 10)
        guard result.status == 0, !result.data.isEmpty else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any] else {
            return nil
        }
        let title = object["title"] as? String ?? ""
        guard !title.isEmpty else { return nil }
        let key = trackKey(
            title: title,
            artist: object["artist"] as? String ?? "",
            album: object["album"] as? String ?? ""
        )
        guard let base64 = object["artworkData"] as? String,
              let data = Data(base64Encoded: base64) else {
            return ArtworkResult(key: key, image: nil)
        }
        return ArtworkResult(key: key, image: decodeCover(data))
    }

    private func storeCover(_ image: CGImage, key: String) {
        if coverCache[key] == nil {
            coverOrder.append(key)
        }
        coverCache[key] = image

        while coverOrder.count > 32 {
            let oldest = coverOrder.removeFirst()
            coverCache.removeValue(forKey: oldest)
        }
    }

    private func decodeCover(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            Log.info("media: could not create artwork source")
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumbnail
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    // MARK: - Process helper

    private func runAdapter(
        paths: AdapterPaths,
        arguments: [String],
        timeout: TimeInterval
    ) -> (status: Int32, data: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [paths.script.path, paths.framework.path] + arguments
        process.standardError = FileHandle.nullDevice

        let output = Pipe()
        process.standardOutput = output

        do {
            try process.run()
        } catch {
            Log.info("media: adapter process failed: \(error)")
            return (-1, Data())
        }

        var data = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            data = output.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let killer = DispatchWorkItem {
            if process.isRunning {
                process.terminate()
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

        process.waitUntilExit()
        killer.cancel()
        _ = group.wait(timeout: .now() + 2)
        return (process.terminationStatus, data)
    }

    // MARK: - Developer helpers

    func probeAndPrint() {
        guard let paths = AdapterPaths.locate() else {
            print("MediaRemoteAdapter not found")
            return
        }
        print("adapter: \(paths.script.path)")
        let result = runAdapter(paths: paths, arguments: ["get"], timeout: 10)
        print("exit: \(result.status), bytes: \(result.data.count)")
        guard let object = try? JSONSerialization.jsonObject(with: result.data) as? [String: Any] else {
            print("payload: null or invalid")
            return
        }
        print("title: \(object["title"] as? String ?? "")")
        print("artist: \(object["artist"] as? String ?? "")")
        print("album: \(object["album"] as? String ?? "")")
        print("playing: \(object["playing"] as? Bool ?? false)")
        print("bundle: \(object["bundleIdentifier"] as? String ?? "")")
        print("duration: \((object["duration"] as? NSNumber)?.doubleValue ?? 0)")
        print("elapsed: \((object["elapsedTime"] as? NSNumber)?.doubleValue ?? 0)")
        if let artwork = object["artworkData"] as? String {
            print("artwork: \(artwork.count) base64 chars")
        } else {
            print("artwork: none")
        }
    }
}
