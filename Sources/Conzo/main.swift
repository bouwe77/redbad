import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let pane = PaneView(frame: NSRect(x: 0, y: 0, width: 900, height: 560))

        window = NSWindow(
            contentRect: pane.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Conzo"
        window.contentView = pane
        window.center()

        pane.onTitleChange = { [weak window] in window?.title = $0 }
        pane.onExit = { [weak window] in window?.close() }

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(pane.focusTarget)
        // Plain activate() leaves the window behind the terminal that ran `swift run`.
        NSApp.activate(ignoringOtherApps: true)

        pane.startShell(in: NSHomeDirectory())
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

func makeMenu() -> NSMenu {
    let main = NSMenu()
    func add(_ title: String, _ items: [(String, Selector, String)]) {
        let menu = NSMenu(title: title)
        for (name, action, key) in items {
            menu.addItem(withTitle: name, action: action, keyEquivalent: key)
        }
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
    }
    add("Conzo", [("Quit Conzo", #selector(NSApplication.terminate(_:)), "q")])
    add("File", [("Close", #selector(NSWindow.performClose(_:)), "w")])
    add("Edit", [
        ("Copy", #selector(NSText.copy(_:)), "c"),
        ("Paste", #selector(NSText.paste(_:)), "v"),
        ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    return main
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.mainMenu = makeMenu()
// Started with `swift run` there is no app bundle, so ask for a Dock icon and menu bar.
app.setActivationPolicy(.regular)
app.run()
