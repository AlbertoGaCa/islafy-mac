import AppKit
import ApplicationServices
import Foundation

final class SpotifyUIActions {
    private let queue = DispatchQueue(label: "com.albertogaca.islafy.spotify.actions", qos: .userInitiated)

    private static let lyricsNames = [
        "lyrics", "letras", "paroles", "songtext", "testo",
        "letra", "tekst", "sözler", "歌詞", "lirik"
    ]

    static func accessibilityTrusted(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func toggleLike(completion: @escaping (Bool) -> Void) {
        guard Self.accessibilityTrusted(prompt: true) else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        guard let spotify = spotifyApplication() else {
            DispatchQueue.main.async { completion(false) }
            return
        }

        let previous = NSWorkspace.shared.frontmostApplication
        spotify.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])

        queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.postLikeShortcut()
            self?.queue.asyncAfter(deadline: .now() + 0.25) {
                if let previous,
                   previous.processIdentifier != spotify.processIdentifier,
                   previous.bundleIdentifier != Bundle.main.bundleIdentifier {
                    previous.activate(options: [.activateAllWindows])
                }
                DispatchQueue.main.async {
                    completion(true)
                }
            }
        }
    }

    func openSpotifyLyrics(completion: @escaping (Bool) -> Void) {
        guard let spotify = spotifyApplication() else {
            Log.info("lyrics: Spotify is not running")
            DispatchQueue.main.async { completion(false) }
            return
        }

        // Match the Windows behavior: open Spotify first, then try to toggle
        // its lyrics pane. If Accessibility is missing, at least Spotify opens.
        spotify.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])

        guard Self.accessibilityTrusted(prompt: true) else {
            Log.info("lyrics: accessibility permission missing")
            DispatchQueue.main.async { completion(false) }
            return
        }
        let pid = spotify.processIdentifier

        queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            let appElement = AXUIElementCreateApplication(pid)
            let deadline = Date().addingTimeInterval(4)
            repeat {
                if self.toggleLyrics(in: appElement) {
                    DispatchQueue.main.async { completion(true) }
                    return
                }
                usleep(250_000)
            } while Date() < deadline

            Log.info("lyrics: button not found")
            DispatchQueue.main.async { completion(false) }
        }
    }

    func spotifyIsRunning() -> Bool {
        !NSRunningApplication.runningApplications(
            withBundleIdentifier: BuildInfo.spotifyBundleIdentifier
        ).isEmpty
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Shortcut

    private func postLikeShortcut() {
        let source = CGEventSource(stateID: .hidSystemState)
        let option: CGKeyCode = 0x3A
        let shift: CGKeyCode = 0x38
        let b: CGKeyCode = 0x0B

        func post(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else {
                return
            }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }

        post(option, down: true, flags: .maskAlternate)
        post(shift, down: true, flags: [.maskAlternate, .maskShift])
        post(b, down: true, flags: [.maskAlternate, .maskShift])
        usleep(40_000)
        post(b, down: false, flags: [.maskAlternate, .maskShift])
        post(shift, down: false, flags: [.maskAlternate, .maskShift])
        post(option, down: false, flags: [])
    }

    // MARK: - Accessibility tree

    private func toggleLyrics(in appElement: AXUIElement) -> Bool {
        guard let element = findLyricsElement(in: appElement) else {
            return false
        }

        let title = stringAttribute(element, kAXTitleAttribute as String) ?? ""
        let description = stringAttribute(element, kAXDescriptionAttribute as String) ?? ""
        let combined = "\(title) \(description)".lowercased()
        if combined.contains("hide") || combined.contains("ocultar") {
            return true
        }

        if let value = attribute(element, kAXValueAttribute as String) {
            if let number = value as? NSNumber, number.boolValue {
                return true
            }
            if let string = value as? String {
                let normalized = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if normalized == "1" || normalized == "true" || normalized == "on" {
                    return true
                }
            }
        }

        if let selected = attribute(element, kAXSelectedAttribute as String) as? NSNumber,
           selected.boolValue {
            return true
        }

        let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if result == .success {
            return true
        }

        if let role = stringAttribute(element, kAXRoleAttribute as String),
           role == kAXCheckBoxRole as String || role == "AXToggle" {
            let value: CFTypeRef = NSNumber(value: 1)
            let setResult = AXUIElementSetAttributeValue(
                element,
                kAXValueAttribute as CFString,
                value
            )
            return setResult == .success
        }

        Log.info("lyrics: press failed with \(result.rawValue)")
        return false
    }

    private func findLyricsElement(in root: AXUIElement) -> AXUIElement? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var index = 0
        var visited = 0

        while index < queue.count && visited < 8000 {
            let (element, depth) = queue[index]
            index += 1
            visited += 1

            let role = stringAttribute(element, kAXRoleAttribute as String) ?? ""
            let pressable = [
                kAXButtonRole as String,
                kAXCheckBoxRole as String,
                kAXMenuItemRole as String,
                kAXRadioButtonRole as String,
                "AXToggle"
            ].contains(role)

            if pressable {
                let names = [
                    stringAttribute(element, kAXTitleAttribute as String),
                    stringAttribute(element, kAXDescriptionAttribute as String),
                    stringAttribute(element, kAXHelpAttribute as String),
                    stringAttribute(element, kAXIdentifierAttribute as String)
                ].compactMap { $0 }

                if names.contains(where: isLyricsName) {
                    Log.info("lyrics: found \(role) names=\(names)")
                    return element
                }
            }

            if depth < 14 {
                for child in children(of: element) {
                    queue.append((child, depth + 1))
                }
            }
        }

        Log.info("lyrics: scanned \(visited) accessibility elements")
        return nil
    }

    private func isLyricsName(_ value: String) -> Bool {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return Self.lyricsNames.contains { normalized == $0 || normalized.contains($0) }
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        guard let raw = attribute(element, kAXChildrenAttribute as String) else { return [] }
        return raw as? [AXUIElement] ?? []
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return result == .success ? value : nil
    }

    private func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        if let string = attribute(element, name) as? String {
            return string
        }
        if let number = attribute(element, name) as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private func spotifyApplication() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(
            withBundleIdentifier: BuildInfo.spotifyBundleIdentifier
        ).first
    }
}
