import AppKit
import SwiftUI

/// What Claude Code does in a pane. Its hooks tell Redbad through redbad://claude links.
enum ClaudeState: String {
    case working, input, done, idle

    /// The order in the list: what needs action comes first.
    var rank: Int {
        switch self {
        case .input: 0
        case .done: 1
        case .working: 2
        case .idle: 3
        }
    }
}

/// A window next to the terminal windows that shows what goes on in their panes:
/// Claude sessions, and the programs that are running.
@MainActor
final class Activity: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let model = ActivityModel()
    /// The tabs of every terminal window, in the order they are shown.
    private let tabs: @MainActor () -> [[TabView]]
    private let go: @MainActor (PaneView) -> Void
    private var timer: Timer?
    private var keyMonitor: Any?

    init(tabs: @escaping @MainActor () -> [[TabView]], go: @escaping @MainActor (PaneView) -> Void) {
        self.tabs = tabs
        self.go = go
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 460),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Activity"
        window.isReleasedWhenClosed = false
        // Never part of a terminal window.
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 260, height: 200)
        window.contentView = NSHostingView(rootView: ActivityView(model: model, go: go))
        window.delegate = self
        // Restores the place and size it had before, if any. Saved under its old name, Companion.
        window.center()
        window.setFrameAutosaveName("Companion")
        // Sees the keys before the menu and SwiftUI do.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            let isHandled = MainActor.assumeIsolated { self?.handle(event) == true }
            return isHandled ? nil : event
        }
    }

    /// Cmd+1 to Cmd+9 go to the first nine rows. Holding Cmd shows their numbers.
    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === window else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.type == .flagsChanged {
            model.showsNumbers = modifiers == .command
            return false
        }
        guard modifiers == .command, let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(digit) else {
            return false
        }
        let rows = model.rows
        if rows.indices.contains(digit - 1) {
            model.selected = rows[digit - 1].id
            go(rows[digit - 1].pane)
        }
        return true
    }

    func windowDidResignKey(_ notification: Notification) {
        // The window doesn't hear Cmd being let go when it is not in front.
        model.showsNumbers = false
    }

    /// Whether it was open when Redbad quit. Saved under its old name, Companion. Open the first time.
    static var wasOpen: Bool {
        get { UserDefaults.standard.object(forKey: "companionOpen") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "companionOpen") }
    }

    /// Closes it when it is in front, and otherwise brings it to the front.
    func toggle() {
        if window.isKeyWindow { window.performClose(nil) } else { show() }
    }

    /// Without key, it only comes on screen, behind the window you work in.
    func show(key: Bool = true) {
        refresh()
        // macOS sends no event when a program starts or stops in a pane, so look again and again.
        timer = timer ?? Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        guard key else { return window.orderFront(nil) }
        window.makeKeyAndOrderFront(nil)
        model.focusRequests += 1
        Self.wasOpen = true
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        Self.wasOpen = false
    }

    /// A Claude hook reached Redbad, so the hooks are set up and Claude rows can show.
    func noteClaude() {
        model.usesClaude = true
    }

    func refresh() {
        var claude: [ActivityRow] = []
        var programs: [ActivityRow] = []
        for windowTabs in tabs() {
            for (index, tab) in windowTabs.enumerated() {
                // Counted from the left, as in the tab bar.
                let location = windowTabs.count > 1 ? "\(tab.name) › Tab \(index + 1)" : tab.name
                for pane in tab.panes {
                    // Claude stopped without its SessionEnd hook, for example when it crashed.
                    if pane.claude != nil, !pane.isRunningProgram { pane.claude = nil }
                    if let state = pane.claude {
                        claude.append(ActivityRow(pane: pane, title: pane.title, detail: "\(location) · \(pane.folder ?? "")", state: state, since: pane.claudeSince))
                    } else if pane.isRunningProgram {
                        programs.append(ActivityRow(pane: pane, title: pane.program ?? pane.title, detail: "\(location) · \(pane.folder ?? "")", ports: pane.listeningPorts))
                    }
                }
            }
        }
        // Stable, so rows with the same state keep the order of the windows.
        model.claude = claude.enumerated().sorted { ($0.element.state!.rank, $0.offset) < ($1.element.state!.rank, $1.offset) }.map(\.element)
        model.programs = programs
    }
}

@MainActor @Observable
final class ActivityModel {
    var claude: [ActivityRow] = []
    var programs: [ActivityRow] = []

