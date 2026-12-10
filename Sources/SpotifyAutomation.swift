import AppKit
import Foundation

final class SpotifyAutomation {
    var onPermissionDenied: (() -> Void)?

    private let queue = DispatchQueue(label: "com.albertogaca.islafy.spotify.volume", qos: .utility)
    private var getter: NSAppleScript?
    private var pendingVolume: Float?
    private var debounce: DispatchWorkItem?
    private var setting = false
    private var reportedDenial = false

    var spotifyIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: BuildInfo.spotifyBundleIdentifier).isEmpty
    }

    func refreshVolume(completion: @escaping (Float?) -> Void) {
        guard spotifyIsRunning else {
            completion(nil)
            return
        }
        queue.async { [weak self] in
            guard let self else { return }
            let level = self.readVolume()
            DispatchQueue.main.async {
                completion(level)
            }
        }
    }

    func setVolume(_ level: Float) {
        guard spotifyIsRunning else { return }
        let clamped = min(max(level, 0), 1)
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingVolume = clamped
            self.debounce?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.drainVolume()
            }
            self.debounce = item
            self.queue.asyncAfter(deadline: .now() + 0.04, execute: item)
        }
    }

    private func drainVolume() {
        guard !setting, let target = pendingVolume else { return }
        pendingVolume = nil
        setting = true
        executeSetVolume(target)
        setting = false
        if pendingVolume != nil {
            drainVolume()
        }
    }

    private func readVolume() -> Float? {
        if getter == nil {
            getter = NSAppleScript(source: "tell application \"Spotify\" to get sound volume")
        }
        guard let getter else { return nil }
        var error: NSDictionary?
        let result = getter.executeAndReturnError(&error)
        if let error {
            handle(error: error)
            return nil
        }
        let value = result.int32Value
        guard value >= 0, value <= 100 else { return nil }
        reportedDenial = false
        return Float(value) / 100
    }

    private func executeSetVolume(_ level: Float) {
        let value = Int((min(max(level, 0), 1) * 100).rounded())
        guard let script = NSAppleScript(source: "tell application \"Spotify\" to set sound volume to \(value)") else {
            return
        }
        var error: NSDictionary?
        _ = script.executeAndReturnError(&error)
        if let error {
            handle(error: error)
        } else {
            reportedDenial = false
        }
    }

    private func handle(error: NSDictionary) {
        let number = (error["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue ?? 0
        let message = error["NSAppleScriptErrorMessage"] as? String ?? "unknown"
        Log.info("volume: AppleScript error \(number): \(message)")
        if number == -1743 || number == -1744 {
            guard !reportedDenial else { return }
            reportedDenial = true
            DispatchQueue.main.async { [weak self] in
                self?.onPermissionDenied?()
            }
        }
    }
}
