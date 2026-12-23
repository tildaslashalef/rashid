import CPty
import Darwin
import Foundation
import GhosttyVt
import Synchronization

/// What a session tells its owner. Always called on the main queue.
@MainActor
public protocol TerminalSessionDelegate: AnyObject {
    /// The screen may have changed. Called once until the next snapshot.
    func sessionDidUpdate(_ session: TerminalSession)
    func sessionDidChangeTitle(_ session: TerminalSession)
    func sessionDidRing(_ session: TerminalSession)
    func session(_ session: TerminalSession, didCopy text: String)
    /// The program or the shell said what it is doing.
    func session(_ session: TerminalSession, didReport event: SessionEvent)
    /// The program ended.
    func sessionDidEnd(_ session: TerminalSession)
}

/// A program running in a terminal: its pseudo-terminal, the state of its
/// screen, and what is typed into it.
///
/// Output is read and interpreted on a thread of its own. The library's
/// handles are not thread-safe, so every use of them holds the lock.
public final class TerminalSession: @unchecked Sendable {
    public struct Launch: Sendable {
        public var program: String
        /// The first one is the program's own name.
        public var arguments: [String]
        public var environment: [String: String]
        public var directory: String

        public init(program: String, arguments: [String], environment: [String: String], directory: String) {
            self.program = program
            self.arguments = arguments
            self.environment = environment
            self.directory = directory
        }

        /// The user's login shell.
        public static func shell(directory: String?, version: String) -> Launch {
            let entry = getpwuid(getuid())
            let shell = entry.flatMap { String(validatingCString: $0.pointee.pw_shell) } ?? "/bin/zsh"
            let home = entry.flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
            var environment = ProcessInfo.processInfo.environment
            // What the shell should not take from whatever started the app.
            for name in environment.keys where name.hasPrefix("REX_") || name.hasPrefix("GHOSTTY_") || name.hasPrefix("ITERM_") {
                environment[name] = nil
            }
            environment["TERM"] = "xterm-256color"
            environment["COLORTERM"] = "truecolor"
            environment["TERM_PROGRAM"] = "rashid"
            environment["TERM_PROGRAM_VERSION"] = version
            environment["SHELL"] = shell
            environment["HOME"] = home
            environment["SHLVL"] = nil
            environment["OLDPWD"] = nil
            // An app opened from the Finder has no locale, and programs then
            // treat Arabic as bytes.
            if environment["LANG"] == nil, environment["LC_ALL"] == nil { environment["LANG"] = "en_US.UTF-8" }
            var start = directory ?? home
            var isDirectory: ObjCBool = false
            if !FileManager.default.fileExists(atPath: start, isDirectory: &isDirectory) || !isDirectory.boolValue { start = home }
            environment["PWD"] = start
            return Launch(program: shell, arguments: ["-" + (shell as NSString).lastPathComponent], environment: environment, directory: start)
        }
    }

    @MainActor public weak var delegate: TerminalSessionDelegate?

    let lock = NSLock()
    let terminal: GhosttyTerminal
    private let renderState: GhosttyRenderState
    private var rowIterator: GhosttyRenderStateRowIterator?
    private var rowCells: GhosttyRenderStateRowCells?
    private let encoder: GhosttyKeyEncoder
    private let event: GhosttyKeyEvent
    private let mouseEncoder: GhosttyMouseEncoder
    private let mouseEvent: GhosttyMouseEvent

    private let descriptor: Int32
    private let process: pid_t
    private let writes = DispatchQueue(label: "rashid.session.write")
    private let updatePending = Atomic(false)
    private let ended = Atomic(false)

    // Guarded by the lock.
    private var screen = Screen()
    private var columns: Int
    private var rows: Int
    private var cellPixels = (width: 8, height: 16)
    private var palette: Palette
    private var isDark: Bool
    private var heldSince: ContinuousClock.Instant?
    private var programTitle = ""

    /// Who marks where the input starts: nobody yet, the session, or the shell.
    private enum Marks { case none, own, shell }
    private var marks = Marks.none
    /// The session is writing a mark of its own.
    private var isMarking = false
    /// The shell marks its commands, so their start and end are known.
    private let marksCommands = Atomic(false)

    /// Rows above the screen that a snapshot includes.
    static let overscan = 6

