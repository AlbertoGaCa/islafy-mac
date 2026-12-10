import Foundation

final class LyricsService {
    var onUpdate: ((IslandLyricsView) -> Void)?

    private let queue = DispatchQueue(label: "com.albertogaca.islafy.lyrics", qos: .utility)
    private let session: URLSession
    private var cache: [String: IslandLyricsView] = [:]
    private var current = IslandLyricsView()

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Islafy/\(BuildInfo.version) (macOS; +\(BuildInfo.repository))",
            "Accept": "application/json"
        ]
        session = URLSession(configuration: configuration)
    }

    func request(title: String, artist: String, album: String, duration: Double) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let key = "\(cleanTitle.lowercased())|\(artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())|\(album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"

        queue.async { [weak self] in
            guard let self else { return }
            if self.current.key == key && (self.current.loading || self.current.attempted) {
                return
            }

            var loading = IslandLyricsView()
            loading.key = key
            loading.loading = true
            self.current = loading
            DispatchQueue.main.async {
                self.onUpdate?(loading)
            }

            let result = self.cache[key] ?? self.fetch(
                key: key,
                title: title,
                artist: artist,
                album: album,
                duration: duration
            )
            if result.error == nil && result.attempted {
                self.cache[key] = result
            }
            self.current = result
            DispatchQueue.main.async {
                self.onUpdate?(result)
            }
        }
    }

    private func fetch(
        key: String,
        title: String,
        artist: String,
        album: String,
        duration: Double
    ) -> IslandLyricsView {
        var state = IslandLyricsView()
        state.key = key
        state.attempted = true

        let cleanedTitle = LyricsService.cleanTitle(title)
        let cleanedArtist = LyricsService.cleanTitle(artist)
        guard !cleanedTitle.isEmpty else {
            state.error = "Sin canción"
            return state
        }

        var payload = requestJSON(
            path: "/api/get",
            query: [
                URLQueryItem(name: "artist_name", value: cleanedArtist),
                URLQueryItem(name: "track_name", value: cleanedTitle),
                URLQueryItem(name: "album_name", value: album),
                URLQueryItem(name: "duration", value: String(Int(duration.rounded())))
            ]
        )

        if payload == nil {
            payload = requestJSON(
                path: "/api/search",
                query: [
                    URLQueryItem(name: "track_name", value: cleanedTitle),
                    URLQueryItem(name: "artist_name", value: cleanedArtist)
                ]
            )
        }

        guard let payload else {
            state.error = "Sin conexión"
            return state
        }

        let item: [String: Any]?
        if let dictionary = payload as? [String: Any] {
            item = dictionary
        } else if let array = payload as? [[String: Any]] {
            item = LyricsService.pickBest(array, duration: duration)
        } else {
            state.error = "Respuesta inválida"
            return state
        }

        if let item {
            if let synced = item["syncedLyrics"] as? String, !synced.isEmpty {
                state.lines = LyricsService.parseLRC(synced)
            }
            if state.lines.isEmpty, let plain = item["plainLyrics"] as? String {
                state.plain = plain
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        }

        state.found = !state.lines.isEmpty || !state.plain.isEmpty
        if !state.found {
            state.error = "Sin letra"
        }
        return state
    }

    private func requestJSON(path: String, query: [URLQueryItem]) -> Any? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = query
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let semaphore = DispatchSemaphore(value: 0)
        var payload: Any?
        var status = 0

        let task = session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if error != nil { return }
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let data, !data.isEmpty else { return }
            payload = try? JSONSerialization.jsonObject(with: data)
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 15) == .timedOut {
            task.cancel()
            return nil
        }
        if status != 200 {
            return nil
        }
        return payload
    }

    // MARK: - Parsing (internal for self-test)

    static func pickBest(_ items: [[String: Any]], duration: Double) -> [String: Any]? {
        let synced = items.filter { item in
            guard let text = item["syncedLyrics"] as? String else { return false }
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let pool = synced.isEmpty ? items : synced
        return pool.min { first, second in
            let a = (first["duration"] as? NSNumber)?.doubleValue ?? 0
            let b = (second["duration"] as? NSNumber)?.doubleValue ?? 0
            return abs(a - duration) < abs(b - duration)
        } ?? items.first
    }

    static func parseLRC(_ text: String) -> [IslandLyricLine] {
        var lines: [IslandLyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = raw.trimmingCharacters(in: .whitespaces)
            var stamps: [Double] = []

            while rest.hasPrefix("[") {
                guard let close = rest.firstIndex(of: "]") else { break }
                let inside = String(rest[rest.index(after: rest.startIndex)..<close])
                guard let seconds = parseStamp(inside) else { break }
                stamps.append(seconds)
                rest = String(rest[rest.index(after: close)...])
                    .trimmingCharacters(in: .whitespaces)
            }

            if stamps.isEmpty { continue }
            let content = rest.trimmingCharacters(in: .whitespaces)
            if content.isEmpty { continue }
            for at in stamps {
                lines.append(IslandLyricLine(at: at, text: content))
            }
        }
        return lines.sorted { $0.at < $1.at }
    }

    static func parseStamp(_ value: String) -> Double? {
        guard let separator = value.firstIndex(of: ":") else { return nil }
        let minutesText = String(value[value.startIndex..<separator]).trimmingCharacters(in: .whitespaces)
        let secondsText = String(value[value.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
        guard let minutes = Double(minutesText), let seconds = Double(secondsText) else { return nil }
        return minutes * 60 + seconds
    }

    static func cleanTitle(_ value: String) -> String {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let removableWords = [
            "feat", "ft.", "remaster", "live", "version", "edit",
            "mono", "stereo", "official", "video", "audio", "lyrics"
        ]

        for (open, close) in [("(", ")"), ("[", "]")] {
            while let start = text.firstIndex(of: Character(open)) {
                guard let end = text[start...].firstIndex(of: Character(close)) else { break }
                let insideStart = text.index(after: start)
                let inside = text[insideStart..<end].lowercased()
                let removable = removableWords.contains { inside.contains($0) }
                if removable {
                    text.removeSubrange(start...end)
                } else {
                    break
                }
            }
        }

        if let range = text.range(of: " - ", options: .backwards) {
            let tail = text[range.upperBound...].lowercased()
            let removable = ["remaster", "live", "version", "edit", "mono", "stereo"]
            if removable.contains(where: { tail.contains($0) }) {
                text = String(text[..<range.lowerBound])
            }
        }

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
