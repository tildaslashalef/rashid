import RashidCore

/// What the user types goes to this pane's program, and to the other panes'
/// while the tab types in all of them. Each program gets the keys the way it
/// asked for them.
extension TerminalView {
    /// A key that is down: as pressed, what it was in this pane, and the
    /// others that got it. Only those hear of its release.
    struct HeldKey { var key: KeyPress; var step: KeyPress?; var others: [TerminalSession] }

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
        // The last key of a password can go up when another program has the
        // terminal already. Nobody hears of that one.
        if session.hidesInput { pressing = nil }
        let others = companions
        for other in others { other.press(key) }
        for step in steps ?? [key] { session.press(step) }
        if let pressing { held[pressing] = HeldKey(key: key, step: steps == nil ? key : steps?.last, others: others) }
    }

    /// Tells the programs that heard of a key that it is up again.
    func release(_ code: UInt16, modifiers: KeyModifiers) {
        guard var known = held.removeValue(forKey: code) else { return }
        known.key.modifiers = modifiers
        known.step?.modifiers = modifiers
        for other in known.others { other.release(known.key) }
        if let step = known.step { session.release(step) }
    }

    /// The keyboard goes elsewhere, and with it the news of their release.
    func releaseAll() { for code in held.keys { release(code, modifiers: []) } }

    /// The sessions that want a yes before they take the text.
    func send(pasted text: String) -> [TerminalSession] {
        ([session] + companions).filter { $0.paste(text) == .needsConfirmation }
    }
}
