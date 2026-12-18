import AppKit
import SwiftTerm

/// One terminal with its own shell. This is the only file that knows about SwiftTerm.
final class PaneView: NSView, LocalProcessTerminalViewDelegate {
    var onTitleChange: (() -> Void)?
    var onExit: (() -> Void)?

    private(set) var title = "Redbad"

    /// In the environment of the shell as REDBAD_PANE, so Claude Code hooks can say which pane they come from.
    let id = UUID().uuidString

    /// Set by Claude Code hooks. nil when Claude doesn't run here.
    var claude: ClaudeState? {
        didSet { if claude != oldValue { claudeSince = .now } }
    }

    /// When Claude got its current state.
    private(set) var claudeSince = Date.now

    /// The view that should receive keyboard input.
    var focusTarget: NSView { terminal }

    private let terminal: LocalProcessTerminalView
    private let clipboardGuard: ClipboardGuard
    private let copiedLabel = CopiedLabel()

    override init(frame: NSRect) {
        // A bit of space around the text, so it never touches the focus line.
        terminal = LocalProcessTerminalView(frame: NSRect(origin: .zero, size: frame.size).insetBy(dx: 4, dy: 4))
        clipboardGuard = ClipboardGuard(terminal)
        super.init(frame: frame)
        // For the focus line, which TabView turns on and off.
        wantsLayer = true
        layer?.borderColor = NSColor.redbad.cgColor
        // Small enough to stay clear of the text, which starts 4 points in.
        layer?.cornerRadius = 6
        terminal.autoresizingMask = [.width, .height]
        // Lines of earlier output to keep. SwiftTerm's default is only 500.
        terminal.changeScrollback(10_000)
        terminal.copyOnSelect = .clipboard
        terminal.processDelegate = self
        terminal.terminalDelegate = clipboardGuard
        addSubview(terminal)
        addSubview(copiedLabel)
        NSLayoutConstraint.activate([
            copiedLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            // Leaves room for the scroll bar.
            copiedLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// The command is typed into the shell, so the shell is still there when the command stops.
    func startShell(in directory: String, run command: String? = nil) {
        var directory = (directory as NSString).expandingTildeInPath
        var command = command
        var isFolder: ObjCBool = false
        if !FileManager.default.fileExists(atPath: directory, isDirectory: &isFolder) || !isFolder.boolValue {
            // The command could do harm in another folder.
            let skipped = command.map { ", so this did not run: \($0)" } ?? "."
            terminal.feed(text: "Redbad: there is no folder \(directory)\(skipped)\r\n")
            directory = NSHomeDirectory()
            command = nil
        }
        let env = ProcessInfo.processInfo.environment
        let shell = env["SHELL"] ?? "/bin/zsh"
        // SwiftTerm's defaults leave these out. Without SSH_AUTH_SOCK, git over SSH can't reach the agent.
        // PATH is left out on purpose: the login shell sets it up.
        // Hooks check that REDBAD_PID still runs: `open` would start Redbad again after you quit it.
        let extra = ["SHELL=\(shell)", "TERM_PROGRAM=Redbad", "REDBAD_PANE=\(id)", "REDBAD_PID=\(getpid())"]
            + ["SSH_AUTH_SOCK", "TMPDIR"].compactMap { key in env[key].map { "\(key)=\($0)" } }

        terminal.startProcess(
            executable: shell,
            environment: Terminal.getEnvironmentVariables() + extra,
            // The leading dash makes it a login shell, like in Terminal.app.
            execName: "-" + (shell as NSString).lastPathComponent,
            currentDirectory: directory
        )
        if let command { type(command, triesLeft: 200) }
    }

    /// Waits until the shell is ready for input. Otherwise the command shows up twice, before and after the prompt.
    /// A shell that edits its own input line, such as zsh, turns off canonical mode when it is ready.
    private func type(_ command: String, triesLeft: Int) {
        guard terminal.process.running else { return }
        var settings = termios()
        let isReady = tcgetattr(terminal.process.childfd, &settings) == 0 && settings.c_lflag & tcflag_t(ICANON) == 0
        // Simple shells never do that. They get the command after 10 seconds.
        guard isReady || triesLeft == 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.type(command, triesLeft: triesLeft - 1)
            }
            return
        }
        terminal.send(txt: command + "\r")
    }

    /// Tells the shell, and the programs in it, that their terminal is gone.
    func stopShell() {
        onExit = nil
        // A pid of 0 would signal Redbad itself.
        if terminal.process.running, terminal.process.shellPid > 0 { kill(terminal.process.shellPid, SIGHUP) }
    }

    /// True while a program, such as `claude`, has control of the terminal instead of the shell.
    /// Background jobs (`command &`) don't count: many prompts keep helpers running that way.
    var isRunningProgram: Bool {
        guard let shell = shellInfo else { return false }
        return shell.e_tpgid != shell.pbi_pgid
    }

    /// What runs here and in which folder, such as "claude - redbad", or "zsh - redbad" at the prompt.
    var summary: String {
        guard let program, let folder else { return title }
        return "\(program) - \(folder)"
    }

    /// The program that has control of the terminal, or the shell at the prompt.
    var program: String? { shellInfo.flatMap { programName(pid_t(bitPattern: $0.e_tpgid)) } }

    /// The name of the current folder, or ~ for the home folder.
    var folder: String? {
        currentDirectory.map { $0 == NSHomeDirectory() ? "~" : ($0 as NSString).lastPathComponent }
    }

    private var shellInfo: proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard terminal.process.running,
              proc_pidinfo(terminal.process.shellPid, PROC_PIDTBSDINFO, 0, &info, size) == size
        else { return nil }
        return info
    }

