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
    /// A program asked what is on the clipboard and was told nothing.
    func sessionWantsClipboard(_ session: TerminalSession)
    /// The program ended.
    func sessionDidEnd(_ session: TerminalSession)
}

extension TerminalSessionDelegate {
    public func sessionWantsClipboard(_ session: TerminalSession) {}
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
        /// The program to start when this one can't be.
        public var fallback: String?

        public init(program: String, arguments: [String], environment: [String: String], directory: String) {
            self.program = program
            self.arguments = arguments
            self.environment = environment
            self.directory = directory
        }

        mutating func use(shell: String) {
            program = shell
            arguments = ["-" + (shell as NSString).lastPathComponent]
            environment["SHELL"] = shell
        }

        /// The user's login shell. A zsh reads the files in zshMarks before
        /// the user's own, to mark its commands (Support/shell).
        public static func shell(directory: String?, version: String, zshMarks: String? = nil) -> Launch {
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
            var launch = Launch(program: shell, arguments: [], environment: environment, directory: start)
            launch.use(shell: shell)
            launch.fallback = "/bin/zsh"
            if let zshMarks { launch.markCommands(with: zshMarks) }
            return launch
        }

        mutating func markCommands(with folder: String) {
            guard (program as NSString).lastPathComponent == "zsh" else { return }
            environment["RASHID_ZDOTDIR"] = environment["ZDOTDIR"]
            environment["ZDOTDIR"] = folder
        }
    }

    @MainActor public weak var delegate: TerminalSessionDelegate?

    let lock = NSLock()
    let terminal: GhosttyTerminal
    let renderState: GhosttyRenderState
    var rowIterator: GhosttyRenderStateRowIterator?
    var rowCells: GhosttyRenderStateRowCells?
    var pictureIterator: GhosttyRenderStateImageIterator?
    let encoder: GhosttyKeyEncoder
    let event: GhosttyKeyEvent
    let mouseEncoder: GhosttyMouseEncoder
    let mouseEvent: GhosttyMouseEvent

    /// What it answers when asked for its name, and for the entry in
    /// terminfo that describes it. The library reads them where they are.
    let name, terminfo: UnsafeMutableBufferPointer<UInt8>

    let pty: Pty
    let updatePending = Atomic(false)
    let ended = Atomic(false)
    let packPending = Atomic(false)
    /// How long nothing may change before the history is packed.
    let quietTime: Double

    // Guarded by the lock.
    var screen = Screen()
    /// The pictures in view, by their number.
    var images: [UInt32: PictureImage] = [:]
    var picturesGeneration: UInt64 = 0
    var picturesAbove = 0
    var columns: Int
    var rows: Int
    var cellPixels = (width: 8, height: 16)
    var palette: Palette
    var isDark: Bool
    var heldSince: ContinuousClock.Instant?
    var programTitle = ""

    /// Who marks where the input starts: nobody yet, the session, or the shell.
    enum Marks { case none, own, shell }
    var marks = Marks.none
    /// The session is writing a mark of its own.
    var isMarking = false
    /// The shell marks its commands, so their start and end are known.
    let marksCommands = Atomic(false)

    /// The commands that ran, oldest first.
    var commands: [CommandRecord] = []
    var commandCount = 0
    /// Where the input that is being typed begins.
    var inputStart: GhosttyTrackedGridRef?
    /// The start of a mark whose end is still to come, and the command of one
    /// too long for the library.
    var heldMark: [UInt8] = []
    var longCommand: String?
    /// Lines the user marked.
    var bookmarks: [GhosttyTrackedGridRef] = []

    /// What the user said about the clipboard; nil when not asked yet.
    var clipboardAccess: ClipboardAccess?
    var clipboardText: String?
    /// The process group that the user's answer is about.
    var clipboardAsker: pid_t?
    /// For a program that fetches what was pasted.
    var pastedText: String?

    /// Rows that fell off the top of the history, for counting the others.
    var dropped = 0
    /// Follows a row of the history whose number is known.
    var ruler: GhosttyTrackedGridRef?
    var rulerRow = 0

    /// Rows above the screen that a snapshot includes.
    static let overscan = 16

    public init(launch: Launch, columns: Int, rows: Int, palette: Palette, isDark: Bool, scrollback: Int, kept: Data? = nil, quietTime: Double = 3) throws {
        self.quietTime = quietTime
        self.columns = max(2, columns)
        self.rows = max(1, rows)
        self.palette = palette
        self.isDark = isDark
        _ = PictureDecoder.ready
        let notice: String?
        (pty, notice) = try Self.start(launch, columns: self.columns, rows: self.rows)
        func lasting(_ text: String) -> UnsafeMutableBufferPointer<UInt8> {
            let place = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: text.utf8.count)
            _ = place.initialize(from: text.utf8)
            return place
        }
        name = lasting([launch.environment["TERM_PROGRAM"] ?? "rashid", launch.environment["TERM_PROGRAM_VERSION"]].compactMap { $0 }.joined(separator: " "))
        terminfo = lasting(launch.environment["TERM"] ?? "xterm-256color")

        var terminal: GhosttyTerminal?
        var state: GhosttyRenderState?
        var encoder: GhosttyKeyEncoder?
        var event: GhosttyKeyEvent?
        var mouseEncoder: GhosttyMouseEncoder?
        var mouseEvent: GhosttyMouseEvent?
        terminal = kept.flatMap { Self.terminal(from: $0) }
        if terminal == nil { ghostty_terminal_new(nil, &terminal, UInt16(self.columns), UInt16(self.rows)) }
        guard let terminal,
              ghostty_render_state_new(nil, &state) == GHOSTTY_SUCCESS, let state,
              ghostty_render_state_row_iterator_new(nil, &rowIterator) == GHOSTTY_SUCCESS,
              ghostty_render_state_row_cells_new(nil, &rowCells) == GHOSTTY_SUCCESS,
              ghostty_render_state_image_iterator_new(nil, &pictureIterator) == GHOSTTY_SUCCESS,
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

        // Without the size of a cell it can't place a picture.
        ghostty_terminal_resize(terminal, UInt16(self.columns), UInt16(self.rows), UInt32(cellPixels.width), UInt32(cellPixels.height))
        configure(scrollback: scrollback)
        if let notice { ghostty_terminal_vt_write(terminal, notice, notice.utf8.count) }
        read()
    }

    /// Starts the program, or the one to fall back on, with a line that says
    /// why: without a shell nobody could mend the first one from here.
    private static func start(_ launch: Launch, columns: Int, rows: Int) throws -> (Pty, notice: String?) {
        do { return (try Pty(launch, columns: columns, rows: rows), nil) } catch let error as POSIXError {
            guard let other = launch.fallback, other != launch.program else { throw error }
            var second = launch
            second.use(shell: other)
            let reason = String(cString: strerror(error.code.rawValue))
            return (try Pty(second, columns: columns, rows: rows), "\(PlainText.line(launch.program)) could not start: \(reason). This is \(other).\r\n")
        }
    }

    deinit {
        pty.terminate()
        ghostty_mouse_event_free(mouseEvent)
        ghostty_mouse_encoder_free(mouseEncoder)
        ghostty_key_event_free(event)
        ghostty_key_encoder_free(encoder)
        ghostty_render_state_image_iterator_free(pictureIterator)
        ghostty_render_state_row_cells_free(rowCells)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(renderState)
        forgetCommands()
        forgetBookmarks()
        ghostty_tracked_grid_ref_free(ruler)
        ghostty_terminal_free(terminal)
        name.deallocate()
        terminfo.deallocate()
    }

    // MARK: Reading

    private func read() {
        pty.read { [weak self] bytes, count in
            guard let self else { return false }
            lock.withLock { take(bytes, count) }
            notify()
            packWhenQuiet()
            return true
        } ended: { [weak self] in
            self?.finish()
        }
    }

    private func finish() {
        guard !ended.exchange(true, ordering: .relaxed) else { return }
        DispatchQueue.main.async { self.delegate?.sessionDidEnd(self) }
    }

    /// Asks for a new snapshot, once until it is taken.
    func notify() {
        guard !updatePending.exchange(true, ordering: .acquiringAndReleasing) else { return }
        DispatchQueue.main.async { self.delegate?.sessionDidUpdate(self) }
    }

    /// Ends the program as closing its window would.
    public func terminate() { pty.terminate() }

    public var isRunning: Bool { !ended.load(ordering: .relaxed) }

    // MARK: The program

    /// The title the program set.
    public var title: String { lock.withLock { programTitle } }

    /// What is typed doesn't show: most likely a password.
    public var hidesInput: Bool { pty.hidesInput }

    /// A program other than the shell is running.
    public var isBusy: Bool { isRunning && pty.foreground != pty.process }

    public var programName: String {
        var name = [CChar](repeating: 0, count: 256)
        guard proc_name(pty.foreground, &name, UInt32(name.count)) > 0 else { return "" }
        return String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The folder the program in front is in.
    public var directory: String? {
        for pid in [pty.foreground, pty.process] {
            var info = proc_vnodepathinfo()
            let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { continue }
            let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if !path.isEmpty { return path }
        }
        return nil
    }
}
