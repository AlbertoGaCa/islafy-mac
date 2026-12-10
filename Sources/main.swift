import AppKit
import Darwin
import Foundation

let arguments = CommandLine.arguments

if arguments.contains("--version") {
    print("Islafy \(BuildInfo.version) (macOS)")
    exit(0)
}

if arguments.contains("--self-test") {
    SelfTest.run()
}

if arguments.contains("--probe") {
    _ = NSApplication.shared
    let service = MediaRemoteService()
    service.probeAndPrint()
    exit(0)
}

if let snapshotIndex = arguments.firstIndex(of: "--snapshot") {
    let directory = snapshotIndex + 1 < arguments.count ? arguments[snapshotIndex + 1] : "docs"
    var coverPath: String?
    if let coverIndex = arguments.firstIndex(of: "--cover"), coverIndex + 1 < arguments.count {
        coverPath = arguments[coverIndex + 1]
    }
    Snapshots.run(directory: directory, coverPath: coverPath)
    exit(0)
}

_ = NSApplication.shared
if !SingleInstance.acquire() {
    Log.info("another instance is already running")
    if let running = NSRunningApplication.runningApplications(
        withBundleIdentifier: BuildInfo.bundleIdentifier
    ).first {
        running.activate(options: [.activateAllWindows])
    }
    exit(0)
}

let delegate = AppDelegate()
NSApp.delegate = delegate
NSApp.setActivationPolicy(.accessory)
Log.info("launching Islafy \(BuildInfo.version)")
NSApp.run()
