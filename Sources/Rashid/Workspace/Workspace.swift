import AppKit
import Observation
import RashidCore

@Observable
final class Tab: Identifiable {
    let id = UUID()
    /// The name the user gave it.
    var name: String?
    var tree: PaneTree
    var panes: [UUID: Pane] { didSet { if panes.count < 2 { typesInAll = false } } }
    var activeID: UUID
    var zoomedID: UUID?
    /// What is typed in one pane goes to all of them.
    var typesInAll = false {
        didSet {
            guard typesInAll != oldValue else { return }
            warnsOfPasswords = typesInAll
            guard typesInAll else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                self?.warnsOfPasswords = false
            }
        }
    }
    /// A password asked for on another machine looks like any other text
    /// from here, so the user has to know where it goes.
    private(set) var warnsOfPasswords = false

    init(_ pane: Pane) {
        tree = .pane(pane.id)
        panes = [pane.id: pane]
        activeID = pane.id
    }

    /// As it was saved. Nil when its panes don't match its splits.
    init?(_ saved: SavedWindow.Tab, panes: [Pane]) {
        let known = Set(panes.map(\.id))
        guard Set(saved.tree.panes) == known, known.count == panes.count, saved.tree.panes.count == panes.count, known.contains(saved.active) else { return nil }
        self.panes = Dictionary(uniqueKeysWithValues: panes.map { ($0.id, $0) })
        (name, tree, activeID) = (saved.name, saved.tree, saved.active)
    }

    var active: Pane { panes[activeID]! }

    /// What matters most of what its panes are doing.
    var activity: Activity? { panes.values.compactMap(\.activity).max() }
    var percent: Int? { panes.values.compactMap(\.percent).first }

    /// What runs in it and where, unless the user gave it a name.
    var label: (program: String, path: String) { name.map { ($0, "") } ?? (active.title, active.path) }
    var title: String { [label.program, label.path].filter { !$0.isEmpty }.joined(separator: " ") }
}

/// The tabs and panes of one window, and what can be done with them.
@Observable
final class Workspace {
    private(set) var tabs: [Tab] = []
    private(set) var selectedID = UUID()
    /// The tab under the pointer.
    var hoveredID: UUID?
    /// The size the panes share, for deciding what fits.
    @ObservationIgnored var space = CGSize(width: 1000, height: 640)
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored var isQuick = false
    let panel = CommandPanelModel()
    let tips = Tips()
    @ObservationIgnored var theme = Theme(.standardDark) { didSet { if theme != oldValue { allPanes.forEach { $0.apply(theme) } } } }

    /// Panes and tabs closed a moment ago. Their programs keep running until
    /// they can't be brought back any more.
    private struct Closed {
        var panes: [Pane]
        var tab: Tab
        var tabIndex: Int
        /// The tab before a pane of it was closed; nil when the whole tab
        /// was, which then still holds its panes.
        var tree: PaneTree?
        var id = UUID()
        var time = ContinuousClock.now
    }
    @ObservationIgnored private var closed: [Closed] = []
    @ObservationIgnored var undoTime: TimeInterval = 30
    /// What a new pane runs, in a folder.
    @ObservationIgnored var launch: (String?) -> TerminalSession.Launch = { .shell(directory: $0, version: AppData.version, zshMarks: Settings.shared.marksCommands ? AppData.zshMarks : nil) }
    /// The window has no tabs left, but some that can be brought back.
    @ObservationIgnored var putAway: () -> Void = {}

    var selected: Tab? { tabs.first { $0.id == selectedID } }
    var active: Pane? { selected?.active }
    var runningPrograms: [String] { allPanes.filter(\.session.isBusy).map(\.session.programName) }
    var allPanes: [Pane] { tabs.flatMap { $0.panes.values } + closed.flatMap(\.panes) }

    // MARK: Activity

    func tab(of pane: Pane) -> Tab? { tabs.first { $0.panes[pane.id] != nil } }

