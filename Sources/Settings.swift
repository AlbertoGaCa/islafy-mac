import Foundation
import ServiceManagement

final class AppSettings {
    static let shared = AppSettings()

    private let launchAgentLabel = BuildInfo.bundleIdentifier
    private let fileManager = FileManager.default
    private let defaults = UserDefaults.standard
    private let islandOffsetXKey = "islandOffsetX"
    private let islandOffsetYKey = "islandOffsetY"

    /// Offset of the island from its default top-centre position, in screen points.
    var islandOffset: CGPoint {
        get {
            CGPoint(
                x: defaults.double(forKey: islandOffsetXKey),
                y: defaults.double(forKey: islandOffsetYKey)
            )
        }
        set {
            defaults.set(Double(newValue.x), forKey: islandOffsetXKey)
            defaults.set(Double(newValue.y), forKey: islandOffsetYKey)
        }
    }

    private var launchAgentURL: URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(launchAgentLabel).plist")
    }

    var startAtLogin: Bool {
        if #available(macOS 13.0, *) {
            let status = SMAppService.mainApp.status
            if status == .enabled || status == .requiresApproval {
                return true
            }
        }
        return fileManager.fileExists(atPath: launchAgentURL.path)
    }

    func setStartAtLogin(_ enabled: Bool) throws {
        if enabled {
            var registered = false
            if #available(macOS 13.0, *) {
                do {
                    try SMAppService.mainApp.register()
                    registered = true
                    let status = SMAppService.mainApp.status
                    Log.info("login item registered, status \(status.rawValue)")
                } catch {
                    Log.info("login item register failed: \(error)")
                }
            }

            if registered {
                removeLaunchAgent()
            } else {
                try installLaunchAgent()
            }
        } else {
            if #available(macOS 13.0, *) {
                do {
                    try SMAppService.mainApp.unregister()
                } catch {
                    Log.info("login item unregister failed: \(error)")
                }
            }
            removeLaunchAgent()
        }
    }

    private func installLaunchAgent() throws {
        let directory = launchAgentURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: launchAgentURL, options: .atomic)

        runLaunchctl(["bootstrap", "gui/\(getuid())", launchAgentURL.path])
        Log.info("launch agent installed at \(launchAgentURL.path)")
    }

    private func removeLaunchAgent() {
        guard fileManager.fileExists(atPath: launchAgentURL.path) else { return }
        runLaunchctl(["bootout", "gui/\(getuid())", launchAgentURL.path])
        try? fileManager.removeItem(at: launchAgentURL)
        Log.info("launch agent removed")
    }

    private func runLaunchctl(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            Log.info("launchctl \(arguments.joined(separator: " ")) -> \(process.terminationStatus)")
        } catch {
            Log.info("launchctl failed: \(error)")
        }
    }
}
