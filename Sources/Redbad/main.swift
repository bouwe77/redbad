import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    /// Every tab is its own window. macOS groups them into one window with a tab bar.
    private var windows: Set<NSWindow> = []

    /// A link that started Redbad. It is opened after the layouts that open at start, so its window ends up in front.
    private var linkedLayout: String?
    private var isLaunched = false

    private lazy var companion = Companion(
        tabs: { [unowned self] in tabsByWindow().map { $0.compactMap { tab($0) } } },
        go: { [unowned self] in go(to: $0) }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        isLaunched = true
        // First, so the terminal windows end up in front of it.
        if Companion.wasOpen { companion.window.orderFront(nil) }
        if let problem = openLayoutsAtStart() { report(problem) }
        if let linkedLayout { showLayout(linkedLayout) }
        if windows.isEmpty { newWindow(nil) }
        // Plain activate() leaves the window behind the terminal that ran `swift run`.
        NSApp.activate(ignoringOtherApps: true)
    }

    /// For links such as redbad://layout/MONEY, from `open` in Terminal or from other apps.
    /// macOS starts Redbad first when it isn't running.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.host()?.lowercased() == "claude" {
                updateClaude(url)
                continue
            }
            var name = String(url.path(percentEncoded: false).dropFirst())
            guard url.host()?.lowercased() == "layout", !name.isEmpty else {
                report("Redbad can't open this link: \(url.absoluteString)\nUse redbad://layout/ and the name of a layout.")
                continue
            }
            // Links are often typed by hand, so capitals don't matter. An exact match wins.
            let names = (try? Config.load())?.layouts.keys.map { $0 } ?? []
            if !names.contains(name), let match = names.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                name = match
            }
            if isLaunched { showLayout(name) } else { linkedLayout = name }
        }
    }

    /// From Claude Code hooks: redbad://claude?pane=<REDBAD_PANE>&state=<working, input, done or end>.
    private func updateClaude(_ url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in query.first { $0.name == name }?.value }
        let tabs = windows.compactMap(tab)
        // A pane that is gone, or a hook from another terminal app.
        guard let tab = tabs.first(where: { $0.panes.contains { $0.id == value("pane") } }),
              let pane = tab.panes.first(where: { $0.id == value("pane") }) else { return }
        var state = value("state").flatMap(ClaudeState.init)
        let isLookedAt = tab.isLookedAt(pane)
        if state == .done, isLookedAt { state = .idle }
        if state == .input || state == .done, !isLookedAt, pane.claude != state { NSSound(named: "Glass")?.play() }
        pane.claude = state
        companion.refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A question is already open.
        guard NSApp.modalWindow == nil else { return .terminateCancel }
        let running = windows.compactMap(tab).map(\.runningPrograms).reduce(0, +)
        return confirmStopping(running, "Quit Redbad?", button: "Quit") ? .terminateNow : .terminateCancel
    }

    /// Called when a whole tab closes, but not when its last shell exits by itself.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        confirmStopping(tab(sender)?.runningPrograms ?? 0, "Close this tab?", button: "Close")
    }

    /// Doesn't ask anything when no programs are running.
    private func confirmStopping(_ programs: Int, _ title: String, button: String) -> Bool {
        switch programs {
        case 0: true
        case 1: confirm(title, "A program is still running. It will be stopped.", button: button)
        default: confirm(title, "\(programs) programs are still running. They will be stopped.", button: button)
        }
    }

    /// Enter confirms, Escape cancels.
    private func confirm(_ title: String, _ text: String, button: String, cancel: String = "Cancel") -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: cancel).keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Layouts

    /// In order of name. The first one ends up in front. Returns what went wrong, if anything.
    private func openLayoutsAtStart() -> String? {
        let config: Config
        do { config = try Config.load() } catch { return explain(error) }
        let names = config.layouts.filter(\.value.openAtStart).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let opened = names.map { open(config.layouts[$0]!.tabs, named: $0, after: windows.max { $0.windowNumber < $1.windowNumber }) }
        opened.first?.makeKeyAndOrderFront(nil)
        return nil
    }

    /// Opens a layout in a new window and returns its first tab.
    @discardableResult
    private func open(_ layout: [LayoutPart], named name: String, after previous: NSWindow?, frame: NSRect? = nil) -> NSWindow {
        let first = makeWindow(named: name, layout: layout)
        if let frame { first.setFrame(frame, display: false) } else { place(first, after: previous) }
        var last = first
        for (index, part) in layout.enumerated() {
            let window = index == 0 ? first : makeWindow(named: name, layout: layout)
            if index > 0 { last.addTabbedWindow(window, ordered: .above) }
            window.makeKeyAndOrderFront(nil)
            tab(window)?.start(part)
            last = window
        }
        first.makeKeyAndOrderFront(nil)
        return first
    }

    /// Shows a message when the file has a mistake.
    private func loadConfig() -> Config? {
        do { return try Config.load() } catch {
            report(explain(error))
            return nil
        }
    }

    private func loadLayout(_ name: String) -> [LayoutPart]? {
        guard let config = loadConfig() else { return nil }
        if config.layouts[name] == nil { report("There is no layout with the name \"\(name)\".") }
        return config.layouts[name]?.tabs
    }

    /// Shows the message a moment later, when the windows are there: without any window, closing it would quit the app.
    private func report(_ problem: String) {
        perform(#selector(showConfigProblem(_:)), with: problem, afterDelay: 0)
    }

    @objc func checkLayouts(_ sender: Any?) { _ = loadConfig() }

    @objc func openLayout(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { showLayout(name) }
    }

    /// Brings the window of a layout to the front, or opens the layout if it isn't open.
    private func showLayout(_ name: String) {
        if let open = windows.first(where: { tab($0)?.name == name && tab($0)?.layout != nil }) {
            let front = open.tabGroup?.selectedWindow ?? open
            if front.isMiniaturized { front.deminiaturize(nil) }
            front.makeKeyAndOrderFront(nil)
        } else if let layout = loadLayout(name) {
            open(layout, named: name, after: NSApp.mainWindow.flatMap(tab)?.window ?? windows.max { $0.windowNumber < $1.windowNumber })
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Replaces the current window with the latest version of its layout.
    @objc func reopenLayout(_ sender: Any?) {
        guard let current = NSApp.mainWindow, let name = tab(current)?.name,
              let old = tabsByWindow().first(where: { $0.contains(current) }),
              let layout = loadLayout(name) else { return }
        let running = old.compactMap(tab).map(\.runningPrograms).reduce(0, +)
        guard confirmStopping(running, "Reopen \(name)?", button: "Reopen") else { return }
        // Stop first, so a server has released its port before the new one starts.
        old.compactMap(tab).forEach { $0.stop() }
        // Close last: without any window, the app would quit.
        open(layout, named: name, after: nil, frame: current.frame)
        old.forEach { $0.close() }
    }

    /// Saves all tabs of the current window as a layout, with the name you choose.
    @objc func saveLayout(_ sender: Any?) {
        guard let current = NSApp.mainWindow, let group = tabsByWindow().first(where: { $0.contains(current) }),
              var config = loadConfig() else { return }
        let tabs = group.compactMap(tab)
        let others = Set(windows.subtracting(group).compactMap(tab).map(\.name))
        var name = tabs[0].name
        var note = "Choose a name to save this window as a layout."
        while true {
            guard let chosen = askName(name, note) else { return }
            name = chosen
            if others.contains(name) {
                note = "Another window is already called \(name). Choose another name."
                continue
            }
            // Replacing the layout of this window itself needs no question.
            let isOwn = tabs[0].name == name && tabs[0].layout != nil
            if config.layouts[name] == nil || isOwn
                || confirm("Replace the layout \(name)?", "There is already a layout with this name.", button: "Replace") { break }
        }

        let layout = tabs.map { $0.layoutPart() }
        // openAtStart is only in the file, so it stays as it was.
        config.layouts[name] = Layout(openAtStart: config.layouts[name]?.openAtStart ?? false, tabs: layout)
        do { try config.save() } catch {
            NSAlert(error: error).runModal()
            return
        }
        for tab in tabs {
            (tab.name, tab.layout) = (name, layout)
            tab.keepAsSaved()
        }
    }

    /// Returns nil when cancelled or empty.
    private func askName(_ name: String, _ text: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Save Window as Layout"
        alert.informativeText = text
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let field = NSTextField(string: name)
        field.frame.size.width = 260
        alert.accessoryView = field
        // Selected, so typing replaces it.
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let chosen = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return chosen.isEmpty ? nil : chosen
    }

    @objc private func showConfigProblem(_ text: String) {
        if Config.isFolderMissing {
            if confirm("Redbad can't find your config", text, button: "Choose Config Folder…", cancel: "Close") { chooseConfigFolder(nil) }
        } else if confirm("There is a problem with your config", text, button: "Open Settings", cancel: "Close") {
            openSettings(nil)
        }
    }

    /// Opens the file in the default text editor. The default app for JSON files is often a browser.
    @objc func openSettings(_ sender: Any?) {
        let file = Config.file
        // Otherwise it would create the folder, perhaps where a disk should be.
        if Config.isFolderMissing { return report(FolderMissing().errorDescription!) }
        do {
            if !FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Config.example.write(to: file, atomically: true, encoding: .utf8)
            }
            try Process.run(URL(filePath: "/usr/bin/open"), arguments: ["-t", file.path])
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Uses the file in the folder you choose. Copies the current file there if it has none yet. The old file stays.
    @objc func chooseConfigFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.message = "Choose a folder for redbad-config.json. If it has none yet, Redbad copies your current one there."
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = Config.isFolderMissing ? FileManager.default.homeDirectoryForCurrentUser : Config.folder
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        let old = Config.file.resolvingSymlinksInPath()
        let new = folder.appending(path: Config.file.lastPathComponent)
        let files = FileManager.default
        do {
            if !files.fileExists(atPath: new.path), files.fileExists(atPath: old.path) { try files.copyItem(at: old, to: new) }
            Config.folder = folder
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    // MARK: Menu actions

    @objc func newWindow(_ sender: Any?) {
        // A layout that isn't open keeps its name too.
        let layouts = (try? Config.load())?.layouts.keys.map { $0 } ?? []
        let window = makeWindow(named: randomWindowName(except: Set(windows.compactMap(tab).map(\.name) + layouts)))
        place(window, after: NSApp.mainWindow.flatMap(tab)?.window)
        show(window, in: NSHomeDirectory())
    }

    /// A bit lower and to the right of the previous window, with the same size.
    private func place(_ window: NSWindow, after previous: NSWindow?) {
        guard let previous else { return window.center() }
        window.setFrame(previous.frame, display: false)
        let topLeft = NSPoint(x: previous.frame.minX, y: previous.frame.maxY)
        window.setFrameTopLeftPoint(window.cascadeTopLeft(from: topLeft))
    }

    /// macOS also calls this for the + button in the tab bar, and shows that button because this exists.
    @objc func newWindowForTab(_ sender: Any?) {
        guard let current = NSApp.mainWindow else { return newWindow(sender) }
        guard let currentTab = tab(current) else { return }
        let directory = currentTab.focused.currentDirectory
        let window = makeWindow(named: currentTab.name, layout: currentTab.layout)
        // Next to the current tab, also when that is not the last one.
        current.addTabbedWindow(window, ordered: .above)
        show(window, in: directory ?? NSHomeDirectory())
    }

    /// Shows all windows, tabs and panes, and the other layouts, in a menu in the middle of the current window.
    /// A window with one tab, or a tab with one pane, doesn't get an extra level.
    @objc func showOverview(_ sender: Any?) {
        settleNames()
        let menu = NSMenu()
        /// Every item goes to a pane. For a window or tab that is the pane that had focus last.
        func add(_ title: String, _ pane: PaneView, level: Int) {
            let item = NSMenuItem(title: title, action: #selector(goToPane(_:)), keyEquivalent: "")
            item.representedObject = pane
            item.indentationLevel = level * 2
            menu.addItem(item)
        }
        func addPanes(of tab: TabView, level: Int) {
            for pane in tab.panes { add(pane.summary, pane, level: level) }
        }
        let config = try? Config.load()
        menu.addItem(.sectionHeader(title: "Open"))
        for windows in tabsByWindow() {
            let tabs = windows.compactMap(tab)
            guard let front = windows[0].tabGroup?.selectedWindow.flatMap(tab) ?? tabs.first else { continue }
            let isSingle = tabs.count == 1 && front.panes.count == 1
            add(isSingle ? "\(front.name) - \(front.focused.summary)" : front.name, front.focused, level: 0)
            menu.items.last?.state = NSApp.mainWindow.map(windows.contains) == true ? .on : .off
            if let config {
                let saved = front.layout == nil ? nil : config.layouts[front.name]?.tabs
                let badge = saved == nil ? "not saved" : saved == front.layout ? nil : "changed"
                menu.items.last?.badge = badge.map { NSMenuItemBadge(string: $0) }
            }
            if isSingle { continue }
            if tabs.count == 1 {
                addPanes(of: front, level: 1)
                continue
            }
            for (index, tab) in tabs.enumerated() {
                // The same number as in Cmd+1 to Cmd+9.
                let isSplit = tab.panes.count > 1
                add(isSplit ? "Tab \(index + 1)" : tab.focused.summary, tab.focused, level: 1)
                if isSplit { addPanes(of: tab, level: 2) }
            }
        }
        if let config {
            let open = windows.compactMap(tab).map(\.name)
            let closed = config.layouts.keys.filter { !open.contains($0) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            if !closed.isEmpty { menu.addItem(.sectionHeader(title: "Layouts")) }
            for name in closed {
                menu.addItem(withTitle: name, action: #selector(openLayout(_:)), keyEquivalent: "").representedObject = name
            }
        } else {
            menu.addItem(.sectionHeader(title: "Layouts"))
            menu.addItem(withTitle: "Layouts can't be read…", action: #selector(checkLayouts(_:)), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "New Window", action: #selector(newWindow(_:)), keyEquivalent: "n")

        // Without a current window, such as when all are minimized, use the screen.
        guard let area = NSApp.mainWindow?.frame ?? NSScreen.main?.visibleFrame else { return }
        let topLeft = NSPoint(x: area.midX - menu.size.width / 2, y: area.midY + menu.size.height / 2)
        menu.popUp(positioning: nil, at: topLeft, in: nil)
    }

    @objc func goToPane(_ sender: NSMenuItem) {
        if let pane = sender.representedObject as? PaneView { go(to: pane) }
    }

    private func go(to pane: PaneView) {
        // No window means the pane closed while the menu or companion was open.
        guard let window = pane.window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        tab(window)?.focus(pane)
    }

    @objc func toggleCompanion(_ sender: Any?) { companion.toggle() }

    /// In the companion, Cmd+1 and Cmd+2 switch between its views.
    @objc func selectTab(_ sender: NSMenuItem) {
        if NSApp.mainWindow === companion.window { return companion.show(CompanionModel.Page(rawValue: sender.tag)) }
        guard let tabs = NSApp.mainWindow?.tabGroup?.windows, tabs.indices.contains(sender.tag - 1) else { return }
        tabs[sender.tag - 1].makeKeyAndOrderFront(nil)
    }

    /// The tag is -1 for the previous tab and 1 for the next. Continues at the other end.
    /// macOS has actions for this too, but they did nothing in our tests.
    @objc func stepTab(_ sender: NSMenuItem) {
        guard let window = NSApp.mainWindow, let tabs = window.tabGroup?.windows,
              let index = tabs.firstIndex(of: window) else { return }
        tabs[(index + sender.tag + tabs.count) % tabs.count].makeKeyAndOrderFront(nil)
    }

    @objc func splitPane(_ sender: NSMenuItem) {
        guard let direction = Direction(rawValue: sender.tag) else { return }
        NSApp.mainWindow.flatMap(tab)?.split(direction)
    }

    @objc func moveToPane(_ sender: NSMenuItem) {
        guard let direction = Direction(rawValue: sender.tag) else { return }
        NSApp.mainWindow.flatMap(tab)?.moveFocus(direction)
    }

    /// Closes the current pane, or the tab if it is the only one.
    @objc func closePane(_ sender: Any?) {
        guard let window = NSApp.mainWindow else { return }
        // The companion.
        guard let tab = tab(window) else { return window.performClose(sender) }
        guard tab.panes.count > 1 else { return window.performClose(sender) }
        let pane = tab.focused
        if confirmStopping(pane.isRunningProgram ? 1 : 0, "Close this pane?", button: "Close") { tab.close(pane) }
    }

    /// The standard window of macOS, with the name, icon and version from Info.plist.
    /// Without the build number, which install.sh sets to the same version: otherwise it shows twice.
    @objc func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.version: ""])
    }

    /// Closes all tabs of the current window. Asks first if programs are still running.
    @objc func closeWindow(_ sender: Any?) {
        guard let current = NSApp.mainWindow, let tabs = tabsByWindow().first(where: { $0.contains(current) }) else { return }
        let running = tabs.compactMap(tab).map(\.runningPrograms).reduce(0, +)
        guard confirmStopping(running, "Close this window?", button: "Close") else { return }
        tabs.forEach { $0.close() }
    }

    /// macOS calls this before it shows a menu or looks for a shortcut.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        // Only list the tabs that exist.
        if menuItem.action == #selector(selectTab(_:)) {
            let count = NSApp.mainWindow === companion.window ? 2 : NSApp.mainWindow?.tabGroup?.windows.count ?? 1
            menuItem.isHidden = menuItem.tag > count
        }
        if menuItem.action == #selector(reopenLayout(_:)), NSApp.mainWindow.flatMap(tab)?.layout == nil { return false }
        if menuItem.action == #selector(chooseConfigFolder(_:)) {
            menuItem.subtitle = (Config.folder.path as NSString).abbreviatingWithTildeInPath
        }
        // No shortcuts while a question is open.
        return NSApp.modalWindow == nil
    }

    // MARK: Windows

    private func tab(_ window: NSWindow) -> TabView? { window.contentView as? TabView }

    /// What you see as one window is one NSWindow per tab. Oldest window first, so the order stays the same.
    private func tabsByWindow() -> [[NSWindow]] {
        var seen: Set<NSWindow> = []
        return windows.sorted { $0.windowNumber < $1.windowNumber }.compactMap { window in
            guard !seen.contains(window) else { return nil }
            let tabs = window.tabGroup?.windows.filter(windows.contains) ?? []
            let all = tabs.isEmpty ? [window] : tabs
            seen.formUnion(all)
            return all
        }
    }

    /// Dragging a tab to another window, or out of one, can change the name it should have.
    @objc private func settleNames() {
        let groups = tabsByWindow()
        let moved = groups.indices.lazy.compactMap { index in
            NSApp.mainWindow.flatMap(groups[index].firstIndex(of:)).map { (window: index, tab: $0) }
        }.first
        let names = settledNames(groups.map { $0.map { tab($0)?.name ?? "" } }, moved: moved)
        for (windows, name) in zip(groups, names) {
            let tabs = windows.compactMap(tab)
            // A window with a new name doesn't belong to a layout.
            let layout = tabs.first { $0.name == name }?.layout
            for tab in tabs where tab.name != name { (tab.name, tab.layout) = (name, layout) }
        }
    }

    /// Waits until dragging is done: until then macOS is still moving tabs around.
    private func settleNamesSoon() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(settleNames), object: nil)
        perform(#selector(settleNames), with: nil, afterDelay: 0.1, inModes: [.default])
    }

    func windowDidBecomeMain(_ notification: Notification) { settleNamesSoon() }
    func windowDidMove(_ notification: Notification) { settleNamesSoon() }

    private func makeWindow(named name: String, layout: [LayoutPart]? = nil) -> NSWindow {
        let tab = TabView(frame: NSRect(x: 0, y: 0, width: 900, height: 560))
        let window = NSWindow(
            contentRect: tab.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 300, height: 200)
        window.contentView = tab
        tab.name = name
        tab.layout = layout
        window.delegate = self
        windows.insert(window)

        tab.onEmpty = { [weak window] in window?.close() }
        return window
    }

    private func show(_ window: NSWindow, in directory: String) {
        window.makeKeyAndOrderFront(nil)
        tab(window)?.start(in: directory)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        tab(window)?.stop()
        windows.remove(window)
    }
}

func makeMenu() -> NSMenu {
    let main = NSMenu()
    func add(_ title: String, _ items: [NSMenuItem]) {
        let menu = NSMenu(title: title)
        menu.items = items
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
    }
    /// The tag tells the action which tab or direction is meant.
    func item(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = [], tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers.union(.command)
        item.tag = tag
        return item
    }
    func arrow(_ key: Int) -> String { String(UnicodeScalar(key)!) }
    let left = arrow(NSLeftArrowFunctionKey), right = arrow(NSRightArrowFunctionKey)
    let directions: [(String, String, Direction)] = [
        ("Left", left, .left), ("Right", right, .right),
        ("Up", arrow(NSUpArrowFunctionKey), .up), ("Down", arrow(NSDownArrowFunctionKey), .down),
    ]

    add("Redbad", [
        NSMenuItem(title: "About Redbad", action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: ""),
        .separator(),
        item("Settings…", #selector(AppDelegate.openSettings(_:)), ","),
        item("Choose Config Folder…", #selector(AppDelegate.chooseConfigFolder(_:)), ""),
        .separator(),
        item("Quit Redbad", #selector(NSApplication.terminate(_:)), "q"),
    ])
    add("File", [
        item("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
        item("New Tab", #selector(AppDelegate.newWindowForTab(_:)), "t"),
        item("Overview…", #selector(AppDelegate.showOverview(_:)), "k"),
        item("Companion", #selector(AppDelegate.toggleCompanion(_:)), "k", .shift),
        item("Close Pane", #selector(AppDelegate.closePane(_:)), "w"),
        item("Close Window", #selector(AppDelegate.closeWindow(_:)), "w", .shift),
    ])
    add("Edit", [
        item("Copy", #selector(NSText.copy(_:)), "c"),
        item("Paste", #selector(NSText.paste(_:)), "v"),
        item("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    add("Panes", directions.map { name, key, direction in
        item("Add Pane \(name)", #selector(AppDelegate.splitPane(_:)), key, .shift, tag: direction.rawValue)
    } + [.separator()] + directions.map { name, key, direction in
        item("Go to Pane \(name)", #selector(AppDelegate.moveToPane(_:)), key, tag: direction.rawValue)
    })
    add("Tabs", [
        item("Previous Tab", #selector(AppDelegate.stepTab(_:)), left, .option, tag: -1),
        item("Next Tab", #selector(AppDelegate.stepTab(_:)), right, .option, tag: 1),
        .separator(),
    ] + (1...9).map { item("Go to Tab \($0)", #selector(AppDelegate.selectTab(_:)), "\($0)", tag: $0) })
    add("Layouts", [
        item("Save Window as Layout…", #selector(AppDelegate.saveLayout(_:)), "s"),
        item("Reopen Layout", #selector(AppDelegate.reopenLayout(_:)), "r"),
    ])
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
