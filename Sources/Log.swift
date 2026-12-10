import Foundation

enum Log {
    private static let queue = DispatchQueue(label: "com.albertogaca.islafy.log")
    private static let fileURL: URL = {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let dir = base.appendingPathComponent("Logs/Islafy", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("islafy.log")
    }()

    static func info(_ message: String) {
        #if DEBUG
        FileHandle.standardError.write(Data("[islafy] \(message)\n".utf8))
        #endif
        queue.async {
            rotateIfNeeded()
            let stamp = ISO8601DateFormatter().string(from: Date())
            let line = "[\(stamp)] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: fileURL.path) {
                if let handle = try? FileHandle(forWritingTo: fileURL) {
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                    try? handle.close()
                }
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    private static func rotateIfNeeded() {
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        if size > 2 * 1024 * 1024 {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
