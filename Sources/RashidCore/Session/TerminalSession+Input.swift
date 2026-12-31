import Foundation
import GhosttyVt

extension TerminalSession {
    // MARK: Writing

    /// Sends text as typed, for text that no key press carries.
    public func type(_ text: String) {
        lock.withLock { scrollToBottom() }
        pty.write(Data(text.utf8))
        notify()
    }

    public func press(_ key: KeyPress) {
        lock.withLock {
            guard let output = encode(key, key.isRepeat ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_PRESS) else { return }
            clearSelectionLocked()
            scrollToBottom()
            markInput(ending: key.code == KeyCode.enter || key.modifiers.contains(.control))
            pty.write(output)
        }
        notify()
    }

    /// The key is up again. Only programs that asked for it hear of this.
    public func release(_ key: KeyPress) {
        lock.withLock {
            var flags: GhosttyKittyKeyFlags = 0
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_KITTY_KEYBOARD_FLAGS, &flags)
            guard flags & GhosttyKittyKeyFlags(GHOSTTY_KITTY_KEY_REPORT_EVENTS) != 0 else { return }
            var key = key
            key.text = ""
            if let output = encode(key, GHOSTTY_KEY_ACTION_RELEASE) { pty.write(output) }
        }
    }

    /// What a key is to the program, the way it asked for its keys. Nil when
    /// it is nothing. The lock is held.
    private func encode(_ key: KeyPress, _ action: GhosttyKeyAction) -> Data? {
        var modifiers = GhosttyMods(key.modifiers.rawValue)
        var text = key.text
        var plain = key.plain
        // Control or Alt and a letter are the Latin letter at that place,
        // whatever the layout types there.
        if key.optionIsAlt, plain > 0x7F, plain < 0xF700, let latin = KeyCode.latin(key.code) {
            plain = latin.unicodeScalars.first!.value
            text = key.modifiers.contains(.shift) ? latin.uppercased() : String(latin)
        }
        if key.modifiers.contains(.control) {
            if plain == 0 || plain > 0x7F, let latin = KeyCode.latin(key.code) { plain = latin.unicodeScalars.first!.value }
            text = Unicode.Scalar(plain).map { plain >= 0x20 && plain < 0xF700 ? String(Character($0)) : "" } ?? ""
        }
        if key.modifiers.contains(.capsLock) { modifiers |= GhosttyMods(1 << 4) }
        ghostty_key_event_set_action(event, action)
        ghostty_key_event_set_key(event, KeyCode.ghostty(key.code))
        ghostty_key_event_set_mods(event, modifiers)
        // Shift and Option made the character; the program gets the
        // character, not the keys.
        let made: KeyModifiers = text.isEmpty || key.modifiers.contains(.control) ? [] : key.optionIsAlt ? .shift : [.shift, .option]
        ghostty_key_event_set_consumed_mods(event, GhosttyMods(key.modifiers.intersection(made).rawValue))
        ghostty_key_event_set_unshifted_codepoint(event, plain >= 0xF700 && plain <= 0xF8FF ? 0 : plain)
        ghostty_key_encoder_set_from_terminal(encoder, terminal)
        if key.optionIsAlt {
            var asAlt = GHOSTTY_OPTION_AS_ALT_TRUE
            ghostty_key_encoder_set(encoder, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &asAlt)
        }

        var bytes = Array(text.utf8)
        let output: [UInt8] = bytes.withUnsafeMutableBufferPointer { buffer in
            ghostty_key_event_set_utf8(event, GhosttyString(ptr: UnsafePointer(buffer.baseAddress), len: buffer.count))
            var out = [UInt8](repeating: 0, count: 128 + buffer.count * 4)
            var count = 0
            guard ghostty_key_encoder_encode(encoder, event, &out, out.count, &count) == GHOSTTY_SUCCESS else { return [] }
            return Array(out[..<count])
        }
        ghostty_key_event_set_utf8(event, GhosttyString())
        return output.isEmpty ? nil : Data(output)
    }

    /// Marks where the input starts, for a shell that doesn't (OSC 133), so
    /// that what is typed has a direction of its own whatever the prompt
    /// says. The mark goes into the terminal just before the first key.
    func markInput(ending: Bool) {
        guard marks != .shell else { return }
        func mark(_ kind: String) {
            var ground = false
            guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_VT_GROUND, &ground) == GHOSTTY_SUCCESS, ground else { return }
            let bytes = Array("\u{1B}]133;\(kind)\u{07}".utf8)
            isMarking = true
            ghostty_terminal_vt_write(terminal, bytes, bytes.count)
            isMarking = false
        }
        if marks == .own {
            if ending { mark("C"); marks = .none }
            return
        }
        var atPrompt = false
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_AT_PROMPT, &atPrompt)
        if atPrompt { marks = .shell; return }
        var active = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &active)
        guard !ending, active == GHOSTTY_TERMINAL_SCREEN_PRIMARY, !isBusy else { return }
        mark("B")
        marks = .own
    }

    public enum PasteResult { case pasted, empty, needsConfirmation }

    /// Pastes text the way the program asked for it. Text that could run
    /// commands by itself is refused until the user says yes.
    public func paste(_ text: String, confirmed: Bool = false) -> PasteResult {
        lock.withLock {
            scrollToBottom()
            markInput(ending: false)
            let whole = text
            var text = text
            let mime = "text/plain"
            return text.withUTF8 { data in
                Array(mime.utf8).withUnsafeBufferPointer { type in
                    var types = GhosttyString(ptr: type.baseAddress, len: type.count)
                    var source = data
                    return withUnsafeMutablePointer(to: &source) { sourcePointer in
                        withUnsafePointer(to: &types) { typesPointer in
                            var paste = GhosttyPaste()
                            paste.size = MemoryLayout<GhosttyPaste>.size
                            paste.location = GHOSTTY_CLIPBOARD_LOCATION_STANDARD
                            paste.source = GHOSTTY_PASTE_SOURCE_CLIPBOARD
                            paste.mimes = typesPointer
                            paste.mimes_len = 1
                            paste.allow_unsafe = confirmed
                            paste.reader.userdata = UnsafeMutableRawPointer(sourcePointer)
                            paste.reader.read = { userdata, _, writer in
                                let data = userdata!.assumingMemoryBound(to: UnsafeBufferPointer<UInt8>.self).pointee
                                return writer.write(writer.userdata, data.baseAddress, data.count)
                            }
                            var pasted = false
                            let result = ghostty_terminal_paste(terminal, &paste, &pasted)
                            if result == GHOSTTY_REJECTED { return .needsConfirmation }
                            guard result == GHOSTTY_SUCCESS, pasted else { return .empty }
                            // A program can ask to fetch it by itself.
                            pastedText = whole
                            return .pasted
                        }
                    }
                }
            }
        }
    }

    public func focus(_ focused: Bool) {
        lock.withLock {
            guard mode(1004) else { return }
            pty.write(Data((focused ? "\u{1B}[I" : "\u{1B}[O").utf8))
        }
    }

    // MARK: Size and scrolling

    public func resize(columns: Int, rows: Int, cellWidth: Int, cellHeight: Int) {
        lock.withLock {
            let columns = max(2, columns), rows = max(1, rows)
            let same = columns == self.columns && rows == self.rows
            guard !same || cellPixels != (cellWidth, cellHeight) else { return }
            if columns != self.columns { startCountingAnew() }
            self.columns = columns
            self.rows = rows
            cellPixels = (cellWidth, cellHeight)
            ghostty_terminal_resize(terminal, UInt16(columns), UInt16(rows), UInt32(cellWidth), UInt32(cellHeight))
            pty.resize(columns: columns, rows: rows, width: columns * cellWidth, height: rows * cellHeight)
        }
        notify()
    }

    public func scroll(lines: Int) {
        lock.withLock {
            var target = GhosttyTerminalScrollViewport()
            target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA
            target.value.delta = lines
            ghostty_terminal_scroll_viewport(terminal, target)
        }
        notify()
    }

    public enum Place: Sendable { case top, bottom, row(Int), previousPrompt, nextPrompt }

    public func scroll(to place: Place) {
        lock.withLock {
            var target = GhosttyTerminalScrollViewport()
            switch place {
            case .top: target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_TOP
            case .bottom: target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
            case .row(let row):
                target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_ROW
                target.value.row = max(0, row - countDropped())
            case .previousPrompt, .nextPrompt:
                target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT
                if case .nextPrompt = place { target.value.delta_prompt = 1 } else { target.value.delta_prompt = -1 }
            }
            ghostty_terminal_scroll_viewport(terminal, target)
        }
        notify()
    }

    func scrollToBottom() {
        var target = GhosttyTerminalScrollViewport()
        target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
        ghostty_terminal_scroll_viewport(terminal, target)
    }

    /// How many columns it has now.
    public var columnCount: Int { lock.withLock { columns } }

    public struct Scrollbar: Equatable, Sendable {
        public var total, offset, length: Int
        /// The number of the first row on screen, counted as in Position.
        public var firstRow: Int
    }

    public var scrollbar: Scrollbar {
        lock.withLock {
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            return Scrollbar(total: Int(bar.total), offset: Int(bar.offset), length: Int(bar.len), firstRow: countDropped() + Int(bar.offset))
        }
    }

    // MARK: Modes

    func mode(_ number: UInt16) -> Bool {
        var config = GhosttyTerminalModeConfig(mode: number, value: false)
        return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MODE, &config) == GHOSTTY_SUCCESS && config.value
    }

    /// The program asked for mouse events.
    public var wantsMouse: Bool {
        lock.withLock {
            var tracking = false
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &tracking)
            return tracking
        }
    }

    /// Scrolling should send arrow keys: a full-screen program is running
    /// and did not ask for the mouse.
    public var scrollsWithArrows: Bool {
        lock.withLock {
            var active = GHOSTTY_TERMINAL_SCREEN_PRIMARY
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &active)
            return active == GHOSTTY_TERMINAL_SCREEN_ALTERNATE && mode(1007)
        }
    }

    public enum MouseAction: Sendable { case press, release, move }
    public enum MouseButton: Sendable { case left, right, middle, scrollUp, scrollDown, none }

    /// Reports the mouse to the program, at a column of the grid rather than
    /// a place on screen.
    public func mouse(_ action: MouseAction, button: MouseButton, column: Int, row: Int, modifiers: KeyModifiers, anyPressed: Bool) {
        lock.withLock {
            ghostty_mouse_encoder_set_from_terminal(mouseEncoder, terminal)
            var size = GhosttyMouseEncoderSize()
            size.size = MemoryLayout<GhosttyMouseEncoderSize>.size
            size.screen_width = UInt32(columns * cellPixels.width)
            size.screen_height = UInt32(rows * cellPixels.height)
            size.cell_width = UInt32(cellPixels.width)
            size.cell_height = UInt32(cellPixels.height)
            ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size)
            var pressed = anyPressed
            ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed)
            var trackCell = true
            ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_TRACK_LAST_CELL, &trackCell)

            ghostty_mouse_event_set_action(mouseEvent, action == .press ? GHOSTTY_MOUSE_ACTION_PRESS
                : action == .release ? GHOSTTY_MOUSE_ACTION_RELEASE : GHOSTTY_MOUSE_ACTION_MOTION)
            switch button {
            case .left: ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_LEFT)
            case .right: ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_RIGHT)
            case .middle: ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_MIDDLE)
            case .scrollUp: ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_FOUR)
            case .scrollDown: ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_FIVE)
            case .none: ghostty_mouse_event_clear_button(mouseEvent)
            }
            ghostty_mouse_event_set_mods(mouseEvent, GhosttyMods(modifiers.rawValue))
            ghostty_mouse_event_set_position(mouseEvent, GhosttyMousePosition(
                x: (Float(column) + 0.5) * Float(cellPixels.width), y: (Float(row) + 0.5) * Float(cellPixels.height)))
            var out = [UInt8](repeating: 0, count: 64)
            var count = 0
            if ghostty_mouse_encoder_encode(mouseEncoder, mouseEvent, &out, out.count, &count) == GHOSTTY_SUCCESS, count > 0 {
                pty.write(Data(out[..<count]))
            }
        }
    }
}
