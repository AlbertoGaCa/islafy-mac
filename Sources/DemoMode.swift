import Foundation

enum DemoMode {
    static var enabled: Bool {
        ProcessInfo.processInfo.environment["ISLAFY_DEMO"] == "1" ||
            CommandLine.arguments.contains("--demo")
    }

    static var debugHooksEnabled: Bool {
        ProcessInfo.processInfo.environment["ISLAFY_DEBUG"] == "1" ||
            CommandLine.arguments.contains("--debug-hooks")
    }
}
