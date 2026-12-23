import AppKit
import Observation
import RashidCore

/// One terminal in a window.
@Observable
final class Pane: Identifiable {
    let id = UUID()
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

    var direction: TextDirection { ownDirection ?? Settings.shared.direction }

    /// Gives the pane a direction of its own, unless it is the usual one.
    func choose(_ direction: TextDirection) { ownDirection = direction == Settings.shared.direction ? nil : direction }

    init(directory: String?, theme: Theme) throws {
        let settings = Settings.shared
        let palette = theme.palette
        session = try TerminalSession(launch: .shell(directory: directory, version: AppData.version), columns: 80, rows: 24,
                                      palette: palette, isDark: theme.isDark, scrollback: settings.scrollback)
        view = TerminalView(session: session, font: settings.font,
                            direction: settings.direction, palette: palette)
        follow(settings)
        session.delegate = self
        view.delegate = self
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
        view.cursorStyle = settings.cursor
        session.setCursorShape(settings.cursor.shape)
    }

    func apply(_ theme: Theme) {
        let palette = theme.palette
        view.palette = palette
        session.setPalette(palette, isDark: theme.isDark)
    }

    private func applyDirection() { view.direction = direction }

    private func updateInspection() { inspection = inspectedRow.flatMap { view.inspect(row: $0) } }

    /// The title and the folder, read a little after output so that a busy
    /// program doesn't make them flicker.
    private func readFacts() {
        guard !factsPending else { return }
        factsPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            factsPending = false
            // A shell's own title repeats the folder, which is shown already.
            let program = session.programName
            let name = session.isBusy && !session.title.isEmpty ? session.title : program
            if !name.isEmpty, name != title { title = name }
            let folder = (session.directory ?? "").replacing(/^\/Users\/[^\/]+/, with: { match in
                String(match.output) == NSHomeDirectory() ? "~" : String(match.output)
            })
            if folder != path { path = folder }
        }
    }
}

extension Pane: TerminalSessionDelegate {
    func sessionDidUpdate(_ session: TerminalSession) { view.scheduleRefresh() }
    func sessionDidChangeTitle(_ session: TerminalSession) { readFacts() }
    func sessionDidRing(_ session: TerminalSession) { NSSound.beep() }

    func session(_ session: TerminalSession, didCopy text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func sessionDidEnd(_ session: TerminalSession) { workspace?.paneDidEnd(self) }
}

extension Pane: TerminalViewDelegate {
    func terminalViewDidFocus(_ view: TerminalView) { workspace?.activate(self) }

    func terminalViewDidAppear(_ view: TerminalView) { if workspace?.active === self { workspace?.focusActive() } }

    func terminalViewDidRefresh(_ view: TerminalView) {
        readFacts()
        if inspectedRow != nil { updateInspection() }
    }

    func terminalView(_ view: TerminalView, didPickRow row: Int) { inspectedRow = row }

    func terminalViewNeedsMenu(_ view: TerminalView) -> NSMenu? { workspace?.contextMenu(for: self) }
}
