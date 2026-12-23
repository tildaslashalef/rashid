import RashidCore

/// What the user types goes to this pane's program, and to the other panes'
/// while the tab types in all of them. Each program gets the keys the way it
/// asked for them.
extension TerminalView {
    /// While a password is typed, only the panes that hide it too: the
    /// others would show it.
    private var companions: [TerminalSession] {
        let others = companionSessions()
        guard !others.isEmpty else { return [] }
        let isHidden = session.hidesInput
        return others.filter { $0.hidesInput == isHidden }
    }

    func send(typed text: String) {
        for other in companions { other.type(text) }
        session.type(text)
    }

    /// The key as pressed can mean other steps in a line with Arabic: those
    /// are for this pane alone.
    func send(_ key: KeyPress, steps: [KeyPress]? = nil) {
        for other in companions { other.press(key) }
        for step in steps ?? [key] { session.press(step) }
    }

    /// The sessions that want a yes before they take the text.
    func send(pasted text: String) -> [TerminalSession] {
        ([session] + companions).filter { $0.paste(text) == .needsConfirmation }
    }
}
