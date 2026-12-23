import Foundation
import GhosttyVt
import Synchronization

extension TerminalSession {
    // MARK: Setting up

    static func from(_ userdata: UnsafeMutableRawPointer?) -> TerminalSession {
        Unmanaged<TerminalSession>.fromOpaque(userdata!).takeUnretainedValue()
    }

    func configure(scrollback: Int) {
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())

        let write: GhosttyTerminalWritePtyFn = { _, userdata, data, length in
            guard let data, length > 0 else { return }
            TerminalSession.from(userdata).pty.write(Data(bytes: data, count: length))
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(write, to: UnsafeRawPointer.self))

        let bell: GhosttyTerminalBellFn = { _, userdata in
            let session = TerminalSession.from(userdata)
            DispatchQueue.main.async { session.delegate?.sessionDidRing(session) }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_BELL, unsafeBitCast(bell, to: UnsafeRawPointer.self))

        let title: GhosttyTerminalTitleChangedFn = { terminal, userdata in
            let session = TerminalSession.from(userdata)
            var value = GhosttyString()
            guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_TITLE, &value) == GHOSTTY_SUCCESS else { return }
            session.programTitle = TerminalSession.string(value)
            DispatchQueue.main.async { session.delegate?.sessionDidChangeTitle(session) }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, unsafeBitCast(title, to: UnsafeRawPointer.self))

        // What it is called, for programs that ask.
        let version: GhosttyTerminalXtversionFn = { _, userdata in
            let name = TerminalSession.from(userdata).name
            return GhosttyString(ptr: name.baseAddress, len: name.count)
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_XTVERSION, unsafeBitCast(version, to: UnsafeRawPointer.self))
        var terminfo = GhosttyString(ptr: terminfo.baseAddress, len: terminfo.count)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_TERMINFO_NAME, &terminfo)

        // Everything starts over, and so does what is known here.
        let reset: GhosttyTerminalResetFn = { _, userdata in
            let session = TerminalSession.from(userdata)
            session.marks = .none
            session.heldSince = nil
            session.programTitle = ""
            DispatchQueue.main.async { session.delegate?.sessionDidChangeTitle(session) }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_RESET, unsafeBitCast(reset, to: UnsafeRawPointer.self))

        // Shells such as fish ask what the terminal is, and wait for it.
        let attributes: GhosttyTerminalDeviceAttributesFn = { _, _, out in
            guard let out else { return false }
            out.pointee = GhosttyDeviceAttributes()
            out.pointee.primary.conformance_level = 62
            out.pointee.primary.features.0 = 22
            out.pointee.primary.num_features = 1
            out.pointee.secondary.device_type = 1
            out.pointee.secondary.firmware_version = 10
            return true
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_DEVICE_ATTRIBUTES, unsafeBitCast(attributes, to: UnsafeRawPointer.self))

        let size: GhosttyTerminalSizeFn = { _, userdata, out in
            let session = TerminalSession.from(userdata)
            out?.pointee = GhosttySizeReportSize(rows: UInt16(session.rows), columns: UInt16(session.columns),
                                                 cell_width: UInt32(session.cellPixels.width), cell_height: UInt32(session.cellPixels.height))
            return true
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SIZE, unsafeBitCast(size, to: UnsafeRawPointer.self))

        let scheme: GhosttyTerminalColorSchemeFn = { _, userdata, out in
            out?.pointee = TerminalSession.from(userdata).isDark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT
            return true
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_SCHEME, unsafeBitCast(scheme, to: UnsafeRawPointer.self))

        let hold: GhosttyTerminalRenderHoldFn = { _, userdata, held in
            TerminalSession.from(userdata).heldSince = held ? .now : nil
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_RENDER_HOLD, unsafeBitCast(hold, to: UnsafeRawPointer.self))

        // Programs may put text on the clipboard (OSC 52). Reading it back
        // is not offered: a program could take it without asking.
        let copy: GhosttyTerminalClipboardWriteFn = { _, userdata, write in
            guard let write else { return }
            let session = TerminalSession.from(userdata)
            let request = write.pointee
            let contents = UnsafeBufferPointer(start: request.contents, count: request.contents_len)
            let text = contents.first { TerminalSession.string($0.mime).hasPrefix("text/plain") }.map { TerminalSession.string($0.data) }
            var reply = GhosttyClipboardWriteReply(size: MemoryLayout<GhosttyClipboardWriteReply>.size,
                                                   result: text == nil ? GHOSTTY_CLIPBOARD_WRITE_RESULT_UNSUPPORTED : GHOSTTY_CLIPBOARD_WRITE_RESULT_SUCCESS,
                                                   remember: false)
            request.reply(write, &reply)
            if let text, !text.isEmpty { DispatchQueue.main.async { session.delegate?.session(session, didCopy: text) } }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_CLIPBOARD_WRITE, unsafeBitCast(copy, to: UnsafeRawPointer.self))

        listenToReports()

        // The library would take pictures (kitty graphics) and say so, but
        // nothing here draws them yet. No room for any turns that off.
        var pictures: UInt64 = 0
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_KITTY_IMAGE_STORAGE_LIMIT, &pictures)

        var lines = scrollback
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES, &lines)
        // The library also stops at a number of bytes, some 600 lines unless
        // told otherwise. The lines are what Settings promises.
        var bytes = Int.max
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &bytes)
        var overscan = GhosttyRenderStateOverscan(above: UInt16(Self.overscan), below: 0)
        ghostty_render_state_set(renderState, GHOSTTY_RENDER_STATE_OPT_OVERSCAN, &overscan)
        applyColors()
    }

    func tell(_ event: SessionEvent) {
        DispatchQueue.main.async { self.delegate?.session(self, didReport: event) }
    }

    func listenToReports() {
        let status: GhosttyTerminalProgramStatusFn = { _, userdata, report in
            guard let report = report?.pointee else { return }
            let state: SessionEvent.Report.State? = switch report.state {
            case GHOSTTY_PROGRAM_STATUS_STATE_IDLE: .idle
            case GHOSTTY_PROGRAM_STATUS_STATE_WORKING: .working
            case GHOSTTY_PROGRAM_STATUS_STATE_DONE: .done
            case GHOSTTY_PROGRAM_STATUS_STATE_BLOCKED: .blocked
            case GHOSTTY_PROGRAM_STATUS_STATE_ERROR: .error
            case GHOSTTY_PROGRAM_STATUS_STATE_CLEAR: .clear
            default: nil
            }
            guard let state else { return }
            let title = TerminalSession.string(report.title), message = TerminalSession.string(report.message)
            TerminalSession.from(userdata).tell(.report(.init(state, id: TerminalSession.string(report.id), percent: report.progress < 0 ? nil : Int(report.progress),
                                                             message: message.isEmpty ? title : message)))
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_PROGRAM_STATUS, unsafeBitCast(status, to: UnsafeRawPointer.self))

        let progress: GhosttyTerminalProgressReportFn = { _, userdata, report in
            guard let report = report?.pointee else { return }
            let new: SessionEvent.Progress = switch report.state {
            case GHOSTTY_TERMINAL_PROGRESS_STATE_SET: .percent(min(max(Int(report.progress), 0), 100))
            case GHOSTTY_TERMINAL_PROGRESS_STATE_ERROR: .failed
            case GHOSTTY_TERMINAL_PROGRESS_STATE_INDETERMINATE: .busy
            case GHOSTTY_TERMINAL_PROGRESS_STATE_PAUSE: .paused
            default: .none
            }
            TerminalSession.from(userdata).tell(.progress(new))
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_PROGRESS_REPORT, unsafeBitCast(progress, to: UnsafeRawPointer.self))

        let notification: GhosttyTerminalDesktopNotificationFn = { _, userdata, notification in
            guard let notification = notification?.pointee else { return }
            TerminalSession.from(userdata).tell(.notification(title: TerminalSession.string(notification.title), body: TerminalSession.string(notification.body)))
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_DESKTOP_NOTIFICATION, unsafeBitCast(notification, to: UnsafeRawPointer.self))

        let prompt: GhosttyTerminalSemanticPromptFn = { _, userdata, event in
            let session = TerminalSession.from(userdata)
            guard let event = event?.pointee, !session.isMarking else { return }
            switch event.kind {
            case GHOSTTY_SEMANTIC_PROMPT_PROMPT_START: session.tell(.promptStarted)
            case GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START:
                session.marksCommands.store(true, ordering: .relaxed)
                session.tell(.commandStarted)
            case GHOSTTY_SEMANTIC_PROMPT_COMMAND_END: session.tell(.commandEnded(exitCode: event.has_exit_code ? Int(event.exit_code) : nil))
            default: break
            }
        }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SEMANTIC_PROMPT, unsafeBitCast(prompt, to: UnsafeRawPointer.self))
    }

    /// The shell says itself when a command starts and ends.
    public var reportsCommands: Bool { marksCommands.load(ordering: .relaxed) }

    func applyColors() {
        func rgb(_ color: RGB) -> GhosttyColorRgb { GhosttyColorRgb(r: color.r, g: color.g, b: color.b) }
        var foreground = rgb(palette.foreground), background = rgb(palette.background), cursor = rgb(palette.cursor)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &foreground)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &background)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cursor)
        var colors = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256)
        ghostty_color_palette_default(&colors)
        for (index, color) in palette.ansi.prefix(16).enumerated() { colors[index] = rgb(color) }
        // From dark to light on a light background too, as programs expect.
        if palette.mixesAllColors { ghostty_color_palette_generate(colors, nil, &background, &foreground, false, &colors) }
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, colors)
    }

    public func setPalette(_ palette: Palette, isDark: Bool) {
        lock.withLock {
            guard palette != self.palette || isDark != self.isDark else { return }
            self.palette = palette
            self.isDark = isDark
            applyColors()
            // Tell programs that asked to know (mode 2031).
            if mode(2031) {
                var buffer = [UInt8](repeating: 0, count: 32)
                var count = 0
                if ghostty_color_scheme_report_encode(isDark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT,
                                                      &buffer, buffer.count, &count) == GHOSTTY_SUCCESS {
                    pty.write(Data(buffer[..<count]))
                }
            }
        }
        notify()
    }

    static func string(_ value: GhosttyString) -> String {
        guard let pointer = value.ptr, value.len > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: value.len), as: UTF8.self)
    }
}
