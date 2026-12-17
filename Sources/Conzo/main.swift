import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// Every tab is its own window. macOS groups them into one window with a tab bar.
    private var windows: Set<NSWindow> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        newWindow(nil)
        // Plain activate() leaves the window behind the terminal that ran `swift run`.
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let busy = windows.filter(isBusy).count
        guard busy > 0 else { return .terminateNow }
        let text = busy == 1 ? "A program is still running. It will be stopped."
            : "Programs are still running in \(busy) tabs. They will be stopped."
        return confirm("Quit Conzo?", text, button: "Quit") ? .terminateNow : .terminateCancel
    }

    /// Called for Cmd+W and the close buttons, but not when the shell itself exits.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        !isBusy(sender)
            || confirm("Close this tab?", "A program is still running in it. It will be stopped.", button: "Close")
    }

    private func isBusy(_ window: NSWindow) -> Bool {
        (window.contentView as? PaneView)?.isRunningProgram ?? false
    }

    /// Enter confirms, Escape cancels.
    private func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Menu actions

    @objc func newWindow(_ sender: Any?) {
        let window = makeWindow()
        if let current = NSApp.mainWindow {
            window.setFrame(current.frame, display: false)
            let topLeft = NSPoint(x: current.frame.minX, y: current.frame.maxY)
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: topLeft))
        } else {
            window.center()
        }
        show(window, in: NSHomeDirectory())
    }

    /// macOS also calls this for the + button in the tab bar, and shows that button because this exists.
    @objc func newWindowForTab(_ sender: Any?) {
        guard let current = NSApp.mainWindow else { return newWindow(sender) }
        let directory = (current.contentView as? PaneView)?.currentDirectory
        let window = makeWindow()
        // Next to the current tab, also when that is not the last one.
        current.addTabbedWindow(window, ordered: .above)
        show(window, in: directory ?? NSHomeDirectory())
    }

    @objc func selectTab(_ sender: NSMenuItem) {
        guard let tabs = NSApp.mainWindow?.tabGroup?.windows, tabs.indices.contains(sender.tag - 1) else { return }
        tabs[sender.tag - 1].makeKeyAndOrderFront(nil)
    }

    // MARK: Windows

    private func makeWindow() -> NSWindow {
        let pane = PaneView(frame: NSRect(x: 0, y: 0, width: 900, height: 560))
        let window = NSWindow(
            contentRect: pane.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Conzo"
        window.contentView = pane
        window.delegate = self
        windows.insert(window)

        pane.onTitleChange = { [weak window] in window?.title = $0 }
        pane.onExit = { [weak window] in window?.close() }
        return window
    }

    private func show(_ window: NSWindow, in directory: String) {
        guard let pane = window.contentView as? PaneView else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(pane.focusTarget)
        pane.startShell(in: directory)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        (window.contentView as? PaneView)?.stopShell()
        windows.remove(window)
    }
}

func makeMenu() -> NSMenu {
    let main = NSMenu()
    func add(_ title: String, _ items: [(String, Selector, String)]) {
        let menu = NSMenu(title: title)
        for (index, (name, action, key)) in items.enumerated() {
            // The tag tells selectTab(_:) which tab is meant.
            menu.addItem(withTitle: name, action: action, keyEquivalent: key).tag = index + 1
        }
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
    }
    add("Conzo", [("Quit Conzo", #selector(NSApplication.terminate(_:)), "q")])
    add("File", [
        ("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
        ("New Tab", #selector(AppDelegate.newWindowForTab(_:)), "t"),
        ("Close", #selector(NSWindow.performClose(_:)), "w"),
    ])
    add("Edit", [
        ("Copy", #selector(NSText.copy(_:)), "c"),
        ("Paste", #selector(NSText.paste(_:)), "v"),
        ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    add("Tabs", (1...9).map { ("Go to Tab \($0)", #selector(AppDelegate.selectTab(_:)), "\($0)") })
    return main
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.mainMenu = makeMenu()
// Otherwise the system setting "Prefer tabs" could turn Cmd+N into a new tab.
NSWindow.allowsAutomaticWindowTabbing = false
// Started with `swift run` there is no app bundle, so ask for a Dock icon and menu bar.
app.setActivationPolicy(.regular)
app.run()
