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

    let process: pid_t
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

        var child: pid_t = 0
        var arguments = launch.arguments.map { strdup($0) } + [nil]
        var environment = launch.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { for pointer in arguments + environment { free(pointer) } }
        let descriptor = cpty_spawn(launch.program, &arguments, &environment, launch.directory, UInt16(columns), UInt16(rows), &child)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        process = child
        terminal = Mutex(Descriptor(descriptor))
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
    /// ends or take returns false.
    func read(_ take: @escaping @Sendable (UnsafePointer<UInt8>, Int) -> Bool, ended: @escaping @Sendable () -> Void) {
        guard let terminal = terminal.withLock({ $0 }) else { return }
        let end = end, process = process
        let thread = Thread {
            var buffer = [UInt8](repeating: 0, count: 1 << 16)
            reading: while true {
                let count = Darwin.read(terminal.number, &buffer, buffer.count)
                if count > 0 {
                    guard take(buffer, count) else { break }
                    continue
                }
                guard count < 0 else { break }
                switch errno {
                case EINTR: continue
                case EAGAIN: guard Self.wait(for: terminal, POLLIN, until: end) else { break reading }
                default: break reading
                }
            }
            ended()
            Self.reap(process)
        }
        thread.name = "rashid.pty.read"
        thread.stackSize = 1 << 21
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Writes in the order of the calls, without waiting for the program.
    func write(_ data: Data) {
        guard let terminal = terminal.withLock({ $0 }) else { return }
        let end = end
        writes.async {
            data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let count = Darwin.write(terminal.number, bytes.baseAddress! + offset, bytes.count - offset)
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
