import SwiftUI
import Carbon.HIToolbox

@main @MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var status: NSStatusItem!
    private let statusMenu = NSMenu()
    private var window: NSWindow?
    private var model: Model!
    private let navigation = Navigation()
    private var pauseItem: NSMenuItem?
    private var focusItem: NSMenuItem?
    private var focusHotKey: FocusHotKey?

    static func main() {
        let app = NSApplication.shared
        let delegate = Application()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let login = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        model = Model(demo: CommandLine.arguments.contains("--demo"))
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // Assigning status.menu would also intercept primary clicks.
        status.button?.target = self
        status.button?.action = #selector(statusClicked(_:))
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        let menu = statusMenu
        menu.autoenablesItems = false
        menu.addItem(withTitle: "Open Attention Dash", action: #selector(show), keyEquivalent: "o")
        if !model.demo {
            menu.addItem(withTitle: "Today’s timeline", action: #selector(today), keyEquivalent: "t")
            menu.addItem(withTitle: "Review last week", action: #selector(lastWeek), keyEquivalent: "")
            menu.addItem(.separator())
            focusHotKey = FocusHotKey { [weak self] in self?.toggleFocus() }
            model.focusShortcutAvailable = focusHotKey != nil
            focusItem = menu.addItem(withTitle: "Start focus", action: #selector(toggleFocus), keyEquivalent: "")
            if model.focusShortcutAvailable {
                focusItem?.keyEquivalent = "f"
                focusItem?.keyEquivalentModifierMask = [.command, .option, .shift]
            } else {
                menu.addItem(withTitle: "⌥⇧⌘F unavailable", action: nil, keyEquivalent: "").isEnabled = false
            }
            pauseItem = menu.addItem(withTitle: "Pause tracking", action: #selector(toggle), keyEquivalent: "p")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Attention Dash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        if model.demo {
            status.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Sample week")
            status.button?.toolTip = "Attention Dash · Sample week\nClick to open. Right-click for options."
        } else {
            updateStatus()
        }
        installShortcuts()
        if !login || model.message != nil { show() }
    }

    @objc private func statusClicked(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            button.highlight(true)
            defer { button.highlight(false) }
            statusMenu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: button.bounds.maxY), in: button)
        } else {
            show()
        }
    }

    private func installShortcuts() {
        let main = NSMenu()
        let appMenu = NSMenu()
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "Quit Attention Dash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        for (title, action, key) in [("Undo","undo:","z"), ("Cut","cut:","x"), ("Copy","copy:","c"),
                                     ("Paste","paste:","v"), ("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let windows = NSMenu(title: "Window")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = windows
        windows.addItem(withTitle: "Classification Rules", action: #selector(rules), keyEquivalent: "4")
        windows.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }

    private func updateStatus() {
        let (active, focusing) = withObservationTracking {
            (model.tracking, model.focusID != nil)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateStatus() }
        }
        let symbol = focusing ? "scope" : (active ? "chart.bar.xaxis" : "pause.circle")
        let description = focusing ? "Attention Dash · Focus active" : (active ? "Attention Dash" : "Attention Dash · Paused")
        status.length = focusing ? NSStatusItem.variableLength : NSStatusItem.squareLength
        status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        status.button?.imagePosition = focusing ? .imageLeading : .imageOnly
        status.button?.title = focusing ? " Focus" : ""
        status.button?.toolTip = "\(description)\nClick to open. Right-click for options."
        focusItem?.title = focusing ? "Stop focus" : "Start focus"
        focusItem?.isEnabled = active
        pauseItem?.title = active ? "Pause tracking" : "Resume tracking"
        pauseItem?.isEnabled = model.storageReady
    }

    @objc private func toggleFocus() {
        if !model.toggleFocus() { NSSound.beep() }
    }

    @objc private func toggle() { model.configure { $0.paused.toggle() } }

    @objc private func rules() {
        if window?.attachedSheet == nil { navigation.page = .rules }
    }

    @objc private func today() {
        show()
        guard window?.attachedSheet == nil else { return }
        navigation.preview = nil
        navigation.showDay(.now, model: model)
    }

    @objc private func lastWeek() {
        show()
        guard window?.attachedSheet == nil else { return }
        navigation.preview = nil
        model.select(Week.shift(.now, -1))
        navigation.open(.overview)
    }

    @objc private func show() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window == nil {
            let controller = NSHostingController(rootView: Dashboard(live: model, navigation: navigation))
            controller.sizingOptions = []
            let win = NSWindow(contentViewController: controller)
            win.delegate = self
            win.title = model.demo ? "Attention Dash · Sample week" : "Attention Dash"
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent = true
            win.styleMask.insert(.fullSizeContentView)
            win.isMovableByWindowBackground = true
            win.isReleasedWhenClosed = false
            win.setContentSize(NSSize(width: 1140, height: 770))
            win.minSize = NSSize(width: 960, height: 650)
            win.center()
            win.setFrameAutosaveName(model.demo ? "AttentionSample" : "AttentionReview")
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        model.visibilityChanged(true)
    }

    func windowWillClose(_ notification: Notification) {
        model.visibilityChanged(false)
        NSApp.setActivationPolicy(.accessory)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        model.visibilityChanged(window?.occlusionState.contains(.visible) == true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if model != nil { show() }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) { model?.refreshLogin() }
}
