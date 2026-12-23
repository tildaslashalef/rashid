import AppKit
import Darwin
import RashidCore

struct Failure: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

extension Duration {
    var milliseconds: Double { self / .milliseconds(1) }
}

func timed<T>(_ work: () throws -> T) rethrows -> (T, Double) {
    let start = ContinuousClock.now
    let result = try work()
    return (result, start.duration(to: .now).milliseconds)
}

func median(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.sorted()[values.count / 2] }
/// What 99 of 100 are not above.
func slowest(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.sorted()[Int((Double(values.count) * 0.99).rounded(.up)) - 1] }

/// What the system counts as this process's memory, in MB.
func memory() -> Double {
    var info = rusage_info_v4()
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
    return Double(info.ri_phys_footprint) / 1_048_576
}

/// A session that runs `cat` on a file, without a window.
final class Reader: TerminalSessionDelegate {
    static let columns = 120, rows = 40
    static let palette = Palette(foreground: RGB(230, 230, 230), background: RGB(10, 12, 16), cursor: RGB(100, 210, 230), selection: RGB(100, 210, 230),
                                 selectionOpacity: 0.3, ansi: (0..<16).map { RGB(UInt8($0 * 16), UInt8(255 - $0 * 10), 80) }, minimumContrast: 4.5)
    let session: TerminalSession
    private var isOver = false
    private var isChanged = false

    init(_ file: URL, history: Int) throws {
        guard FileManager.default.isReadableFile(atPath: file.path) else { throw Failure("no \(file.path): run \"RashidBench data\" first") }
        let launch = TerminalSession.Launch(program: "/bin/cat", arguments: ["cat", file.path], environment: ["TERM": "xterm-256color"], directory: "/private/tmp")
        session = try TerminalSession(launch: launch, columns: Self.columns, rows: Self.rows, palette: Self.palette, isDark: true, scrollback: history, quietTime: 0.2)
        session.delegate = self
    }

    /// Until the whole file is read. `draw` runs as often as a screen shows.
    func finish(draw: (() -> Void)? = nil) {
        var last = ContinuousClock.now
        while !isOver {
            wait(0.001)
            guard let draw, isChanged, last.duration(to: .now) > .milliseconds(8) else { continue }
            (isChanged, last) = (false, .now)
            draw()
        }
    }

    func wait(_ seconds: Double) { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: seconds)) }

    func sessionDidUpdate(_ session: TerminalSession) { isChanged = true }
    func sessionDidChangeTitle(_ session: TerminalSession) {}
    func sessionDidRing(_ session: TerminalSession) {}
    func session(_ session: TerminalSession, didCopy text: String) {}
    func session(_ session: TerminalSession, didReport event: SessionEvent) {}
    func sessionDidEnd(_ session: TerminalSession) { isOver = true }
}

struct Measurements {
    var data: URL
    private let fonts = Fonts(FontChoice(), backingScale: 2)

    init(data: URL) { self.data = data }

    func run() throws {
        // Without a timer the run loop returns at once instead of waiting.
        let timer = Timer.scheduledTimer(withTimeInterval: 0.001, repeats: true) { _ in }
        defer { timer.invalidate() }
        // The first letters of each kind load their fonts, once in the life of
        // the app. That isn't what a frame costs.
        for file in ["arabic.txt", "full-screen.txt"] { _ = try draw(file) }
        for file in ["server.log", "server-color.log", "records.json", "one-line.json", "full-screen.txt"] { try reading(file) }
        try frames("arabic.txt")
        try frames("server.log")
        try history("server.log")
    }

    private func say(_ name: String, _ value: Double, _ unit: String) { print("\(name)\t\(value)\t\(unit)") }

    /// A flood of output while the screen is drawn as in the app.
    private func reading(_ name: String) throws {
        let megabytes = Double(try data.appending(path: name).resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) / 1_048_576
        let (frames, time) = try timed { try draw(name) }
        say("read \(name)", megabytes / time * 1000, "MB/s")
        say("  a frame meanwhile", median(frames), "ms")
        say("  slowest 1%", slowest(frames), "ms")
    }

    /// How long each frame took while a file was read.
    private func draw(_ name: String) throws -> [Double] {
        let canvas = Canvas(fonts)
        var frames: [Double] = []
        let reader = try Reader(data.appending(path: name), history: 10000)
        reader.finish {
            // Nothing while a program holds its screen back.
            let times = canvas.draw(reader.session)
            if times[3] > 0 { frames.append(times.reduce(0, +)) }
        }
        return frames
    }

    /// Every row is new, as when scrolling fast.
    private func frames(_ name: String) throws {
        let reader = try Reader(data.appending(path: name), history: 2000)
        reader.finish()
        let canvas = Canvas(fonts)
        var parts: [[Double]] = []
        for turn in 0..<120 {
            reader.session.scroll(lines: turn % 2 == 0 ? -Reader.rows : Reader.rows)
            let times = canvas.draw(reader.session)
            if turn >= 20 { parts.append(times) }
        }
        say("frame of \(name)", median(parts.map { $0.reduce(0, +) }), "ms")
        for (index, part) in ["snapshot", "order", "shape", "draw"].enumerated() { say("  \(part)", median(parts.map { $0[index] }), "ms") }
    }

    private func history(_ name: String) throws {
        let before = memory()
        let reader = try Reader(data.appending(path: name), history: 100_000)
        reader.finish()
        say("memory of 100,000 lines", memory() - before, "MB")
        // Packed once the program has been quiet for a while.
        reader.wait(3)
        say("  packed", memory() - before, "MB")
        guard let search = TextSearch("الإسكندرية") else { return }
        let (found, time) = timed { reader.session.matches(of: search).matches.count }
        guard found > 0 else { throw Failure("found nothing in the history") }
        say("find a word in them", time, "ms")
    }
}

/// Draws a session's screen into a picture in memory, as the view does.
final class Canvas {
    private let fonts: Fonts
    private let painter: RowPainter
    private let context: CGContext

    init(_ fonts: Fonts) {
        self.fonts = fonts
        painter = RowPainter(fonts: fonts, palette: Reader.palette)
        let width = Int(CGFloat(Reader.columns) * fonts.cell.width * 2), height = Int(CGFloat(Reader.rows) * fonts.cell.height * 2)
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 2, y: -2)
    }

    /// How long each step took, in milliseconds.
    func draw(_ session: TerminalSession) -> [Double] {
        let (snapshot, reading) = timed { session.snapshot() }
        guard let screen = snapshot else { return [reading, 0, 0, 0] }
        let (order, ordering) = timed { LineOrder.order(screen, direction: .automatic, arabicAtRight: true) }
        let (shapes, shaping) = timed { screen.rows.indices.map { RowShape(row: screen.rows[$0], order: order[$0], fonts: fonts) } }
        let (_, drawing) = timed {
            context.setFillColor(painter.color(Reader.palette.background))
            context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            let rows = screen.above..<min(screen.rows.count, screen.above + Reader.rows)
            for row in rows { painter.drawBackground(screen.rows[row], shape: shapes[row], top: top(row, screen), selection: nil, in: context) }
            for row in rows { painter.drawText(screen.rows[row], shape: shapes[row], top: top(row, screen), in: context) }
        }
        return [reading, ordering, shaping, drawing]
    }

    private func top(_ row: Int, _ screen: Screen) -> CGFloat { CGFloat(row - screen.above) * fonts.cell.height }
}
