import AppKit

extension NSColor {
    /// The color of Redbad: the red of the pond-lily leaves on the Frisian flag. Also in App/make-icon.swift.
    static let redbad = NSColor(srgbRed: 0.84, green: 0.11, blue: 0.14, alpha: 1)
}

enum Direction: Int {
    case left = 1, right, up, down

    var isHorizontal: Bool { self == .left || self == .right }
}

/// The content of one tab: a single pane, or panes in split views, which can be nested.
final class TabView: NSView {
    /// Called when the last pane is gone.
    var onEmpty: (() -> Void)?

    /// The name of the window this tab is in. All tabs in a window have the same name.
    var name = "" {
        didSet { updateTitle() }
    }

    /// The layout this window was opened with, as it was in the file at that moment.
    var layout: [LayoutPart]?

    private(set) var focused: PaneView
    /// The folder and command of panes that come from a layout. Saving keeps those, whatever happened in the pane.
    private var configured: [PaneView: LayoutPart] = [:]
    private var focusObserver: NSKeyValueObservation?

    override init(frame: NSRect) {
        focused = PaneView(frame: NSRect(origin: .zero, size: frame.size))
        super.init(frame: frame)
        // Panes without focus are see-through, so this is the color they fade to.
        wantsLayer = true
        layer?.backgroundColor = .black
        addSubview(focused)
        fill(focused)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    var panes: [PaneView] { Self.panes(in: self) }
    var runningPrograms: Int { panes.filter(\.isRunningProgram).count }

    /// Starts the first shell. Call it once the tab is on screen and has its final size.
    func start(in directory: String) {
        start(focused, in: directory)
    }

    /// Starts all panes of a tab in a layout. The first one gets the focus.
    func start(_ layout: LayoutPart) {
        var new: [(pane: PaneView, part: LayoutPart)] = []
        func build(_ part: LayoutPart, _ frame: NSRect) -> NSView {
            guard let parts = part.row ?? part.column else {
                let pane = PaneView(frame: frame)
                new.append((pane, part))
                configured[pane] = LayoutPart(dir: part.dir, run: part.run)
                return pane
            }
            let split = SplitView(frame: frame)
            split.isVertical = part.row != nil
            let total = parts.map { $0.size ?? 1 }.reduce(0, +)
            let lengths = parts.map { CGFloat(($0.size ?? 1) / total) * (split.isVertical ? frame.width : frame.height) }
            for (part, length) in zip(parts, lengths) {
                let size = split.isVertical ? NSSize(width: length, height: frame.height) : NSSize(width: frame.width, height: length)
                split.addArrangedSubview(build(part, NSRect(origin: .zero, size: size)))
            }
            split.setLengths(lengths)
            return split
        }
        replace(focused, with: build(layout, bounds))
        focused = new[0].pane
        for (pane, part) in new { start(pane, in: part.dir ?? "~", run: part.run) }
        focus(new[0].pane)
    }

    /// The panes as they are now, for saving.
    func layoutPart() -> LayoutPart { part(of: subviews[0]) }

    /// After saving, the panes keep what was saved, also the ones that were added.
    func keepAsSaved() {
        for pane in panes { configured[pane] = part(of: pane) }
    }

    private func part(of view: NSView) -> LayoutPart {
        if let pane = view as? PaneView {
            return configured[pane] ?? LayoutPart(dir: pane.currentDirectory.map { ($0 as NSString).abbreviatingWithTildeInPath })
        }
        guard let split = view as? SplitView else { return LayoutPart() }
        let sizes = LayoutPart.sizes(split.lengths.map(Double.init))
        let parts = zip(split.arrangedSubviews, sizes).map { view, size in
            var part = part(of: view)
            part.size = size
            return part
        }
        return split.isVertical ? LayoutPart(row: parts) : LayoutPart(column: parts)
    }

    func stop() {
        onEmpty = nil
        panes.forEach { $0.stopShell() }
    }

    // MARK: Splitting, moving and closing

    /// Adds a pane on that side of the current one. They share its space equally.
    func split(_ direction: Direction) {
        let old = focused
        let length = direction.isHorizontal ? old.frame.width : old.frame.height
        guard length >= 2 * SplitView.minimumLength else { return NSSound.beep() }

        // Splitting again in the same direction adds to the row or column that is already there.
        let split: SplitView
        if let parent = old.superview as? SplitView, parent.isVertical == direction.isHorizontal {
            split = parent
        } else {
            split = SplitView(frame: old.frame)
            split.isVertical = direction.isHorizontal
            replace(old, with: split)
            split.addArrangedSubview(old)
            split.setLengths([length])
        }

        let new = PaneView(frame: old.frame)
        var lengths = split.lengths
        let index = split.arrangedSubviews.firstIndex(of: old)!
        lengths[index] = length / 2
        lengths.insert(length / 2, at: index)
        split.insertArrangedSubview(new, at: direction == .right || direction == .down ? index + 1 : index)
        split.setLengths(lengths)
        start(new, in: old.currentDirectory ?? NSHomeDirectory())
    }

    func moveFocus(_ direction: Direction) {
        if let pane = neighbor(of: focused, direction) { focus(pane) }
    }

    /// Stops the shell and gives the space to a neighbor.
    func close(_ pane: PaneView) {
        guard pane.isDescendant(of: self) else { return }
        pane.stopShell()
        configured[pane] = nil
        guard let split = pane.superview as? SplitView else {
            pane.removeFromSuperview()
            onEmpty?()
            return
        }

        let index = split.arrangedSubviews.firstIndex(of: pane)!
        let heir = index > 0 ? index - 1 : index + 1
        let towardsHeir: Direction = split.isVertical ? (index > 0 ? .left : .right) : (index > 0 ? .up : .down)
        // Moving views around drops the keyboard focus, so decide first who gets it.
        let next = pane === focused ? neighbor(of: pane, towardsHeir) : focused

        var lengths = split.lengths
        lengths[heir] += lengths[index]
        lengths.remove(at: index)
        pane.removeFromSuperview()
        split.setLengths(lengths)

        if split.arrangedSubviews.count == 1 {
            let last = split.arrangedSubviews[0]
            last.removeFromSuperview()
            replace(split, with: last)
        }
        if let next = next ?? panes.first { focus(next) }
    }

    // MARK: Focus

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusObserver = window?.observe(\.firstResponder) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.focusChanged() }
        }
        // The focus line only shows in the window that gets the keys.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(focusChanged), name: name, object: window)
        }
    }

    func focus(_ pane: PaneView) {
        window?.makeFirstResponder(pane.focusTarget)
        // Also needed when this pane already had focus but the number of panes changed.
        focusChanged()
    }

    @objc private func focusChanged() {
        if let view = window?.firstResponder as? NSView, let pane = panes.first(where: view.isDescendant(of:)) {
            focused = pane
        }
        // You have seen that Claude is done.
        if isLookedAt(focused), focused.claude == .done { focused.claude = .idle }
        // With one pane it is clear which one has focus.
        let showsLine = panes.count > 1 && window?.isKeyWindow == true
        for pane in panes {
            pane.alphaValue = pane === focused ? 1 : 0.5
            pane.layer?.borderWidth = showsLine && pane === focused ? 1 : 0
        }
        updateTitle()
    }

    /// True when the pane has the keyboard and Redbad is the app in front.
    func isLookedAt(_ pane: PaneView) -> Bool {
        pane === focused && window?.isKeyWindow == true && NSApp.isActive
    }

    /// The title bar shows the name of the window too, the tab only the title of the pane.
    private func updateTitle() {
        window?.title = "\(name) - \(focused.title)"
        window?.tab.title = focused.title
    }

    // MARK: Helpers

    private func start(_ pane: PaneView, in directory: String, run command: String? = nil) {
        pane.onTitleChange = { [weak self] in self?.focusChanged() }
        pane.onExit = { [weak self, weak pane] in if let pane { self?.close(pane) } }
        layoutSubtreeIfNeeded()
        focus(pane)
        pane.startShell(in: directory, run: command)
    }

    /// The closest pane on that side. If there are several, the one with the longest shared edge.
    private func neighbor(of pane: PaneView, _ direction: Direction) -> PaneView? {
        let from = convert(pane.bounds, from: pane)
        let candidates = panes.compactMap { other -> (pane: PaneView, gap: CGFloat, edge: CGFloat)? in
            let to = convert(other.bounds, from: other)
            let gap = switch direction {
            case .left: from.minX - to.maxX
            case .right: to.minX - from.maxX
            case .up: to.minY - from.maxY
            case .down: from.minY - to.maxY
            }
            let edge = direction.isHorizontal
                ? min(from.maxY, to.maxY) - max(from.minY, to.minY)
                : min(from.maxX, to.maxX) - max(from.minX, to.minX)
            return other !== pane && gap > -1 && edge > 0 ? (other, gap.rounded(), edge) : nil
        }
        return candidates.min { ($0.gap, -$0.edge) < ($1.gap, -$1.edge) }?.pane
    }

    private func replace(_ old: NSView, with new: NSView) {
        guard let parent = old.superview as? SplitView else {
            old.removeFromSuperview()
            addSubview(new)
            fill(new)
            return
        }
        let lengths = parent.lengths
        let index = parent.arrangedSubviews.firstIndex(of: old)!
        old.removeFromSuperview()
        parent.insertArrangedSubview(new, at: index)
        parent.setLengths(lengths)
    }

    private func fill(_ view: NSView) {
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
    }

    private static func panes(in view: NSView) -> [PaneView] {
        view.subviews.flatMap { ($0 as? PaneView).map { [$0] } ?? panes(in: $0) }
    }
}

/// A row or column of panes with dividers you can drag.
private final class SplitView: NSSplitView, NSSplitViewDelegate {
    static let minimumLength: CGFloat = 80

    override init(frame: NSRect) {
        super.init(frame: frame)
        dividerStyle = .thin
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var dividerColor: NSColor { .darkGray }

    /// The width of each part in a row, or the height in a column.
    var lengths: [CGFloat] { arrangedSubviews.map { isVertical ? $0.frame.width : $0.frame.height } }

    /// Sets the sizes in proportion, so they don't have to add up exactly.
    func setLengths(_ lengths: [CGFloat]) {
        for (view, length) in zip(arrangedSubviews, lengths) {
            view.setFrameSize(isVertical ? NSSize(width: length, height: bounds.height) : NSSize(width: bounds.width, height: length))
        }
        adjustSubviews()
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt index: Int) -> CGFloat {
        proposed + Self.minimumLength
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt index: Int) -> CGFloat {
        proposed - Self.minimumLength
    }
}