    /// The TCP ports that programs in this pane listen on, such as 3000 for a dev server.
    var listeningPorts: [Int] {
        guard terminal.process.running, terminal.process.shellPid > 0 else { return [] }
        return Set(descendants(of: terminal.process.shellPid).flatMap(listeningPorts(of:))).sorted()
    }

    /// The folder the shell is in right now. Asks macOS, so it works with any shell setup.
    var currentDirectory: String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(terminal.process.shellPid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    // MARK: LocalProcessTerminalViewDelegate

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        self.title = title
        onTitleChange?()
    }
    func processTerminated(source: TerminalView, exitCode: Int32?) { onExit?() }
    func selectionFinished(source: TerminalView) {
        // SwiftTerm doesn't copy a selection of only white space.
        let text = source.getSelection() ?? ""
        if !text.allSatisfy(\.isWhitespace) { copiedLabel.flash() }
    }
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}

/// All processes below this one, not the process itself.
private func descendants(of pid: pid_t) -> [pid_t] {
    // ponytail: at most 256 children per process, more are left out.
    var children = [pid_t](repeating: 0, count: 256)
    _ = proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.size))
    return children.filter { $0 > 0 }.flatMap { [$0] + descendants(of: $0) }
}

/// The TCP ports a process listens on. Asks macOS directly, which is much faster than running lsof.
private func listeningPorts(of pid: pid_t) -> [Int] {
    let fdSize = MemoryLayout<proc_fdinfo>.stride
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: 1024)
    let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * fdSize))
    guard bytes > 0 else { return [] }
    return fds.prefix(Int(bytes) / fdSize).compactMap { fd in
        guard fd.proc_fdtype == PROX_FDTYPE_SOCKET else { return nil }
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
              info.psi.soi_kind == SOCKINFO_TCP,
              info.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN else { return nil }
        // The port is in network byte order.
        return Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport)))
    }
}

/// The name a program was started with. The file name is less useful: for `claude` that is a version number.
private func programName(_ pid: pid_t) -> String? {
    var request = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    if sysctl(&request, 3, nil, &size, nil, 0) == 0, size > 4 {
        var bytes = [UInt8](repeating: 0, count: size)
        if sysctl(&request, 3, &bytes, &size, nil, 0) == 0, size > 4 {
            // The number of arguments (4 bytes), the path of the file, zeros, and then the arguments.
            let name = bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }.prefix { $0 != 0 }
            // A login shell starts with a dash.
            let text = String(decoding: name, as: UTF8.self).drop { $0 == "-" }
            // `npm` puts its whole command line here. A full path can have spaces of its own.
            let program = text.hasPrefix("/") ? text : text.prefix { $0 != " " }
            if !program.isEmpty { return (String(program) as NSString).lastPathComponent }
        }
    }
    // Programs of another user, such as `sudo`, only share their short name.
    var info = proc_bsdshortinfo()
    let length = Int32(MemoryLayout.size(ofValue: info))
    guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, length) == length else { return nil }
    return withUnsafeBytes(of: &info.pbsi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

/// Shows for a moment that the selected text was copied. Invisible the rest of the time.
private final class CopiedLabel: NSTextField {
    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.masksToBounds = true
        stringValue = "  Copied  "
        isEditable = false
        isBezeled = false
        drawsBackground = false
        font = .systemFont(ofSize: 12, weight: .medium)
        textColor = .white
        alphaValue = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Clicks go to the terminal below.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func flash() {
        layer?.backgroundColor = NSColor.redbad.cgColor
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.1, 0.7, 1]
        fade.duration = 1.2
        // The same key replaces a flash that is still going on.
        layer?.add(fade, forKey: "flash")
    }
}

/// Stops programs from reading the clipboard. By default SwiftTerm answers read requests (OSC 52),
/// so any text shown in the terminal, even from a remote server, could ask for a copied password.
/// Everything else goes to SwiftTerm's own handling, including copying to the clipboard.
private final class ClipboardGuard: TerminalViewDelegate {
    private unowned let next: LocalProcessTerminalView

    init(_ next: LocalProcessTerminalView) { self.next = next }

    func clipboardRead(source: TerminalView) -> Data? { nil }

    func clipboardCopy(source: TerminalView, content: Data) { next.clipboardCopy(source: source, content: content) }
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        next.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }
    func setTerminalTitle(source: TerminalView, title: String) { next.setTerminalTitle(source: source, title: title) }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        next.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }
    func send(source: TerminalView, data: ArraySlice<UInt8>) { next.send(source: source, data: data) }
    func scrolled(source: TerminalView, position: Double) { next.scrolled(source: source, position: position) }
    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        next.requestOpenLink(source: source, request: request)
    }
    func selectionFinished(source: TerminalView) { next.selectionFinished(source: source) }
    func bell(source: TerminalView, style: BellStyle) { next.bell(source: source, style: style) }
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        next.rangeChanged(source: source, startY: startY, endY: endY)
    }
    func progressReport(source: TerminalView, report: Terminal.ProgressReport) {
        next.progressReport(source: source, report: report)
    }
    func notification(source: TerminalView, title: String, body: String) {
        next.notification(source: source, title: title, body: body)
    }
}