    public init(launch: Launch, columns: Int, rows: Int, palette: Palette, isDark: Bool, scrollback: Int) throws {
        self.columns = max(2, columns)
        self.rows = max(1, rows)
        self.palette = palette
        self.isDark = isDark

        var terminal: GhosttyTerminal?
        var state: GhosttyRenderState?
        var encoder: GhosttyKeyEncoder?
        var event: GhosttyKeyEvent?
        var mouseEncoder: GhosttyMouseEncoder?
        var mouseEvent: GhosttyMouseEvent?
        guard ghostty_terminal_new(nil, &terminal, UInt16(self.columns), UInt16(self.rows)) == GHOSTTY_SUCCESS, let terminal,
              ghostty_render_state_new(nil, &state) == GHOSTTY_SUCCESS, let state,
              ghostty_render_state_row_iterator_new(nil, &rowIterator) == GHOSTTY_SUCCESS,
              ghostty_render_state_row_cells_new(nil, &rowCells) == GHOSTTY_SUCCESS,
              ghostty_key_encoder_new(nil, &encoder) == GHOSTTY_SUCCESS, let encoder,
              ghostty_key_event_new(nil, &event) == GHOSTTY_SUCCESS, let event,
              ghostty_mouse_encoder_new(nil, &mouseEncoder) == GHOSTTY_SUCCESS, let mouseEncoder,
              ghostty_mouse_event_new(nil, &mouseEvent) == GHOSTTY_SUCCESS, let mouseEvent
        else { throw POSIXError(.ENOMEM) }
        self.terminal = terminal
        renderState = state
        self.encoder = encoder
        self.event = event
        self.mouseEncoder = mouseEncoder
        self.mouseEvent = mouseEvent

        var child: pid_t = 0
        var arguments = launch.arguments.map { strdup($0) } + [nil]
        var environment = launch.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for pointer in arguments + environment { free(pointer) } }
        descriptor = cpty_spawn(launch.program, &arguments, &environment, launch.directory,
                                UInt16(self.columns), UInt16(self.rows), &child)
        process = child
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }

        configure(scrollback: scrollback)
        read()
    }

    deinit {
        if !ended.load(ordering: .relaxed) { kill(process, SIGHUP) }
        ghostty_mouse_event_free(mouseEvent)
        ghostty_mouse_encoder_free(mouseEncoder)
        ghostty_key_event_free(event)
        ghostty_key_encoder_free(encoder)
        ghostty_render_state_row_cells_free(rowCells)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(renderState)
        ghostty_terminal_free(terminal)
    }

    // MARK: Setting up

    private static func from(_ userdata: UnsafeMutableRawPointer?) -> TerminalSession {
        Unmanaged<TerminalSession>.fromOpaque(userdata!).takeUnretainedValue()
    }

    private func configure(scrollback: Int) {
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_USERDATA, Unmanaged.passUnretained(self).toOpaque())

        let write: GhosttyTerminalWritePtyFn = { _, userdata, data, length in
            guard let data, length > 0 else { return }
            TerminalSession.from(userdata).send(Data(bytes: data, count: length))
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

    private func tell(_ event: SessionEvent) {
        DispatchQueue.main.async { self.delegate?.session(self, didReport: event) }
    }

    private func listenToReports() {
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

    private func applyColors() {
        func rgb(_ color: RGB) -> GhosttyColorRgb { GhosttyColorRgb(r: color.r, g: color.g, b: color.b) }
        var foreground = rgb(palette.foreground), background = rgb(palette.background), cursor = rgb(palette.cursor)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &foreground)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &background)
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &cursor)
        var colors = [GhosttyColorRgb](repeating: GhosttyColorRgb(), count: 256)
        ghostty_color_palette_default(&colors)
        for (index, color) in palette.ansi.prefix(16).enumerated() { colors[index] = rgb(color) }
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
                    send(Data(buffer[..<count]))
                }
            }
        }
        notify()
    }

    static func string(_ value: GhosttyString) -> String {
        guard let pointer = value.ptr, value.len > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: pointer, count: value.len), as: UTF8.self)
    }

    // MARK: Reading

    private func read() {
        let descriptor = descriptor, process = process
        let thread = Thread { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 1 << 16)
            while true {
                let count = Darwin.read(descriptor, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0, let self else { break }
                self.lock.withLock { ghostty_terminal_vt_write(self.terminal, buffer, count) }
                self.notify()
            }
            self?.finish()
            var status: Int32 = 0
            waitpid(process, &status, 0)
            close(descriptor)
        }
        thread.name = "rashid.session.read"
        thread.stackSize = 1 << 21
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func finish() {
        guard !ended.exchange(true, ordering: .relaxed) else { return }
        DispatchQueue.main.async { self.delegate?.sessionDidEnd(self) }
    }

    /// Asks for a new snapshot, once until it is taken.
    private func notify() {
        guard !updatePending.exchange(true, ordering: .acquiringAndReleasing) else { return }
        DispatchQueue.main.async { self.delegate?.sessionDidUpdate(self) }
    }

    /// Ends the program as closing its window would.
    public func terminate() {
        guard !ended.load(ordering: .relaxed) else { return }
        kill(process, SIGHUP)
    }

    public var isRunning: Bool { !ended.load(ordering: .relaxed) }

    // MARK: Writing

    private func send(_ data: Data) {
        let descriptor = descriptor
        writes.async { [weak self] in
            guard self?.isRunning == true else { return }
            data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let count = Darwin.write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
                    if count < 0 { if errno == EINTR || errno == EAGAIN { continue } else { return } }
                    offset += count
                }
            }
        }
    }

    /// Sends text as typed, for text that no key press carries.
    public func type(_ text: String) {
        lock.withLock { scrollToBottom() }
        send(Data(text.utf8))
        notify()
    }

    public func press(_ key: KeyPress) {
        lock.withLock {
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
            ghostty_key_event_set_action(event, key.isRepeat ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_PRESS)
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
            guard !output.isEmpty else { return }
            clearSelectionLocked()
            scrollToBottom()
            markInput(ending: key.code == KeyCode.enter || key.modifiers.contains(.control))
            send(Data(output))
        }
        notify()
    }

    /// Marks where the input starts, for a shell that doesn't (OSC 133), so
    /// that what is typed has a direction of its own whatever the prompt
    /// says. The mark goes into the terminal just before the first key.
    private func markInput(ending: Bool) {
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
                            return result == GHOSTTY_SUCCESS && pasted ? .pasted : .empty
                        }
                    }
                }
            }
        }
    }

    public func focus(_ focused: Bool) {
        lock.withLock {
            guard mode(1004) else { return }
            send(Data((focused ? "\u{1B}[I" : "\u{1B}[O").utf8))
        }
    }

    // MARK: Size and scrolling

    public func resize(columns: Int, rows: Int, cellWidth: Int, cellHeight: Int) {
        lock.withLock {
            let columns = max(2, columns), rows = max(1, rows)
            let same = columns == self.columns && rows == self.rows
            guard !same || cellPixels != (cellWidth, cellHeight) else { return }
            self.columns = columns
            self.rows = rows
            cellPixels = (cellWidth, cellHeight)
            ghostty_terminal_resize(terminal, UInt16(columns), UInt16(rows), UInt32(cellWidth), UInt32(cellHeight))
            if isRunning {
                _ = cpty_resize(descriptor, UInt16(columns), UInt16(rows), UInt16(clamping: columns * cellWidth), UInt16(clamping: rows * cellHeight))
            }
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
                target.value.row = max(0, row)
            case .previousPrompt, .nextPrompt:
                target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA_PROMPT
                if case .nextPrompt = place { target.value.delta_prompt = 1 } else { target.value.delta_prompt = -1 }
            }
            ghostty_terminal_scroll_viewport(terminal, target)
        }
        notify()
    }

    private func scrollToBottom() {
        var target = GhosttyTerminalScrollViewport()
        target.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
        ghostty_terminal_scroll_viewport(terminal, target)
    }

    public struct Scrollbar: Equatable, Sendable {
        public var total, offset, length: Int
    }

    public var scrollbar: Scrollbar {
        lock.withLock {
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            return Scrollbar(total: Int(bar.total), offset: Int(bar.offset), length: Int(bar.len))
        }
    }

    // MARK: Modes

    private func mode(_ number: UInt16) -> Bool {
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
                send(Data(out[..<count]))
            }
        }
    }

    // MARK: Selection

    /// A cell counted from the top of the scrollback, so that it stays the
    /// same while the screen scrolls.
    public struct Position: Equatable, Comparable, Sendable {
        public var row: Int
        public var column: Int
        public init(row: Int, column: Int) { (self.row, self.column) = (row, column) }
        public static func < (a: Position, b: Position) -> Bool { (a.row, a.column) < (b.row, b.column) }
    }

    public enum Granularity: Sendable { case cell, word, line }

    /// The position of a cell on screen.
    public func position(row: Int, column: Int) -> Position {
        let bar = scrollbar
        return Position(row: bar.offset + min(max(0, row), max(0, bar.length - 1)), column: column)
    }

    private func reference(_ position: Position) -> GhosttyGridRef? {
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_SCREEN
        point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: min(position.column, columns - 1)), y: UInt32(clamping: position.row))
        var reference = GhosttyGridRef()
        return ghostty_terminal_grid_ref(terminal, point, &reference) == GHOSTTY_SUCCESS ? reference : nil
    }

    /// Selects from one position to another, in the order of the text.
    public func select(from start: Position, to end: Position, by granularity: Granularity) {
        lock.withLock {
            guard let first = reference(min(start, end)), let last = reference(max(start, end)) else { return }
            var selection = GhosttySelection(start: first, end: last, rectangle: false)
            func widened(_ reference: GhosttyGridRef) -> GhosttySelection? {
                var found = GhosttySelection()
                switch granularity {
                case .cell: return nil
                case .word:
                    var options = GhosttyTerminalSelectWordOptions()
                    options.size = MemoryLayout<GhosttyTerminalSelectWordOptions>.size
                    options.ref = reference
                    return ghostty_terminal_select_word(terminal, &options, &found) == GHOSTTY_SUCCESS ? found : nil
                case .line:
                    var options = GhosttyTerminalSelectLineOptions()
                    options.size = MemoryLayout<GhosttyTerminalSelectLineOptions>.size
                    options.ref = reference
                    return ghostty_terminal_select_line(terminal, &options, &found) == GHOSTTY_SUCCESS ? found : nil
                }
            }
            if let whole = widened(first) { selection.start = whole.start; if start == end { selection.end = whole.end } }
            if start != end, let whole = widened(last) { selection.end = whole.end }
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
        }
        notify()
    }

    public func selectAll() {
        lock.withLock {
            var selection = GhosttySelection()
            guard ghostty_terminal_select_all(terminal, &selection) == GHOSTTY_SUCCESS else { return }
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
        }
        notify()
    }

    public func clearSelection() {
        lock.withLock { clearSelectionLocked() }
        notify()
    }

    private func clearSelectionLocked() {
        ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
    }

    /// The selected text in the order it was written, with wrapped lines
    /// joined.
    public var selectedText: String? {
        lock.withLock {
            var selection = GhosttySelection()
            guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS else { return nil }
            return text(selection)
        }
    }

    /// Everything the terminal holds, for tests and accessibility.
    public var allText: String {
        lock.withLock { text(nil) ?? "" }
    }

    /// Every line it holds, wrapped rows joined, for searching.
    public func lines() -> [TextSearch.Line] {
        let (text, wraps): (String, [Bool]) = lock.withLock {
            guard let text = text(nil, joinsRows: false) else { return ("", []) }
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            let wraps = (0..<Int(bar.total)).map { row -> Bool in
                guard var reference = reference(Position(row: row, column: 0)) else { return false }
                var raw: GhosttyRow = 0
                var wraps = false
                guard ghostty_grid_ref_row(&reference, &raw) == GHOSTTY_SUCCESS else { return false }
                ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &wraps)
                return wraps
            }
            return (text, wraps)
        }
        var lines: [TextSearch.Line] = []
        var isOpen = false
        for (row, part) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if isOpen { lines[lines.count - 1].text += part; lines[lines.count - 1].rows += 1 } else { lines.append(.init(row: row, rows: 1, text: String(part))) }
            isOpen = wraps.indices.contains(row) && wraps[row]
        }
        return lines
    }

    /// The address a program gave the text of a cell (OSC 8).
    public func link(at position: Position) -> String? {
        lock.withLock {
            guard var reference = reference(position) else { return nil }
            var count = 0
            guard ghostty_grid_ref_hyperlink_uri(&reference, nil, 0, &count) == GHOSTTY_OUT_OF_SPACE, count > 0, count < 1 << 14 else { return nil }
            var bytes = [UInt8](repeating: 0, count: count)
            guard ghostty_grid_ref_hyperlink_uri(&reference, &bytes, bytes.count, &count) == GHOSTTY_SUCCESS else { return nil }
            return String(decoding: bytes.prefix(count), as: UTF8.self)
        }
    }

    /// What the last command printed, for a shell that marks its commands.
    public var lastOutput: String? {
        lock.withLock {
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            var row = Int(bar.total) - 1
            var isAbovePrompt = false
            while row >= 0 {
                defer { row -= 1 }
                guard var reference = reference(Position(row: row, column: 0)) else { continue }
                var cell: GhosttyCell = 0
                var role = GHOSTTY_CELL_SEMANTIC_OUTPUT
                guard ghostty_grid_ref_cell(&reference, &cell) == GHOSTTY_SUCCESS else { continue }
                ghostty_cell_get(cell, GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &role)
                if role != GHOSTTY_CELL_SEMANTIC_OUTPUT { isAbovePrompt = true; continue }
                guard isAbovePrompt else { continue }
                var selection = GhosttySelection()
                guard ghostty_terminal_select_output(terminal, &reference, &selection) == GHOSTTY_SUCCESS else { continue }
                if let text = text(selection), !text.isEmpty { return text }
            }
            return nil
        }
    }

    private func text(_ selection: GhosttySelection?, joinsRows: Bool = true) -> String? {
        var formatter: GhosttyFormatter?
        guard ghostty_formatter_terminal_new(nil, &formatter, terminal) == GHOSTTY_SUCCESS, let formatter else { return nil }
        defer { ghostty_formatter_free(formatter) }
        var plain = GHOSTTY_FORMATTER_FORMAT_PLAIN
        var yes = true
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EMIT, &plain)
        var unwraps = joinsRows
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwraps)
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_TRIM, &yes)
        if var selection { ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, &selection) }
        var pointer: UnsafeMutablePointer<UInt8>?
        var count = 0
        guard ghostty_formatter_format_alloc(formatter, nil, &pointer, &count) == GHOSTTY_SUCCESS, let pointer else { return nil }
        defer { ghostty_free(nil, pointer, count) }
        return Script.withoutForms(String(decoding: UnsafeBufferPointer(start: pointer, count: count), as: UTF8.self))
    }

    // MARK: Snapshot

    /// How long a program may keep the screen from changing (mode 2026).
    private static let longestHold = Duration.milliseconds(200)

    /// The screen now. Nil while a program is in the middle of a change it
    /// asked not to be shown; another update follows.
    public func snapshot() -> Screen? {
        lock.withLock {
            updatePending.store(false, ordering: .releasing)
            if let since = heldSince, since.duration(to: .now) < Self.longestHold {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.notify() }
                return nil
            }
            guard ghostty_render_state_update(renderState, terminal) == GHOSTTY_SUCCESS else { return nil }
            readRows()
            readCursor()
            var bar = GhosttyTerminalScrollbar()
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &bar)
            screen.firstRow = Int(bar.offset) - screen.above
            ghostty_render_state_clean(renderState)
            return screen
        }
    }

    private func readRows() {
        var dirty = GHOSTTY_RENDER_STATE_DIRTY_FALSE
        var overscan = GhosttyRenderStateOverscan()
        var columns: UInt16 = 0, rows: UInt16 = 0
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty)
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_OVERSCAN, &overscan)
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_COLS, &columns)
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_ROWS, &rows)
        let above = Int(overscan.above), count = above + Int(rows)
        let fits = screen.columns == Int(columns) && screen.above == above && screen.rows.count == count
        if fits, dirty == GHOSTTY_RENDER_STATE_DIRTY_FALSE { return }
        let everything = !fits || dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL
        if !fits {
            screen.columns = Int(columns)
            screen.above = above
            screen.rows = Array(repeating: ScreenRow(cells: Array(repeating: Cell(), count: Int(columns))), count: count)
            screen.selections = Array(repeating: nil, count: count)
        }
        ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rowIterator)
        while ghostty_render_state_row_iterator_next(rowIterator) {
            var y: Int32 = 0
            var isDirty = false
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_VIEWPORT_Y, &y)
            ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_DIRTY, &isDirty)
            let index = Int(y) + above
            guard everything || isDirty, screen.rows.indices.contains(index) else { continue }
            screen.rows[index] = readRow(columns: Int(columns))
            var selection = GhosttyRenderStateRowSelection()
            selection.size = MemoryLayout<GhosttyRenderStateRowSelection>.size
            let selected = ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS
            screen.selections[index] = selected && selection.start_x <= selection.end_x ? Int(selection.start_x)...Int(selection.end_x) : nil
        }
    }

    private func readRow(columns: Int) -> ScreenRow {
        var raw: GhosttyRow = 0
        ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_RAW, &raw)
        var wraps = false, continues = false
        ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &wraps)
        ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP_CONTINUATION, &continues)
        ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &rowCells)

        var cells: [Cell] = []
        cells.reserveCapacity(columns)
        while ghostty_render_state_row_cells_next(rowCells) { cells.append(readCell()) }
        while cells.count < columns { cells.append(Cell()) }
        return ScreenRow(cells: cells, wraps: wraps, continues: continues)
    }

    private func readCell() -> Cell {
        var raw: GhosttyCell = 0
        ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw)
        guard raw != 0 else { return Cell() }
        var cell = Cell()
        var tag = GHOSTTY_CELL_CONTENT_CODEPOINT
        var wide = GHOSTTY_CELL_WIDE_NARROW
        var styled = false
        var role = GHOSTTY_CELL_SEMANTIC_OUTPUT
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CONTENT_TAG, &tag)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_HAS_STYLING, &styled)
        ghostty_cell_get(raw, GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &role)
        cell.width = wide == GHOSTTY_CELL_WIDE_WIDE ? .wide : wide == GHOSTTY_CELL_WIDE_SPACER_TAIL ? .tail : .narrow
        cell.role = role == GHOSTTY_CELL_SEMANTIC_PROMPT ? .prompt : role == GHOSTTY_CELL_SEMANTIC_INPUT ? .input : .output

        if tag == GHOSTTY_CELL_CONTENT_CODEPOINT || tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
            ghostty_cell_get(raw, GHOSTTY_CELL_DATA_CODEPOINT, &cell.scalar)
        }
        if tag == GHOSTTY_CELL_CONTENT_CODEPOINT_GRAPHEME {
            var scalars = [UInt32](repeating: 0, count: 16)
            let count = scalars.withUnsafeMutableBufferPointer { buffer in
                var out = GhosttyCodepointBuffer(ptr: buffer.baseAddress, cap: buffer.count, len: 0)
                ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &out)
                return min(out.len, out.cap)
            }
            if count > 1 { cell.marks = Array(scalars[1..<count]) }
        }
        if cell.scalar >= 0xFB50, let letters = Script.letters(ofForm: cell.scalar) {
            cell.scalar = letters[0]
            cell.marks = letters.dropFirst() + cell.marks
        }
        var color = GhosttyColorRgb()
        if styled || tag == GHOSTTY_CELL_CONTENT_BG_COLOR_PALETTE || tag == GHOSTTY_CELL_CONTENT_BG_COLOR_RGB {
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &color) == GHOSTTY_SUCCESS {
                cell.background = RGB(color.r, color.g, color.b)
            }
        }
        if styled {
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &color) == GHOSTTY_SUCCESS {
                cell.foreground = RGB(color.r, color.g, color.b)
            }
            var style = GhosttyStyle()
            ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style)
            cell.style = Cell.Style(rawValue: style.flags & 0xFF)
            cell.underline = UInt8(style.flags >> 8 & 0x7)
        }
        return cell
    }

    private func readCursor() {
        var cursor = GhosttyRenderStateCursor()
        cursor.size = MemoryLayout<GhosttyRenderStateCursor>.size
        guard ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor) == GHOSTTY_SUCCESS, cursor.viewport_has_value else {
            screen.cursor = nil
            return
        }
        let shape: CursorShape? = switch cursor.visual_style {
        case GHOSTTY_CURSOR_STYLE_BAR: .bar
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: .underline
        case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: .hollow
        default: .block
        }
        screen.cursor = Cursor(row: Int(cursor.viewport_y) + screen.above, column: Int(cursor.viewport_x), shape: shape ?? .block, visible: cursor.visible)
    }

    /// The cursor's shape until a program asks for another.
    public func setCursorShape(_ shape: CursorShape) {
        lock.withLock {
            var style = switch shape {
            case .bar: GHOSTTY_CURSOR_STYLE_BAR
            case .underline: GHOSTTY_CURSOR_STYLE_UNDERLINE
            default: GHOSTTY_CURSOR_STYLE_BLOCK
            }
            ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_DEFAULT_CURSOR_STYLE, &style)
        }
        notify()
    }

    // MARK: The program

    /// The title the program set.
    public var title: String { lock.withLock { programTitle } }

    /// The process that is reading what is typed.
    private var foreground: pid_t {
        guard isRunning else { return process }
        let group = tcgetpgrp(descriptor)
        return group > 0 ? group : process
    }

    /// A program other than the shell is running.
    public var isBusy: Bool { isRunning && foreground != process }

    public var programName: String {
        var name = [CChar](repeating: 0, count: 256)
        guard proc_name(foreground, &name, UInt32(name.count)) > 0 else { return "" }
        return String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The folder the program in front is in.
    public var directory: String? {
        for pid in [foreground, process] {
            var info = proc_vnodepathinfo()
            let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { continue }
            let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if !path.isEmpty { return path }
        }
        return nil
    }
}