    /// The panes that get what is typed in this one. While one is zoomed the
    /// others are out of sight, and get nothing.
    func companions(of pane: Pane) -> [Pane] {
        guard let tab = tab(of: pane), tab.typesInAll, tab.zoomedID == nil else { return [] }
        return tab.panes.values.filter { $0 !== pane }
    }

    /// The user can see the pane now.
    func isInView(_ pane: Pane) -> Bool {
        guard let tab = selected, tab.panes[pane.id] != nil, tab.zoomedID == nil || tab.zoomedID == pane.id else { return false }
        return Development.actsActive || (NSApp.isActive || isQuick) && window?.isKeyWindow == true
    }

    /// Takes the marks off the panes in view.
    func seePanes() {
        for pane in selected?.panes.values ?? [:].values where isInView(pane) { pane.see() }
    }

    func reveal(_ pane: Pane) {
        guard let tab = tab(of: pane) else { return }
        tab.activeID = pane.id
        if tab.zoomedID != nil { tab.zoomedID = pane.id }
        select(tab)
    }

    // MARK: Tabs

    @discardableResult
    func newTab(directory: String? = nil) -> Tab? {
        guard let pane = makePane(directory: directory ?? startFolder) else { return nil }
        let tab = Tab(pane)
        let index = tabs.firstIndex { $0.id == selectedID }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
        select(tab)
        return tab
    }

    private var startFolder: String? { Settings.shared.splitFolder == .same ? active?.session.directory : nil }

    /// Opens the tabs of a saved window. False when none could be.
    func restore(_ saved: SavedWindow) -> Bool {
        for tab in saved.tabs {
            let panes = tab.panes.compactMap { old -> Pane? in
                let pane = makePane(id: old.id, directory: old.folder, screen: SavedScreens.load(old.id))
                pane?.ownDirection = old.direction.flatMap(TextDirection.init)
                return pane
            }
            if let tab = Tab(tab, panes: panes) { tabs.append(tab) } else { panes.forEach { $0.session.terminate() } }
        }
        guard !tabs.isEmpty else { return false }
        select(tabs[min(max(0, saved.selected), tabs.count - 1)])
        return true
    }

    private func makePane(id: UUID = UUID(), directory: String?, screen: Data? = nil) -> Pane? {
        do {
            let pane = try Pane(id: id, launch: launch(directory), theme: theme, screen: screen)
            pane.workspace = self
            return pane
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "The shell could not start."
            alert.runModal()
            return nil
        }
    }

    func select(_ tab: Tab) {
        selectedID = tab.id
        seePanes()
        focusActive()
    }

    func selectTab(at index: Int) { if tabs.indices.contains(index) { select(tabs[index]) } }

