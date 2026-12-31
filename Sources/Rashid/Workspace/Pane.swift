import AppKit
import Observation
import RashidCore

/// One terminal in a window.
@Observable
final class Pane: Identifiable {
    let id: UUID
    let finder = Finder()
    /// Where the link under the pointer leads.
    private(set) var link: String?
    /// What is typed doesn't show: a password.
    private(set) var hidesInput = false
    /// The program that asked what is on the clipboard and waits for a yes.
    private(set) var clipboardAsker: String?
    @ObservationIgnored private var sharesClipboard = false
    /// What is open to read over the terminal.
    var page: Page?
    @ObservationIgnored weak var readingText: NSView?
    /// Selecting with the keys: still on the way to the text, or on it.
    enum Selecting { case moving, holding }
    private(set) var selecting: Selecting?
    @ObservationIgnored let session: TerminalSession
    @ObservationIgnored let view: TerminalView
    @ObservationIgnored weak var workspace: Workspace?

    /// The program's title, or its name.
    private(set) var title = ""
    private(set) var path = ""
    /// The pane's own direction; nil follows Settings.
    var ownDirection: TextDirection? { didSet { applyDirection() } }
    var isInspecting = false {
        didSet {
            view.isInspecting = isInspecting
            inspectedRow = isInspecting ? view.screen.cursor?.row : nil
        }
    }
    private(set) var inspection: TerminalView.Inspection?
    private var inspectedRow: Int? { didSet { view.inspectedRow = inspectedRow; updateInspection() } }
    @ObservationIgnored private var factsPending = false

    /// The command whose output goes on from above the view.
    private(set) var command: Command?

    /// What its programs say they are doing.
    private(set) var activity: Activity?
    private(set) var percent: Int?
    @ObservationIgnored private var tracker = ActivityTracker()
    @ObservationIgnored private var wasBusy = false

    var direction: TextDirection { ownDirection ?? Settings.shared.direction }

    /// Gives the pane a direction of its own, unless it is the usual one.
    func choose(_ direction: TextDirection) { ownDirection = direction == Settings.shared.direction ? nil : direction }

    init(id: UUID = UUID(), launch: TerminalSession.Launch, theme: Theme, screen: Data? = nil) throws {
        self.id = id
        let settings = Settings.shared
        let palette = theme.palette
        session = try TerminalSession(launch: launch, columns: 80, rows: 24, palette: palette, isDark: theme.isDark, scrollback: settings.scrollback, kept: screen)
        view = TerminalView(session: session, font: settings.font,
                            direction: settings.direction, palette: palette)
        follow(settings)
        finder.pane = self
        session.delegate = self
        view.delegate = self
        view.companionSessions = { [weak self] in self.flatMap { pane in pane.workspace?.companions(of: pane).map(\.session) } ?? [] }
        readFacts()
    }

    func apply(_ settings: Settings) {
        view.setFont(settings.font)
        follow(settings)
        applyDirection()
        if let theme = workspace?.theme { apply(theme) }
    }

    private func follow(_ settings: Settings) {
        view.arrowsFollowScreen = settings.arrowsFollowScreen
        view.arabicAtRight = settings.arabicStart == .right
        view.optionKey = settings.optionKey
        view.remembersKeyboard = settings.remembersKeyboard
        view.cursorStyle = settings.cursor
        session.setCursorShape(settings.cursor.shape)
    }

    func apply(_ theme: Theme) {
        let palette = theme.palette
        view.palette = palette
        session.setPalette(palette, isDark: theme.isDark)
    }

    private func applyDirection() { view.direction = direction }

    // MARK: Activity

    private func take(_ event: SessionEvent) {
        tracker.longCommand = Settings.shared.longCommand > 0 ? TimeInterval(Settings.shared.longCommand) : nil
        tell(tracker.take(event))
    }

    private func tell(_ alert: ActivityTracker.Alert?) {
        if workspace?.isInView(self) == true { tracker.see() } else if let alert { Notifier.shared.tell(alert, from: self) }
        showActivity()
    }

    /// The user is looking at it.
    func see() {
        guard activity != nil else { return }
        tracker.see()
        showActivity()
        Notifier.shared.forget(self)
    }

    private func showActivity() {
        if activity != tracker.activity { activity = tracker.activity; Notifier.shared.updateBadge() }
        if percent != tracker.percent { percent = tracker.percent }
    }

    // MARK: Reading

