import AppKit
import RashidCore

extension TerminalView {
    // MARK: Keyboard

    override func keyUp(with event: NSEvent) { release(event.keyCode, modifiers: KeyModifiers(event.modifierFlags)) }

    override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        pressing = event.keyCode
        defer { pressing = nil }
        lastAnchor = nil
        let modifiers = KeyModifiers(event.modifierFlags)
        let plain = event.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0
        var key = KeyPress(code: event.keyCode, modifiers: modifiers, isRepeat: event.isARepeat, plain: plain)

        if keySelection != nil { select(with: key); return }
        if !modifiers.contains(.command) { block = nil }
        // The Mac doesn't tell when a key goes up while Command is held.
        if modifiers.contains(.command) { pressing = nil; typedKeys.clear(); pressCommand(key); return }
        if marked.length == 0, move(key) { typedKeys.clear(); return }
        if modifiers.contains(.control), marked.length == 0 { typedKeys.clear(); send(key); return }

        if modifiers.contains(.option), marked.length == 0, sendsAlt {
            typedKeys.clear()
            key.optionIsAlt = true
            key.text = plain >= 0x20 && plain < 0xF700 ? event.characters(byApplyingModifiers: event.modifierFlags.intersection([.shift, .capsLock])) ?? "" : ""
            send(key)
            return
        }

        // Input methods and dead keys get the key first. What they make of
        // it arrives in insertText and setMarkedText.
        let wasComposing = marked.length > 0
        typed = ""
        interpretKeyEvents([event])
        let text = typed ?? ""
        typed = nil
        remember(event, typed: text, isComposed: wasComposing || marked.length > 0)
        if wasComposing || marked.length > 0 {
            if !text.isEmpty { send(typed: text) }
            return
        }
        key.text = text
        send(key)
    }

    // MARK: The other keyboard

    /// Keeps the keys of the line being typed, except of a password.
    private func remember(_ event: NSEvent, typed text: String, isComposed: Bool) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.option, .function, .numericPad])
        if event.keyCode == KeyCode.backspace, !isComposed {
            typedKeys.deleteLast()
        } else if isPlain, !isComposed, let first = text.unicodeScalars.first, first.value >= 0x20, first.value != 0x7F, !session.hidesInput {
            let shift = event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.capsLock) && first.properties.isUppercase
            typedKeys.type(text, code: event.keyCode, isShifted: shift)
        } else {
            typedKeys.clear()
        }
    }

    /// Types the last word again as the keys would have typed it on the
    /// user's other keyboard, and goes on with that one. Once more does the
    /// word before it.
    @objc func retypeWord(_ sender: Any?) {
        guard let wasRightToLeft = typedKeys.isRightToLeft, let keyboard = Keyboard.forLetters(rightToLeft: !wasRightToLeft),
              let change = typedKeys.retype(on: { keyboard.text($0, isShifted: $1) }) else { NSSound.beep(); return }
        for _ in 0..<change.deletes { send(KeyPress(code: KeyCode.backspace, plain: 0x7F)) }
        send(typed: change.text)
        keyboard.select()
    }

    /// On a US keyboard Option only types symbols; on others it types
    /// characters that code needs, and marks in Arabic.
    var sendsAlt: Bool {
        switch optionKey {
        case .alt: true
        case .characters: false
        case .automatic:
            ["com.apple.keylayout.US", "com.apple.keylayout.ABC", "com.apple.keylayout.USInternational-PC"].contains(NSTextInputContext.current?.selectedKeyboardInputSource ?? "")
        }
    }

    override func doCommand(by selector: Selector) {
        // Keys that type nothing go to the program from keyDown.
    }

    /// Left and Right follow the screen in a line with Arabic.
    func move(_ key: KeyPress) -> Bool {
        guard arrowsFollowScreen, key.code == KeyCode.left || key.code == KeyCode.right,
              let cursor = screen.cursor, orders.indices.contains(cursor.row) else { return false }
        let side: CursorMotion.Side = key.code == KeyCode.left ? .left : .right
        var press = key
        if key.modifiers.isDisjoint(with: [.option, .control]) {
            guard let steps = CursorMotion.steps(side, row: screen.rows[cursor.row], order: orders[cursor.row], column: cursor.column) else { return false }
            press.code = steps < 0 ? KeyCode.left : KeyCode.right
            send(key, steps: Array(repeating: press, count: abs(steps)))
            return true
        }
        // By words: the other way inside Arabic.
        guard orders[cursor.row].isRightToLeft(cursor.column) else { return false }
        press.code = side == .left ? KeyCode.right : KeyCode.left
        send(key, steps: [press])
        return true
    }

    /// The Mac's line editing keys, as the Control keys shells know.
    func pressCommand(_ key: KeyPress) {
        let isRightToLeft = screen.cursor.flatMap { orders.indices.contains($0.row) ? orders[$0.row].editing?.isRightToLeft : nil } ?? false
        let toStart = arrowsFollowScreen && isRightToLeft ? KeyCode.right : KeyCode.left
        let code: UInt16
        switch key.code {
        case KeyCode.left, KeyCode.right: code = key.code == toStart ? 0 : 14
        case KeyCode.backspace: code = 32
        default: return
        }
        send(KeyPress(code: code, modifiers: .control, plain: KeyCode.latin(code)?.unicodeScalars.first?.value ?? 0))
    }
}

// MARK: Input methods

extension TerminalView: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        marked = NSMutableAttributedString()
        needsDisplay = true
        // Outside a key press: dictation, or the character viewer.
        if typed != nil { typed! += text } else if !text.isEmpty { typedKeys.clear(); send(typed: text) }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = NSMutableAttributedString(string: (string as? NSAttributedString)?.string ?? string as? String ?? "")
        needsDisplay = true
    }

    func unmarkText() {
        guard marked.length > 0 else { return }
        marked = NSMutableAttributedString()
        needsDisplay = true
    }

    func hasMarkedText() -> Bool { marked.length > 0 }
    func markedRange() -> NSRange { marked.length > 0 ? NSRange(location: 0, length: marked.length) : NSRange(location: NSNotFound, length: 0) }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for point: NSPoint) -> Int { 0 }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window, let cursor = cursorRect else { return .zero }
        return window.convertToScreen(convert(cursor, to: nil))
    }
}