    func close(_ tab: Tab) {
        let running = tab.panes.values.filter(\.session.isBusy).map(\.session.programName)
        guard Settings.shared.asksBeforeClosing, !running.isEmpty, let window else { remove(tab, undo: true); return }
        let alert = NSAlert()
        alert.messageText = "Close the tab running \(Array(Set(running)).sorted().formatted(.list(type: .and)))?"
        alert.informativeText = "What runs in it ends \(Int(undoTime)) seconds after the tab closes, unless you undo it."
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.remove(tab, undo: true) }
        }
    }

    func stepTab(_ step: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedID }), !tabs.isEmpty else { return }
        select(tabs[(index + step + tabs.count) % tabs.count])
    }

    func moveTab(by step: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedID }), tabs.indices.contains(index + step) else { return }
        tabs.swapAt(index, index + step)
    }

    /// Puts a tab where another one is.
    func move(_ tab: Tab, to index: Int) {
        guard let from = tabs.firstIndex(where: { $0 === tab }), tabs.indices.contains(index), from != index else { return }
        tabs.insert(tabs.remove(at: from), at: index)
    }

    // MARK: Panes

    /// Puts the keyboard in the active pane, once its view is in the window.
    func focusActive() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !panel.isOpen, let view = active?.keyView, let window = view.window else { return }
            window.makeFirstResponder(view)
        }
    }

    func activate(_ pane: Pane) {
        guard let tab = tabs.first(where: { $0.panes[pane.id] != nil }), tab.activeID != pane.id else { return }
        tab.activeID = pane.id
        if tab.zoomedID != nil { tab.zoomedID = pane.id }
    }

    private func frames(_ tab: Tab) -> [UUID: CGRect] { tab.tree.layout(in: CGRect(origin: .zero, size: space)).panes }

    func canSplit(_ axis: SplitAxis, pane: Pane? = nil) -> Bool {
        guard let tab = selected, let frame = frames(tab)[pane?.id ?? tab.activeID] else { return false }
        return axis == .row ? (frame.width - PaneTree.gap) / 2 >= PaneTree.smallest.width : (frame.height - PaneTree.gap) / 2 >= PaneTree.smallest.height
    }

    func split(_ axis: SplitAxis) {
        guard let tab = selected, canSplit(axis) else { NSSound.beep(); return }
        guard let pane = makePane(directory: startFolder) else { return }
        pane.ownDirection = tab.active.ownDirection
        tab.zoomedID = nil
        tab.panes[pane.id] = pane
        tab.tree = tab.tree.splitting(tab.activeID, axis: axis, with: pane.id)
        tab.activeID = pane.id
        focusActive()
    }

    func toggleZoom() {
        guard let tab = selected, tab.panes.count > 1 else { return }
        tab.zoomedID = tab.zoomedID == nil ? tab.activeID : nil
        focusActive()
    }

    /// Moves to the pane next to this one on a side: the closest one that
    /// shares the most of that edge.
    func focus(dx: CGFloat, dy: CGFloat) {
        guard let tab = selected else { return }
        let frames = frames(tab)
        guard let from = frames[tab.activeID] else { return }
        func score(_ to: CGRect) -> CGFloat? {
            let ahead = dx != 0 ? (dx > 0 ? to.minX - from.maxX : from.minX - to.maxX) : (dy > 0 ? to.minY - from.maxY : from.minY - to.maxY)
            let shared = dx != 0 ? min(from.maxY, to.maxY) - max(from.minY, to.minY) : min(from.maxX, to.maxX) - max(from.minX, to.minX)
            return ahead > -1 && shared > 0 ? ahead * 10_000 - shared : nil
        }
        guard let next = frames.compactMap({ id, frame in id == tab.activeID ? nil : score(frame).map { (id, $0) } }).min(by: { $0.1 < $1.1 }) else { return }
        focus(next.0, in: tab)
    }

    func stepPane(_ step: Int) {
        guard let tab = selected, let index = tab.tree.panes.firstIndex(of: tab.activeID) else { return }
        let panes = tab.tree.panes
        focus(panes[(index + step + panes.count) % panes.count], in: tab)
    }

    private func focus(_ id: UUID, in tab: Tab) {
        tab.activeID = id
        if tab.zoomedID != nil { tab.zoomedID = id }
        focusActive()
    }

    func moveDivider(_ axis: SplitAxis, by step: Double) {
        guard let tab = selected, let split = tab.tree.split(around: tab.activeID, axis: axis) else { return }
        setRatio(split.ratio + step, of: split.id)
    }

    /// Moves a divider as far as the panes on both sides still fit.
    func setRatio(_ ratio: Double, of split: UUID) {
        guard let tab = selected else { return }
        let tree = tab.tree.settingRatio(ratio, of: split)
        let fits = tree.layout(in: CGRect(origin: .zero, size: space)).panes.values.allSatisfy { $0.width >= 120 && $0.height >= 72 }
        if fits { tab.tree = tree }
    }

    func balance() {
        guard let tab = selected else { return }
        tab.tree = tab.tree.balanced()
    }

    // MARK: Moving

    /// Lets a pane go without ending its program. The caller gives it a new
    /// place, before this window has the time to close for having none left.
    func release(_ pane: Pane) {
        guard let tab = tab(of: pane) else { return }
        pane.isInspecting = false
        if tab.panes.count > 1 { take(pane, outOf: tab); focusActive(); return }
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        if tabs.isEmpty {
            DispatchQueue.main.async { [weak self] in self?.leaveIfEmpty() }
        } else if selectedID == tab.id { select(tabs[min(index, tabs.count - 1)]) }
    }

    /// Takes a pane from another window, or another tab of this one.
    func adopt(_ pane: Pane, at index: Int? = nil) {
        pane.workspace = self
        pane.apply(theme)
        let tab = Tab(pane)
        tabs.insert(tab, at: min(index ?? tabs.count, tabs.count))
        select(tab)
    }

    func moveToNewTab(_ pane: Pane) {
        guard let tab = tab(of: pane), tab.panes.count > 1, let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        release(pane)
        adopt(pane, at: index + 1)
    }

    /// Beside the active pane of a tab, or under it when that is too narrow.
    func move(_ pane: Pane, to tab: Tab, in other: Workspace) {
        guard let frame = other.frames(tab)[tab.activeID], tab.panes[pane.id] == nil else { return }
        let fitsBeside = (frame.width - PaneTree.gap) / 2 >= PaneTree.smallest.width, fitsUnder = (frame.height - PaneTree.gap) / 2 >= PaneTree.smallest.height
        guard fitsBeside || fitsUnder else { NSSound.beep(); return }
        release(pane)
        pane.workspace = other
        pane.apply(other.theme)
        tab.zoomedID = nil
        tab.panes[pane.id] = pane
        tab.tree = tab.tree.splitting(tab.activeID, axis: fitsBeside ? .row : .column, with: pane.id)
        tab.activeID = pane.id
        other.select(tab)
        if other !== self, !Development.isScripted { other.window?.makeKeyAndOrderFront(nil) }
    }

    // MARK: Closing

    func close(_ pane: Pane? = nil) {
        guard let pane = pane ?? active else { return }
        guard Settings.shared.asksBeforeClosing, pane.session.isBusy, let window else { remove(pane, undo: true); return }
        let alert = NSAlert()
        alert.messageText = "Close the pane running \(pane.session.programName)?"
        alert.informativeText = "The program ends \(Int(undoTime)) seconds after the pane closes, unless you undo it."
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.remove(pane, undo: true) }
        }
    }

    func paneDidEnd(_ pane: Pane) {
        guard let index = closed.firstIndex(where: { $0.panes.contains { $0 === pane } }) else { remove(pane, undo: false); return }
        closed[index].panes.removeAll { $0 === pane }
        if closed[index].panes.isEmpty { closed.remove(at: index); leaveIfEmpty() } else { take(pane, outOf: closed[index].tab) }
    }

    /// A window without tabs goes. While something in it can still be
    /// brought back it is only out of sight, and its programs run on.
    private func leaveIfEmpty() {
        guard tabs.isEmpty else { return }
        if closed.isEmpty { window?.close() } else { putAway() }
    }

    private func remove(_ tab: Tab, undo: Bool) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tab.panes.values.forEach { $0.isInspecting = false }
        if undo { remember(Closed(panes: Array(tab.panes.values), tab: tab, tabIndex: index)) }
        tabs.remove(at: index)
        if tabs.isEmpty { leaveIfEmpty(); return }
        if selectedID == tab.id { select(tabs[min(index, tabs.count - 1)]) }
    }

    private func remove(_ pane: Pane, undo: Bool) {
        guard let index = tabs.firstIndex(where: { $0.panes[pane.id] != nil }) else { return }
        let tab = tabs[index]
        if tab.panes.count == 1 { remove(tab, undo: undo); return }
        pane.isInspecting = false
        if undo { remember(Closed(panes: [pane], tab: tab, tabIndex: index, tree: tab.tree)) }
        take(pane, outOf: tab)
        focusActive()
    }

    /// Gives a pane's room to the others in its tab.
    private func take(_ pane: Pane, outOf tab: Tab) {
        let order = tab.tree.panes
        let position = order.firstIndex(of: pane.id) ?? 0
        tab.tree = tab.tree.removing(pane.id) ?? tab.tree
        tab.panes[pane.id] = nil
        tab.zoomedID = nil
        if tab.activeID == pane.id { tab.activeID = order[position == 0 ? 1 : position - 1] }
    }

    private func remember(_ item: Closed) {
        closed.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + undoTime) { [weak self] in
            guard let self, let index = closed.firstIndex(where: { $0.id == item.id }) else { return }
            closed.remove(at: index).panes.forEach { $0.session.terminate() }
            leaveIfEmpty()
        }
    }

    var canUndoClose: Bool { !closed.isEmpty }
    /// When the last of them was closed.
    var lastClosed: ContinuousClock.Instant? { closed.last?.time }

    func undoClose() {
        guard let item = closed.popLast() else { NSSound.beep(); return }
        guard let tree = item.tree, let pane = item.panes.first else {
            tabs.insert(item.tab, at: min(item.tabIndex, tabs.count))
            select(item.tab)
            return
        }
        if tabs.contains(where: { $0 === item.tab }) {
            item.tab.panes[pane.id] = pane
            // Its old place, if the other panes are still the same ones.
            item.tab.tree = Set(tree.panes) == Set(item.tab.panes.keys) ? tree : item.tab.tree.splitting(item.tab.activeID, axis: .row, with: pane.id)
            item.tab.activeID = pane.id
            item.tab.zoomedID = nil
            select(item.tab)
        } else {
            let tab = Tab(pane)
            tab.name = item.tab.name
            tabs.insert(tab, at: min(item.tabIndex, tabs.count))
            select(tab)
        }
    }

    func closeEverything() {
        allPanes.forEach { $0.session.terminate() }
        closed = []
    }

    /// Asks where, and writes a text file.
    func save(_ text: String, from window: NSWindow?) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Output.txt"
        panel.allowedContentTypes = [.plainText]
        guard let window else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let file = panel.url else { return }
            do { try Data((text + "\n").utf8).write(to: file, options: .atomic) } catch { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }

    // MARK: Menus

    func contextMenu(for pane: Pane, command: Command? = nil) -> NSMenu {
        let menu = NSMenu()
        if let command {
            let session = pane.session
            menu.addItem(.sectionHeader(title: PlainText.line(command.text, limit: 48)))
            if let summary = command.summary { menu.items[0].subtitle = summary }
            menu.add("Copy Command") { NSPasteboard.copy(command.text) }
            menu.add("Copy Its Output", isEnabled: !command.isRunning) { if let text = session.output(of: command) { NSPasteboard.copy(text) } }
            menu.add("Save Its Output…", isEnabled: !command.isRunning) { [weak self, weak view = pane.view] in
                if let text = session.output(of: command) { self?.save(text, from: view?.window) }
            }
            menu.add("Read Its Output", isEnabled: !command.isRunning) { if let text = session.output(of: command) { _ = pane.read(text) } }
            menu.add("Type It Again", isEnabled: !session.isBusy) { if !session.typeAgain(command.text) { NSSound.beep() } }
            menu.addItem(.separator())
        }
        func add(_ action: Action) { menu.addItem(MainMenu.item(action)) }
        [.copy, .copyLastOutput, .paste, .selectAll, .find].forEach(add)
        if let line = pane.view.clickedLine {
            let isMarked = pane.view.screen.bookmarks.contains(line.row - pane.view.screen.firstRow)
            menu.add(isMarked ? "Remove Mark" : "Mark This Line") { pane.session.toggleBookmark(at: line) }
        }
        menu.addItem(.separator())
        [.splitRight, .splitDown, .zoomPane, .movePane, .closePane].forEach(add)
        menu.addItem(.separator())
        [.readingView, .textDirection, .inspector].forEach(add)
        return menu
    }
}
