import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var controller: IslandController!
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var loginItem: NSMenuItem!
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        controller = IslandController(demo: DemoMode.enabled)
        controller.onContextMenu = { [weak self] in
            self?.showMenuAtMouse()
        }

        setupStatusItem()
        buildMenu()
        controller.start()

        if DemoMode.debugHooksEnabled {
            DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.albertogaca.islafy.debug"),
                object: nil,
                queue: .main
            ) { [weak self] notification in
                self?.handleDebug(notification)
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.controller.reposition()
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.controller.reposition()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        controller.stop()
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.statusIcon()
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.toolTip = "Islafy"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func statusClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenuFromStatusItem()
        } else {
            controller.open()
        }
    }

    private func showMenuFromStatusItem() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func showMenuAtMouse() {
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func buildMenu() {
        menu.autoenablesItems = false
        menu.delegate = self

        let open = NSMenuItem(
            title: "Abrir Islafy",
            action: #selector(openIsland),
            keyEquivalent: ""
        )
        open.target = self
        menu.addItem(open)

        let visibility = NSMenuItem(
            title: "Mostrar/Ocultar isla (\(GlobalHotKey.displayName))",
            action: #selector(toggleIslandHidden),
            keyEquivalent: ""
        )
        visibility.target = self
        menu.addItem(visibility)

        let center = NSMenuItem(
            title: "Centrar isla",
            action: #selector(centerIsland),
            keyEquivalent: ""
        )
        center.target = self
        menu.addItem(center)

        menu.addItem(.separator())

        loginItem = NSMenuItem(
            title: "Iniciar al iniciar sesión",
            action: #selector(toggleLoginItem),
            keyEquivalent: ""
        )
        loginItem.target = self
        menu.addItem(loginItem)

        let permissions = NSMenuItem(title: "Permisos", action: nil, keyEquivalent: "")
        let permissionsMenu = NSMenu()
        let accessibility = NSMenuItem(
            title: "Accesibilidad…",
            action: #selector(openAccessibility),
            keyEquivalent: ""
        )
        accessibility.target = self
        permissionsMenu.addItem(accessibility)
        let automation = NSMenuItem(
            title: "Automatización…",
            action: #selector(openAutomation),
            keyEquivalent: ""
        )
        automation.target = self
        permissionsMenu.addItem(automation)
        permissions.submenu = permissionsMenu
        menu.addItem(permissions)

        menu.addItem(.separator())

        let about = NSMenuItem(
            title: "Acerca de Islafy",
            action: #selector(showAbout),
            keyEquivalent: ""
        )
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(
            title: "Salir de Islafy",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = AppSettings.shared.startAtLogin ? .on : .off
    }

    // MARK: - Menu actions

    @objc private func openIsland() {
        controller.open()
    }

    @objc private func toggleIslandHidden() {
        controller.toggleHidden()
    }

    @objc private func centerIsland() {
        controller.centerIsland()
    }

    @objc private func toggleLoginItem() {
        let enabled = !AppSettings.shared.startAtLogin
        do {
            try AppSettings.shared.setStartAtLogin(enabled)
            controller.displayToast(
                enabled
                    ? "Islafy se abrirá al iniciar sesión"
                    : "Islafy ya no se abrirá al iniciar sesión"
            )
        } catch {
            Log.info("settings: \(error)")
            controller.displayToast("No pude cambiar el inicio automático")
        }
        loginItem.state = AppSettings.shared.startAtLogin ? .on : .off
    }

    @objc private func openAccessibility() {
        controller.actions.openAccessibilitySettings()
    }

    @objc private func openAutomation() {
        controller.actions.openAutomationSettings()
    }

    @objc private func showAbout() {
        let previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Islafy \(BuildInfo.version)"
        alert.informativeText = """
        Una Dynamic Island nativa para Spotify en macOS.

        Hecha con Swift y AppKit. Sin Electron, sin WebView.
        Licencia MIT. No está afiliada a Spotify AB.

        \(BuildInfo.repository)
        """
        alert.icon = NSApp.applicationIconImage
        alert.addButton(withTitle: "Cerrar")
        alert.runModal()
        previous?.activate(options: [.activateAllWindows])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func handleDebug(_ notification: Notification) {
        let action = notification.userInfo?["action"] as? String ?? ""
        let path = notification.userInfo?["path"] as? String ?? "/tmp/islafy-live.png"
        Log.info("debug action: \(action)")
        switch action {
        case "open":
            controller.debugOpen()
        case "close":
            controller.debugClose()
        case "lyrics":
            controller.debugOpenLyrics()
        case "closelyrics":
            controller.debugCloseLyrics()
        case "toast":
            controller.displayToast("Me gusta actualizado")
        case "snapshot":
            controller.debugSnapshot(to: path)
        case "togglehidden":
            controller.debugToggleHidden()
        case "center":
            controller.debugCenter()
        case "quit":
            NSApp.terminate(nil)
        default:
            break
        }
    }

    // MARK: - Icon

    private static func statusIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.setStroke()
            let pill = NSBezierPath(
                roundedRect: NSRect(x: 1, y: 5.5, width: 16, height: 7),
                xRadius: 3.5,
                yRadius: 3.5
            )
            pill.lineWidth = 1.5
            pill.stroke()

            NSColor.black.setFill()
            for (index, height) in [CGFloat(3), 5, 3.5].enumerated() {
                let bar = NSRect(
                    x: 6 + CGFloat(index) * 2.4,
                    y: 9 - height / 2,
                    width: 1.5,
                    height: height
                )
                NSBezierPath(roundedRect: bar, xRadius: 0.75, yRadius: 0.75).fill()
            }
            _ = rect
            return true
        }
        image.isTemplate = true
        return image
    }
}
