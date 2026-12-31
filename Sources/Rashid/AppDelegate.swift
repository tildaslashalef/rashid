import AppKit
import Observation
import RashidCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private(set) var windows: [WorkspaceWindow] = []
    /// Windows whose last tab was closed a moment ago.
    private(set) var awayWindows: [WorkspaceWindow] = []
    private var monitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        // A key that is held repeats, as programs expect, instead of offering
        // letters with accents.
        UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false])
        NSApp.appearance = Settings.shared.nsAppearance
        NSApp.mainMenu = MainMenu.make()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return handle(event)
        }
        NotificationCenter.default.addObserver(forName: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Keyboard.noteUse() }
        }
        Keyboard.noteUse()
        followSettings()
        QuickTerminal.shared.follow()
        Notifier.shared.start()
        NSApp.servicesProvider = self
        openFirstWindows()
        if Development.savesWindows {
            // Kept up to date for when the app doesn't get to quit.
            Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.saveWindows() } }
        }
        if Development.isScripted { Development.run(self) } else { NSApp.activate() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { newWindow() }
        return true
    }

    /// What the Dock icon's menu has above the windows, which macOS lists.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for action in [Action.newWindow, .newTab] {
            menu.add(action.title) { [weak self] in
                NSApp.activate()
                if action == .newTab, let window = self?.usual { window.window.makeKeyAndOrderFront(nil); window.workspace.newTab() } else { self?.newWindow() }
            }
        }
        if Action.quickTerminal.shortcut != nil { menu.add(Action.quickTerminal.title) { QuickTerminal.shared.toggle() } }
        let panes = panesWithNews
        if !panes.isEmpty { menu.addItem(.sectionHeader(title: "New in Tabs")) }
        for (pane, activity) in panes.prefix(8) {
            // Isolated, so that an Arabic title keeps to its place.
            menu.add("\u{2068}\(pane.workspace?.tab(of: pane)?.title ?? pane.title)\u{2069}: \(activity.title)") { [weak self, id = pane.id] in self?.reveal(id) }
        }
        return menu
    }

    /// As the tabs show it, what matters most first.
    private var panesWithNews: [(pane: Pane, activity: Activity)] {
        windows.flatMap(\.workspace.tabs).flatMap(\.panes.values).compactMap { pane in pane.activity.flatMap { $0 == .working ? nil : (pane, $0) } }.sorted { $0.1 > $1.1 }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = (windows + awayWindows).flatMap(\.workspace.runningPrograms)
        guard Settings.shared.asksBeforeClosing, !running.isEmpty, !Development.isScripted else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit Rashid?"
        alert.informativeText = Self.warning(about: running)
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    // MARK: Opening

    /// Folders that came before the app was ready.
    private var waitingFolders: [String]? = []

    private func openFirstWindows() {
        if Settings.shared.reopensWindows, Development.savesWindows {
            for saved in SavedWindow.load() where !saved.tabs.isEmpty { newWindow(restoring: saved) }
        }
        let folders = waitingFolders ?? []
        waitingFolders = nil
        if folders.isEmpty, windows.isEmpty { newWindow() } else { folders.forEach(open(folder:)) }
    }

    private func saveWindows() { if Settings.shared.reopensWindows { SavedWindow.save(windows.filter { !$0.isQuick }.map(\.workspace.saved)) } }

    /// Folders dropped on the icon or opened with Rashid. A file opens the
    /// folder it is in. A rashid:// link asks first.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let link = urls.lazy.compactMap({ FolderLink($0) }).first {
            // Not on the main queue: the question would keep it, and every
            // terminal would stand still until it is answered.
            RunLoop.main.perform { MainActor.assumeIsolated { self.ask(about: link) } }
        }
        for url in urls where url.isFileURL {
            let folder = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
            if waitingFolders != nil { waitingFolders?.append(folder.path) } else { open(folder: folder.path) }
        }
    }

    /// A link can come from any page, and a shell can do things just by
    /// starting in a folder. So the user sees which one, and Return says no.
    private func ask(about link: FolderLink) {
        guard NSApp.modalWindow == nil else { return }
        let alert = question(about: link)
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: link.path, isDirectory: &isFolder), isFolder.boolValue else {
            let alert = NSAlert()
            alert.messageText = "There is no such folder"
            alert.informativeText = link.path
            alert.runModal()
            return
        }
        open(folder: link.path)
    }

    func question(about link: FolderLink) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "Open this folder in Rashid?"
        // Kept left to right, whatever the folders are called.
        alert.informativeText = "\u{2066}\(link.path)\u{2069}\n\nA link asked for it. Open it only if you know the folder."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Open")
        return alert
    }

    private func open(folder: String) {
        if let window = usual {
            window.workspace.newTab(directory: folder)
            window.window.makeKeyAndOrderFront(nil)
        } else {
            newWindow(directory: folder)
        }
        NSApp.activate()
    }

    /// The Finder's Services menu.
    @objc func openFolders(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return }
        application(NSApp, open: urls)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if Development.savesWindows {
            saveWindows()
            if Settings.shared.reopensWindows { SavedScreens.save(windows.filter { !$0.isQuick }.flatMap { $0.workspace.tabs.flatMap { Array($0.panes.values) } }) } else { SavedScreens.clear() }
        }
        (windows + awayWindows).forEach { $0.workspace.closeEverything() }
        Settings.shared.flush()
    }

    static func warning(about programs: [String]) -> String {
        let names = Array(Set(programs)).sorted().formatted(.list(type: .and))
        return programs.count == 1 ? "\(names) is still running and will end." : "\(names) are still running and will end."
    }

    /// The window that a menu or a shortcut acts on.
    var current: WorkspaceWindow? {
        Development.window ?? windows.first { $0.window === NSApp.keyWindow } ?? windows.first { $0.window === NSApp.mainWindow } ?? windows.last
    }

    func applicationDidBecomeActive(_ notification: Notification) { clipboardChanged(); SecureInput.update() }
    func applicationDidResignActive(_ notification: Notification) { SecureInput.update() }

    func clipboardChanged() { (windows + awayWindows).flatMap(\.workspace.allPanes).forEach { $0.clipboardChanged() } }

    /// The same, for what the quick terminal is not the place of.
    private var usual: WorkspaceWindow? { current.flatMap { $0.isQuick ? nil : $0 } ?? windows.last { !$0.isQuick } }

    @discardableResult
    func newWindow(restoring saved: SavedWindow? = nil, directory: String? = nil, adopting pane: Pane? = nil, isQuick: Bool = false) -> WorkspaceWindow? {
        let previous = saved == nil && !isQuick ? usual : nil
        let window = WorkspaceWindow(after: previous, restoring: saved, directory: directory, adopting: pane, isQuick: isQuick) { [weak self] closed in
            self?.windows.removeAll { $0 === closed }
            self?.awayWindows.removeAll { $0 === closed }
        }
        guard let window else { return nil }
        window.workspace.putAway = { [weak self, weak window] in if let window { self?.putAway(window) } }
        windows.append(window)
        if !isQuick { window.show() }
        return window
    }

    private func putAway(_ window: WorkspaceWindow) {
        guard let index = windows.firstIndex(where: { $0 === window }) else { return }
        awayWindows.append(windows.remove(at: index))
        window.putAway()
    }

    /// The window that Undo Close is about: the current one, or one that
    /// went after anything was closed in it.
    private var windowToUndo: WorkspaceWindow? {
        ([current].compactMap { $0 } + awayWindows).filter(\.workspace.canUndoClose).max { $0.workspace.lastClosed! < $1.workspace.lastClosed! }
    }

    private func undoClose() {
        guard let window = windowToUndo else { NSSound.beep(); return }
        window.workspace.panel.close()
        window.workspace.undoClose()
        takeBack(window)
    }

    /// A window that was put away has a tab again.
    func takeBack(_ window: WorkspaceWindow) {
        guard let index = awayWindows.firstIndex(where: { $0 === window }) else { return }
        windows.append(awayWindows.remove(at: index))
        window.bringBack()
        if window.isQuick { QuickTerminal.shared.show(window) }
    }

    /// Goes to a pane, wherever it is.
    func reveal(_ id: UUID) {
        for window in windows {
            guard let pane = window.workspace.tabs.lazy.compactMap({ $0.panes[id] }).first else { continue }
            NSApp.activate()
            window.window.makeKeyAndOrderFront(nil)
            window.workspace.reveal(pane)
            return
        }
    }

    /// Goes to the pane that needs the user most.
    private func goToActivity() {
        guard let news = panesWithNews.first else { NSSound.beep(); return }
        reveal(news.pane.id)
    }

    /// Applies each change in Settings to everything open.
    private func followSettings() {
        withObservationTracking {
            let settings = Settings.shared
            _ = (settings.appearance, settings.font, settings.cursor, settings.optionKey, settings.remembersKeyboard, settings.direction, settings.arabicStart, settings.arrowsFollowScreen, settings.shortcuts)
            _ = (settings.keepsTextReadable, settings.usesOnlyThemeColors, settings.boldIsBright, settings.mixesAllColors, settings.isDisplayP3, settings.hasThickStrokes, settings.badgesDock)
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                NSApp.appearance = Settings.shared.nsAppearance
                NSApp.mainMenu = MainMenu.make()
                guard let self else { return }
                Notifier.shared.updateBadge()
                QuickTerminal.shared.follow()
                (self.windows + self.awayWindows).flatMap(\.workspace.allPanes).forEach { $0.apply(Settings.shared) }
                self.followSettings()
            }
        }
    }

    // MARK: Keys

    /// Shortcuts come before the terminal and the menus, so that they work
    /// on every keyboard layout. Returns the event when it is not one.
    func handle(_ event: NSEvent) -> NSEvent? {
        if ShortcutRecorder.shared.action != nil { ShortcutRecorder.shared.take(event); return nil }
        guard let window = windows.first(where: { $0.window === event.window }) else { return event }
        let workspace = window.workspace
        if workspace.panel.isOpen, workspace.panel.handle(event, in: workspace) { return nil }
        guard let shortcut = Shortcut(event: event), shortcut.modifiers.contains(.command) else { return event }
        if shortcut.modifiers == .command, let digit = Int(shortcut.key), (1...9).contains(digit) {
            workspace.panel.close()
            workspace.selectTab(at: digit - 1)
            return nil
        }
        guard let action = Action.with(shortcut) else { return event }
        if event.isARepeat, !action.repeats { return nil }
        perform(action, in: window)
        return nil
    }

    @objc func performMenuAction(_ sender: NSMenuItem) {
        guard let action = (sender.representedObject as? String).flatMap(Action.init(rawValue:)) else { return }
        if let key = NSApp.keyWindow, !windows.contains(where: { $0.window === key }), [.closePane, .closeTab].contains(action) { key.performClose(nil); return }
        perform(action, in: current)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = (item.representedObject as? String).flatMap(Action.init(rawValue:)) else { return true }
        switch action {
        case .newWindow, .quickTerminal, .settings, .about, .whatsNew, .biggerText, .smallerText, .actualSize: return true
        case .undoClose: return windowToUndo != nil
        case .typeInAll:
            item.state = current?.workspace.selected?.typesInAll == true ? .on : .off
            return (current?.workspace.selected?.panes.count ?? 0) > 1
        case .splitRight: return current?.workspace.canSplit(.row) ?? false
        case .splitDown: return current?.workspace.canSplit(.column) ?? false
        default: return current != nil
        }
    }

    func perform(_ action: Action) { perform(action, in: current) }

    func perform(_ action: Action, in window: WorkspaceWindow?) {
        let settings = Settings.shared
        switch action {
        case .newWindow: newWindow(); return
        case .quickTerminal: QuickTerminal.shared.toggle(); return
        case .about: AppWindows.showAbout(); return
        case .whatsNew: AppWindows.showNews(); return
        case .settings: SettingsWindow.toggle(); return
        case .goToActivity: goToActivity(); return
        case .undoClose: undoClose(); return
        case .biggerText: settings.fontSize = min(settings.fontSize + 1, Settings.fontSizes.upperBound); return
        case .smallerText: settings.fontSize = max(settings.fontSize - 1, Settings.fontSizes.lowerBound); return
        case .actualSize: settings.fontSize = Settings.usualFontSize; return
        case .copy: send(#selector(TerminalView.copy(_:)), window); return
        case .copyWithColors: send(#selector(TerminalView.copyWithColors(_:)), window); return
        case .selectWithKeys: send(#selector(TerminalView.selectWithKeys(_:)), window); return
        case .paste: send(#selector(TerminalView.paste(_:)), window); return
        case .selectAll: send(#selector(NSResponder.selectAll(_:)), window); return
        case .retypeWord: send(#selector(TerminalView.retypeWord(_:)), window); return
        default: break
        }
        guard let workspace = window?.workspace else { return }
        if action != .commands { workspace.panel.close() }
        workspace.tips.hide()
        let step = 0.03
        switch action {
        case .splitRight: workspace.split(.row)
        case .splitDown: workspace.split(.column)
        case .zoomPane: workspace.toggleZoom()
        case .closePane: workspace.close()
        case .closeTab: if let tab = workspace.selected { workspace.close(tab) }
        case .focusLeft: workspace.focus(dx: -1, dy: 0)
        case .focusRight: workspace.focus(dx: 1, dy: 0)
        case .focusUp: workspace.focus(dx: 0, dy: -1)
        case .focusDown: workspace.focus(dx: 0, dy: 1)
        case .focusNext: workspace.stepPane(1)
        case .focusPrevious: workspace.stepPane(-1)
        case .moveDividerLeft: workspace.moveDivider(.row, by: -step)
        case .moveDividerRight: workspace.moveDivider(.row, by: step)
        case .moveDividerUp: workspace.moveDivider(.column, by: -step)
        case .moveDividerDown: workspace.moveDivider(.column, by: step)
        case .balanceSplits: workspace.balance()
        case .typeInAll: if let tab = workspace.selected, tab.panes.count > 1 { tab.typesInAll.toggle() } else { NSSound.beep() }
        case .newTab: workspace.newTab()
        case .nextTab: workspace.stepTab(1)
        case .previousTab: workspace.stepTab(-1)
        case .moveTabLeft: workspace.moveTab(by: -1)
        case .moveTabRight: workspace.moveTab(by: 1)
        case .find:
            // What is typed before the field is there must not reach a shell.
            window?.window.makeFirstResponder(nil)
            // It looks through the terminal, not the page over it.
            workspace.active?.page = nil
            workspace.active?.finder.open()
        case .findNext: workspace.active?.finder.step(1)
        case .findPrevious: workspace.active?.finder.step(-1)
        case .previousPrompt: workspace.active?.session.scroll(to: .previousPrompt)
        case .nextPrompt: workspace.active?.session.scroll(to: .nextPrompt)
        case .copyLastOutput:
            guard let output = workspace.active?.session.lastOutput else { NSSound.beep(); return }
            NSPasteboard.copy(output)
        case .saveLastOutput:
            guard let output = workspace.active?.session.lastOutput else { NSSound.beep(); return }
            workspace.save(output, from: window?.window)
        case .lastFailure:
            guard let session = workspace.active?.session, let command = session.lastFailure, session.scroll(to: command) else { NSSound.beep(); return }
        case .typeAgain:
            guard let session = workspace.active?.session, let command = session.lastCommand, session.typeAgain(command.text) else { NSSound.beep(); return }
        case .clear: workspace.active?.view.send(KeyPress(code: 37, modifiers: .control, plain: 0x6C))
        case .clearHistory: workspace.active?.session.clearHistory()
        case .textDirection:
            guard let pane = workspace.active else { return }
            let all = TextDirection.allCases
            pane.choose(all[(all.firstIndex(of: pane.direction)! + 1) % all.count])
        case .readingView:
            guard let pane = workspace.active else { return }
            if pane.page != nil { pane.page = nil; workspace.focusActive() } else if !pane.read() { NSSound.beep() }
        case .inspector: workspace.active?.isInspecting.toggle()
        case .commands:
            window?.window.makeFirstResponder(nil)
            workspace.panel.isOpen ? workspace.panel.close() : workspace.panel.open()
            if !workspace.panel.isOpen { workspace.focusActive() }
        case .markLine:
            guard let view = workspace.active?.view else { return }
            view.session.toggleBookmark(at: view.lineToMark)
        case .previousMark: if workspace.active?.session.scrollToBookmark(forward: false) != true { NSSound.beep() }
        case .nextMark: if workspace.active?.session.scrollToBookmark(forward: true) != true { NSSound.beep() }
        case .goToTab, .renameTab, .theme, .movePane: workspace.panel.open(at: action)
        default: break
        }
    }

    private func send(_ selector: Selector, _ window: WorkspaceWindow?) {
        (NSApp.keyWindow ?? window?.window)?.firstResponder?.tryToPerform(selector, with: nil)
    }
}