    /// Opens a text as a page; without one, what is selected or the last
    /// output. False when there is nothing to read.
    func read(_ text: String? = nil) -> Bool {
        guard let text = text ?? view.selectedText ?? session.lastOutput else { return false }
        let new = Page(text)
        guard !new.isEmpty else { return false }
        page = new
        return true
    }

    /// What the keyboard is for in this pane.
    var keyView: NSView { page == nil ? view : readingText ?? view }

    // MARK: The clipboard

    func answerClipboard(_ access: TerminalSession.ClipboardAccess) {
        clipboardAsker = nil
        sharesClipboard = access != .refused
        session.allowClipboard(access, text: sharesClipboard ? NSPasteboard.current.string(forType: .string) : nil)
    }

    /// Something else may be on it now.
    func clipboardChanged() { if sharesClipboard { session.updateClipboard(NSPasteboard.current.string(forType: .string)) } }

    private func updateInspection() { inspection = inspectedRow.flatMap { view.inspect(row: $0) } }

    /// The title and the folder, read a little after output so that a busy
    /// program doesn't make them flicker.
    private func readFacts() {
        guard !factsPending else { return }
        factsPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            factsPending = false
            // Nobody takes a snapshot of it now. This is often enough.
            if !view.isShown { session.skipUpdate() }
            // A shell's own title repeats the folder, which is shown already.
            let program = session.programName, isBusy = session.isBusy
            // For a shell that doesn't mark its commands.
            if isBusy != wasBusy {
                wasBusy = isBusy
                if !session.reportsCommands {
                    take(isBusy ? .commandStarted : .commandEnded(exitCode: nil))
                    if !isBusy { take(.promptStarted) }
                }
                if !isBusy {
                    (clipboardAsker, sharesClipboard) = (nil, false)
                    session.forgetClipboardAccess()
                }
            }
            if hidesInput != session.hidesInput { hidesInput.toggle() }
            SecureInput.update()
            let folder = PlainText.line(session.directory ?? "", limit: 1024).replacing(/^\/Users\/[^\/]+/, with: { match in
                String(match.output) == NSHomeDirectory() ? "~" : String(match.output)
            })
            let own = PlainText.line(session.title)
            let name = isBusy && !own.isEmpty ? PaneTitle.without(folder: folder, in: own) : program
            if !name.isEmpty, name != title { title = name }
            if folder != path { path = folder }
        }
    }
}

extension Pane: TerminalSessionDelegate {
    func sessionDidUpdate(_ session: TerminalSession) { if view.isShown { view.scheduleRefresh() } else { readFacts() } }
    func sessionDidChangeTitle(_ session: TerminalSession) { readFacts() }
    func sessionDidRing(_ session: TerminalSession) {
        if Settings.shared.soundsBell { NSSound.beep() }
        // Without a notification: shells ring for every small thing.
        guard workspace?.isInView(self) != true else { return }
        _ = tracker.ring()
        showActivity()
    }

    func session(_ session: TerminalSession, didReport event: SessionEvent) { take(event) }

    func session(_ session: TerminalSession, didCopy text: String) {
        NSPasteboard.copy(text)
    }

    func sessionWantsClipboard(_ session: TerminalSession) {
        // A program that nobody is looking at has no business asking.
        guard workspace?.isInView(self) == true, workspace?.active === self else { return }
        clipboardAsker = PlainText.line(session.programName, limit: 40)
    }

    func sessionDidEnd(_ session: TerminalSession) { workspace?.paneDidEnd(self) }
}

extension Pane: TerminalViewDelegate {
    func terminalViewDidFocus(_ view: TerminalView) { workspace?.activate(self); SecureInput.update() }

    func terminalViewDidAppear(_ view: TerminalView) { if workspace?.active === self { workspace?.focusActive() } }

    func terminalViewDidRefresh(_ view: TerminalView) {
        readFacts()
        if inspectedRow != nil { updateInspection() }
        finder.screenChanged()
        if command != view.screen.commandAbove { command = view.screen.commandAbove }
    }

    func terminalView(_ view: TerminalView, didPickRow row: Int) { inspectedRow = row }

    func terminalView(_ view: TerminalView, isOver link: LinkTarget?) { if self.link != link?.label { self.link = link?.label } }

    func terminalViewDidChangeSelecting(_ view: TerminalView) { selecting = view.keySelection.map { $0.anchor == nil ? .moving : .holding } }

    func terminalViewNeedsMenu(_ view: TerminalView) -> NSMenu? { workspace?.contextMenu(for: self, command: view.clickedCommand) }
}
