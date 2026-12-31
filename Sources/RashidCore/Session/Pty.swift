import CPty
import Darwin
import Foundation
import Synchronization

/// A program in a pseudo-terminal of its own: what it prints, what is typed
/// into it, and its end.
final class Pty: Sendable {
    /// A file, closed when the last one using it is done. Its number then
    /// can't come to mean another file while a thread still writes to it.
    private final class Descriptor: Sendable {
        let number: Int32
        init(_ number: Int32) { self.number = number }
        deinit { close(number) }
    }

    /// Who takes what the program prints, and what came before there was one.
    private final class Listener: Sendable {
        struct State {
            var take: (@Sendable (UnsafePointer<UInt8>, Int) -> Bool)?
            var ended: (@Sendable () -> Void)?
            var early: [UInt8] = []
            var isOver = false
        }
        let state = Mutex(State())
    }

    let process: pid_t
    private let listener = Listener()
    /// Nil once it is closed.
    private let terminal: Mutex<Descriptor?>
    /// A pipe that closes at the end, to wake the threads that wait.
    private let end: Descriptor
    private let ender: Mutex<Descriptor?>
    private let writes = DispatchQueue(label: "rashid.pty.write")

    init(_ launch: TerminalSession.Launch, columns: Int, rows: Int) throws {
        var pipe: [Int32] = [-1, -1]
        guard Darwin.pipe(&pipe) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        for descriptor in pipe { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }
        end = Descriptor(pipe[0])
        ender = Mutex(Descriptor(pipe[1]))

        var child: pid_t = 0, control: Int32 = -1
        var arguments = launch.arguments.map { strdup($0) } + [nil]
        var environment = launch.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for pointer in arguments + environment { free(pointer) } }
        let descriptor = cpty_spawn(launch.program, &arguments, &environment, launch.directory, UInt16(columns), UInt16(rows), &child, &control)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        process = child
        let terminal = Descriptor(descriptor)
        self.terminal = Mutex(terminal)
        // The program starts once somebody reads: when one ends before that,
        // macOS now and then throws away what it printed.
        startReading(terminal)
        let reason = cpty_run(control)
        if reason != 0 { throw POSIXError(.init(rawValue: reason) ?? .EIO) }
    }

    deinit { terminate() }

    /// Ends the program as closing its window would. One that carries on
    /// without a terminal is let go, and the terminal closes all the same.
    func terminate() {
        guard terminal.withLock({ $0.take() }) != nil else { return }
        kill(process, SIGHUP)
        ender.withLock { $0 = nil }
    }

    /// Hands over what the program prints, on a thread of its own, until it
    /// ends or take returns false. What it printed already comes at once.
    func read(_ take: @escaping @Sendable (UnsafePointer<UInt8>, Int) -> Bool, ended: @escaping @Sendable () -> Void) {
        let isOver = listener.state.withLock { state in
            if !state.early.isEmpty { _ = take(state.early, state.early.count) }
            state.early = []
            (state.take, state.ended) = (take, ended)
            return state.isOver
        }
        if isOver { ended() }
    }

    private func startReading(_ terminal: Descriptor) {
        let end = end, process = process, listener = listener, isReading = DispatchSemaphore(value: 0)
        let thread = Thread {
            isReading.signal()
            var buffer = [UInt8](repeating: 0, count: 1 << 16)
            reading: while true {
                let count = Darwin.read(terminal.number, &buffer, buffer.count)
                if count > 0 {
                    let take = listener.state.withLock { state in
                        if state.take == nil { state.early.append(contentsOf: buffer[..<count]) }
                        return state.take
                    }
                    guard take?(buffer, count) ?? true else { break }
                    continue
                }
                guard count < 0 else { break }
                switch errno {
                case EINTR: continue
                case EAGAIN: guard Self.wait(for: terminal, POLLIN, until: end) else { break reading }
                default: break reading
                }
            }
            let ended = listener.state.withLock { state in
                state.isOver = true
                return state.ended
            }
            ended?()
            Self.reap(process)
        }
        thread.name = "rashid.pty.read"
        thread.stackSize = 1 << 21
        thread.qualityOfService = .userInteractive
        thread.start()
        isReading.wait()
    }

    /// What macOS holds for a program that doesn't read (TTYHOG, less two).
    private static let longestInput = 1022

    /// Writes in the order of the calls, without waiting for the program. A
    /// long text goes in parts, each of whole letters: fish drops a letter when
    /// the rest of it comes a moment later.
    func write(_ data: Data) {
        guard let terminal = terminal.withLock({ $0 }) else { return }
        let end = end
        writes.async {
            data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let room = Self.longestInput - Int(cpty_unread(terminal.number))
                    let part = Self.wholeLetters(bytes[offset...], within: room)
                    if part == 0 {
                        // There may be room, but not for the next letter.
                        guard Self.wait(for: terminal, POLLOUT, until: end), !Self.pause(until: end) else { return }
                        continue
                    }
                    let count = Darwin.write(terminal.number, bytes.baseAddress! + offset, part)
                    if count >= 0 { offset += count; continue }
                    switch errno {
                    case EINTR: continue
                    case EAGAIN: guard Self.wait(for: terminal, POLLOUT, until: end) else { return }
                    default: return
                    }
                }
            }
        }
    }

    /// How many of the bytes fit without cutting a letter of UTF-8 in two.
    static func wholeLetters(_ bytes: Slice<UnsafeRawBufferPointer>, within room: Int) -> Int {
        guard bytes.count > room else { return bytes.count }
        guard room > 0 else { return 0 }
        func goesOn(_ count: Int) -> Bool { bytes[bytes.startIndex + count] & 0xC0 == 0x80 }
        // What isn't UTF-8 has no letters to keep whole.
        return (0...min(3, room)).lazy.map { room - $0 }.first { !goesOn($0) } ?? room
    }

    func resize(columns: Int, rows: Int, width: Int, height: Int) {
        guard let terminal = terminal.withLock({ $0 }) else { return }
        _ = cpty_resize(terminal.number, UInt16(columns), UInt16(rows), UInt16(clamping: width), UInt16(clamping: height))
    }

    /// The process that is reading what is typed.
    var foreground: pid_t {
        guard let terminal = terminal.withLock({ $0 }) else { return process }
        let group = tcgetpgrp(terminal.number)
        return group > 0 ? group : process
    }

    /// The program reads a line without showing it, as for a password.
    var hidesInput: Bool {
        guard let terminal = terminal.withLock({ $0 }) else { return false }
        var settings = termios()
        guard tcgetattr(terminal.number, &settings) == 0 else { return false }
        return settings.c_lflag & tcflag_t(ECHO) == 0 && settings.c_lflag & tcflag_t(ICANON) != 0
    }

    /// False when the end came first.
    private static func wait(for terminal: Descriptor, _ event: Int32, until end: Descriptor) -> Bool {
        var both = [pollfd(fd: terminal.number, events: Int16(event), revents: 0), pollfd(fd: end.number, events: Int16(POLLIN), revents: 0)]
        while poll(&both, 2, -1) < 0 { guard errno == EINTR || errno == EAGAIN else { return false } }
        return both[1].revents == 0
    }

    /// A moment for the program to read on. True when the end came.
    private static func pause(until end: Descriptor) -> Bool {
        var end = pollfd(fd: end.number, events: Int16(POLLIN), revents: 0)
        return poll(&end, 1, 1) > 0
    }

    /// Takes note of the program's end, now or when it comes, so that it
    /// doesn't stay behind as a zombie.
    private static func reap(_ process: pid_t) {
        var status: Int32 = 0
        guard waitpid(process, &status, WNOHANG) == 0 else { return }
        let source = DispatchSource.makeProcessSource(identifier: process, eventMask: .exit, queue: .global(qos: .utility))
        source.setEventHandler {
            var status: Int32 = 0
            waitpid(process, &status, 0)
            source.cancel()
        }
        source.activate()
        // It may have ended just before the source began to watch.
        if waitpid(process, &status, WNOHANG) != 0 { source.cancel() }
    }
}
