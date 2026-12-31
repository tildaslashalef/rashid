import Darwin
import Foundation

/// Prints files to the terminal this runs in. After each one it asks for the
/// cursor's place: the answer comes when everything before it has been read.
func printFiles(_ files: [String]) throws {
    let terminal = open("/dev/tty", O_RDWR)
    guard terminal >= 0 else { throw Failure("not in a terminal") }
    defer { close(terminal) }
    var saved = termios()
    tcgetattr(terminal, &saved)
    var raw = saved
    raw.c_lflag &= ~tcflag_t(ICANON | ECHO)
    tcsetattr(terminal, TCSAFLUSH, &raw)
    defer { tcsetattr(terminal, TCSAFLUSH, &saved) }

    func send(_ bytes: UnsafeRawBufferPointer) throws {
        var sent = 0
        while sent < bytes.count {
            let count = write(terminal, bytes.baseAddress! + sent, min(65536, bytes.count - sent))
            guard count > 0 else { throw Failure("the terminal is gone") }
            sent += count
        }
    }
    func waitForAnswer() throws {
        try Array("\u{1B}[6n".utf8).withUnsafeBytes(send)
        var byte: UInt8 = 0
        while byte != UInt8(ascii: "R") { guard read(terminal, &byte, 1) == 1 else { throw Failure("no answer from the terminal") } }
    }

    var results: [String] = []
    for file in files {
        let data = try Data(contentsOf: URL(filePath: file), options: .alwaysMapped)
        try waitForAnswer()
        let (_, time) = try timed {
            try data.withUnsafeBytes(send)
            try waitForAnswer()
        }
        // The next file starts with an empty history.
        try Array("\u{1B}[0m\u{1B}[3J\u{1B}[2J\u{1B}[H".utf8).withUnsafeBytes(send)
        results.append("window: read \((file as NSString).lastPathComponent)\t\(Double(data.count) / 1_048_576 / time * 1000)\tMB/s")
    }
    print(results.joined(separator: "\n"))
}

/// The middle of all the runs in a file of results, beside those of another
/// version when there is one.
func report(_ file: String, before: String?) throws {
    typealias Results = (names: [String], values: [String: [Double]], units: [String: String])
    func read(_ file: String) throws -> Results {
        var results: Results = ([], [:], [:])
        var group = ""
        for line in try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 3, let value = Double(parts[1]) else { continue }
            // An indented line belongs to the one above it.
            if !parts[0].hasPrefix(" ") { group = String(parts[0]) }
            let name = parts[0].hasPrefix(" ") ? group + "\t" + parts[0] : group
            if results.values[name] == nil { results.names.append(name) }
            results.values[name, default: []].append(value)
            results.units[name] = String(parts[2])
        }
        return results
    }
    func pad(_ text: String, _ width: Int) -> String { String(repeating: " ", count: max(0, width - text.count)) + text }
    func show(_ value: Double) -> String { String(format: value < 10 ? "%.2f" : "%.0f", value) }

    let now = try read(file), old = try before.map(read)
    for name in now.names {
        let values = now.values[name]!, unit = now.units[name]!, title = String(name.split(separator: "\t").last!)
        var line = title.padding(toLength: 34, withPad: " ", startingAt: 0) + pad(show(median(values)), 8) + " " + unit.padding(toLength: 5, withPad: " ", startingAt: 0)
        if let past = old?.values[name], median(past) > 0 {
            let change = median(values) / median(past) - 1
            line += "  before" + pad(show(median(past)), 8) + pad(String(format: "%+.0f%%", change * 100), 7)
            // Only a change that no run of the other version reached counts.
            let isApart = values.min()! > past.max()! || values.max()! < past.min()!
            if abs(change) > 0.1, isApart { line += (change > 0) == (unit == "MB/s") ? "  better" : "  WORSE" }
        } else if values.count > 1 {
            line += "  (\(show(values.min()!)) to \(show(values.max()!)))"
        }
        print(line)
    }
}