    // Saved in the app settings: they are clicked, not written by hand like the config file.
    /// Until a Claude hook reaches Redbad, there are no Claude rows and no filters.
    var usesClaude = UserDefaults.standard.bool(forKey: "usesClaude") {
        didSet { UserDefaults.standard.set(usesClaude, forKey: "usesClaude") }
    }
    var showsClaude = UserDefaults.standard.object(forKey: "showsClaude") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsClaude, forKey: "showsClaude") }
    }
    var showsPrograms = UserDefaults.standard.object(forKey: "showsPrograms") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsPrograms, forKey: "showsPrograms") }
    }
    var selected: ObjectIdentifier?
    /// While Cmd is held down: shows which row Cmd+1 to Cmd+9 go to.
    var showsNumbers = false
    /// Goes up each time the window is shown, so the list gets the keyboard focus again.
    var focusRequests = 0

    /// Claude first, so what needs action gets the low numbers of Cmd+1 to Cmd+9.
    var rows: [ActivityRow] {
        guard usesClaude else { return programs }
        return (showsClaude ? claude : []) + (showsPrograms ? programs : [])
    }

    var emptyText: String {
        if !usesClaude { return "No programs are running." }
        if !showsClaude, !showsPrograms { return "Turn on Claude or Programs to see them." }
        return "No Claude sessions or programs are running."
    }
}

struct ActivityRow: Identifiable {
    let pane: PaneView
    let title: String
    let detail: String
    var state: ClaudeState?
    var since: Date?
    var ports: [Int] = []

    var id: ObjectIdentifier { ObjectIdentifier(pane) }
}

private struct ActivityView: View {
    @Bindable var model: ActivityModel
    let go: @MainActor (PaneView) -> Void
    @FocusState private var hasFocus: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.usesClaude {
                HStack(spacing: 16) {
                    Toggle("Claude", isOn: $model.showsClaude)
                    Toggle("Programs", isOn: $model.showsPrograms)
                    Spacer()
                }
                .toggleStyle(.checkbox)
                .padding(10)
                Divider()
            }
            if model.rows.isEmpty {
                Text(model.emptyText)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                                RowView(row: row, isSelected: row.id == model.selected,
                                        number: model.showsNumbers && index < 9 ? index + 1 : nil)
                                    .id(row.id)
                                    .onTapGesture {
                                        model.selected = row.id
                                        go(row.pane)
                                    }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selected) { _, id in
                        if let id { scroller.scrollTo(id) }
                    }
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.return) {
            guard let row = model.rows.first(where: { $0.id == model.selected }) else { return .ignored }
            go(row.pane)
            return .handled
        }
        .onChange(of: model.focusRequests, initial: true) { hasFocus = true }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let rows = model.rows
        guard !rows.isEmpty else { return .ignored }
        let index = rows.firstIndex { $0.id == model.selected }.map { $0 + step } ?? (step > 0 ? 0 : rows.count - 1)
        model.selected = rows[min(max(index, 0), rows.count - 1)].id
        return .handled
    }
}

private struct RowView: View {
    let row: ActivityRow
    let isSelected: Bool
    let number: Int?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let number {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 4).stroke(.secondary))
                } else {
                    indicator
                }
            }
            .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.system(size: 13, weight: needsAction ? .semibold : .regular))
                Text(row.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 0)
            if let label {
                Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
            }
            ForEach(row.ports, id: \.self) { port in
                // Opens the dev server in the browser.
                Link(":\(port)", destination: URL(string: "http://localhost:\(port)")!)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.accentColor.opacity(0.25) : .clear))
        .contentShape(Rectangle())
    }

    private var needsAction: Bool { row.state == .input || row.state == .done }

    @ViewBuilder private var indicator: some View {
        if row.state == .working {
            ProgressView().controlSize(.small).scaleEffect(0.7)
        } else {
            Circle().fill(color).frame(width: 8, height: 8)
        }
    }

    private var label: String? {
        let name = switch row.state {
        case .input: "needs input"
        case .done: "done"
        case .working: "working"
        case .idle, nil: nil as String?
        }
        guard let name else { return nil }
        return row.since.map { "\(name) · \(duration(since: $0))" } ?? name
    }

    private var color: Color {
        switch row.state {
        case .input: .orange
        case .done: .green
        case .working: .blue
        case .idle: .gray
        case nil: Color(nsColor: .redbad)
        }
    }
}

/// Short and rough, such as "<1m", "4m" or "1h 5m". The list updates every 1.5 seconds, so seconds would only flicker.
func duration(since start: Date, now: Date = .now) -> String {
    let minutes = Int(now.timeIntervalSince(start) / 60)
    switch minutes {
    case ..<1: return "<1m"
    case ..<60: return "\(minutes)m"
    default: return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
