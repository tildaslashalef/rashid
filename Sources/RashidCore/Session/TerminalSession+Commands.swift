import Foundation
import GhosttyVt

/// A command that ran in the terminal, as far as is known.
public struct Command: Equatable, Sendable, Identifiable {
    public var id: Int
    /// What was typed.
    public var text: String
    public var start: Date
    /// Nil while it runs, and when the shell doesn't say when it ended.
    public var length: TimeInterval?
    public var exitCode: Int?
    public var isRunning = true

    /// Ending it with Control-C is not a failure.
    public var hasFailed: Bool { ![nil, 0, 130].contains(exitCode) }
}

/// A command and where it is. The places follow the text through scrolling
/// and wrapping.
struct CommandRecord {
    var command: Command
    var input: GhosttyTrackedGridRef
    var output: GhosttyTrackedGridRef?
    /// The first cell after its output.
    var end: GhosttyTrackedGridRef?
}

extension TerminalSession {
    private static let mostCommands = 500

    // MARK: Following the shell

    private static let commandMark = Array("\u{1B}]133;C;".utf8), commandURL = Array("cmdline_url=".utf8)
    /// What the library takes of a mark, and what is waited for here.
    private static let longestMark = 2000, longestCommand = 1 << 20

    /// Gives the terminal what the program printed. The library drops a mark
    /// of more than 2 KB, and with it the command. In Arabic that is a long
    /// sentence, as shells write each letter with six characters. So such a
    /// one is read here, and the library gets it without the command. Looked
    /// for only while there is an input, so that output is as fast as ever.
    /// The lock is held.
    func take(_ bytes: UnsafePointer<UInt8>, _ count: Int) {
        guard inputStart != nil || !heldMark.isEmpty else { ghostty_terminal_vt_write(terminal, bytes, count); return }
        let data = heldMark + UnsafeBufferPointer(start: bytes, count: count)
        heldMark = []
        func write(_ part: some Collection<UInt8>) {
            let part = Array(part)
            ghostty_terminal_vt_write(terminal, part, part.count)
        }
        guard let mark = data.firstRange(of: Self.commandMark) else {
            // The next piece may go on with one.
            let begun = (1..<Self.commandMark.count).last { data.suffix($0).elementsEqual(Self.commandMark.prefix($0)) && data.count >= $0 } ?? 0
            write(data.dropLast(begun))
            heldMark = Array(data.suffix(begun))
            return
        }
        let rest = data[mark.upperBound...]
        guard let end = rest.firstIndex(where: { $0 == 0x07 || $0 == 0x1B }) else {
            guard rest.count < Self.longestCommand else { write(data); return }
            write(data[..<mark.lowerBound])
            heldMark = Array(data[mark.lowerBound...])
            return
        }
        guard end - mark.lowerBound > Self.longestMark else { write(data); return }
        let parts = rest[..<end].split(separator: UInt8(ascii: ";"))
        longCommand = parts.first { $0.starts(with: Self.commandURL) }.flatMap { String(decoding: $0.dropFirst(Self.commandURL.count), as: UTF8.self).removingPercentEncoding }
        write(data[..<mark.lowerBound] + Self.commandMark.dropLast() + data[end...])
        longCommand = nil
    }

    /// Takes the marks around commands (OSC 133), of the shell or the
    /// session's own. The lock is held.
    func followCommand(_ event: GhosttyTerminalSemanticPrompt) {
        switch event.kind {
        case GHOSTTY_SEMANTIC_PROMPT_PROMPT_START: closeCommand(exitCode: nil, isKnown: false)
        case GHOSTTY_SEMANTIC_PROMPT_INPUT_START:
            closeCommand(exitCode: nil, isKnown: false)
            ghostty_tracked_grid_ref_free(inputStart)
            inputStart = trackCursor()
        case GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START:
            guard let input = inputStart else { return }
            inputStart = nil
            var text = longCommand ?? Self.string(event.command)
            longCommand = nil
            let output = trackCursor()
            if text.isEmpty { text = self.text(from: input, to: output) ?? "" }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                for reference in [input, output] { ghostty_tracked_grid_ref_free(reference) }
                return
            }
            commandCount += 1
            commands.append(CommandRecord(command: Command(id: commandCount, text: text, start: .now), input: input, output: output))
            if commands.count > Self.mostCommands { forget(commands.removeFirst()) }
        case GHOSTTY_SEMANTIC_PROMPT_COMMAND_END: closeCommand(exitCode: event.has_exit_code ? Int(event.exit_code) : nil, isKnown: true)
        default: break
        }
    }

    private func closeCommand(exitCode: Int?, isKnown: Bool) {
        guard let last = commands.indices.last, commands[last].command.isRunning else { return }
        commands[last].command.isRunning = false
        commands[last].command.exitCode = exitCode
        // The next prompt can come long after the end.
        if isKnown { commands[last].command.length = -commands[last].command.start.timeIntervalSinceNow }
        commands[last].end = trackCursor()
    }

    func forgetCommands() {
        commands.forEach(forget)
        commands = []
        ghostty_tracked_grid_ref_free(inputStart)
        inputStart = nil
    }

    private func forget(_ record: CommandRecord) {
        for reference in [record.input, record.output, record.end] { ghostty_tracked_grid_ref_free(reference) }
    }

    private func trackCursor() -> GhosttyTrackedGridRef? {
        var x: UInt16 = 0, y: UInt16 = 0
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x)
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_ACTIVE
        point.value.coordinate = GhosttyPointCoordinate(x: x, y: UInt32(y))
        var reference: GhosttyTrackedGridRef?
        return ghostty_terminal_grid_ref_track(terminal, point, &reference) == GHOSTTY_SUCCESS ? reference : nil
    }

    // MARK: Places

    /// Where a reference is now, counted as the library does.
    func place(_ reference: GhosttyTrackedGridRef?) -> (row: Int, column: Int)? {
        guard let reference else { return nil }
        var point = GhosttyPointCoordinate()
        guard ghostty_tracked_grid_ref_point(reference, GHOSTTY_POINT_TAG_SCREEN, &point) == GHOSTTY_SUCCESS else { return nil }
        return (Int(point.y), Int(point.x))
    }

    /// The text from one place up to, and without, another.
    private func text(from start: GhosttyTrackedGridRef?, to end: GhosttyTrackedGridRef?) -> String? {
        guard let first = place(start) else { return nil }
        var last: (row: Int, column: Int)
        if let end { guard let place = place(end) else { return nil }; last = place } else {
            var total = 0
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_TOTAL_ROWS, &total)
            last = (total, 0)
        }
        last = last.column > 0 ? (last.row, last.column - 1) : (last.row - 1, columns - 1)
        guard first <= last, let from = reference(row: first.row, column: first.column), let to = reference(row: last.row, column: last.column) else { return "" }
        return text(GhosttySelection(start: from, end: to, rectangle: false))
    }

    /// The commands from the newest to the oldest, with the row of each.
    /// Clearing the screen leaves old places among new text: a place that
    /// isn't above all the newer ones is not that command's any more.
    private func eachCommand(_ visit: (CommandRecord, Int) -> Bool) {
        var index = commands.count - 1, below = Int.max
        while index >= 0 {
            if let row = place(commands[index].input)?.row, row < below {
                below = row
                if !visit(commands[index], row) { return }
            } else {
                forget(commands.remove(at: index))
            }
            index -= 1
        }
    }

    /// Notes which commands are in view, and the one whose output goes on
    /// from above the first row of the view.
    func readCommands(offset: Int) {
        var active = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &active)
        screen.commands = [:]
        screen.commandAbove = nil
        screen.bookmarks = []
        guard active == GHOSTTY_TERMINAL_SCREEN_PRIMARY else { return }
        readBookmarks(offset: offset)
        eachCommand { record, row in
            if row >= offset {
                if isInput(record.input) { screen.commands[row - offset + screen.above] = record.command }
                return true
            }
            if place(record.end).map({ ($0.row, $0.column) > (offset, 0) }) ?? record.command.isRunning { screen.commandAbove = record.command }
            return false
        }
    }

    /// The line it was typed in is still there: a program can clear it.
    private func isInput(_ reference: GhosttyTrackedGridRef) -> Bool {
        var cellReference = GhosttyGridRef()
        var cell: GhosttyCell = 0
        var role = GHOSTTY_CELL_SEMANTIC_OUTPUT
        guard ghostty_tracked_grid_ref_snapshot(reference, &cellReference) == GHOSTTY_SUCCESS, ghostty_grid_ref_cell(&cellReference, &cell) == GHOSTTY_SUCCESS else { return false }
        ghostty_cell_get(cell, GHOSTTY_CELL_DATA_SEMANTIC_CONTENT, &role)
        return role == GHOSTTY_CELL_SEMANTIC_INPUT
    }

    // MARK: Using them

    /// The command whose prompt or output is at a row.
    public func command(at row: Int) -> Command? {
        lock.withLock {
            let row = row - countDropped()
            var found: CommandRecord?
            eachCommand { record, start in
                if start <= row { found = record }
                return start > row
            }
            guard let found else { return nil }
            guard let end = place(found.end) else { return found.command }
            return row < end.row || row == end.row && end.column > 0 || row == place(found.input)?.row ? found.command : nil
        }
    }

    public var lastCommand: Command? { lock.withLock { commands.last?.command } }
    public var lastFailure: Command? { lock.withLock { commands.last { $0.command.hasFailed }?.command } }

    public func output(of command: Command) -> String? {
        lock.withLock {
            commands.last { $0.command.id == command.id }.flatMap { text(from: $0.output, to: $0.end) }?.trimmingCharacters(in: .newlines)
        }
    }

    /// Shows a command at the top. False when it is gone.
    @discardableResult
    public func scroll(to command: Command) -> Bool {
        guard let row = lock.withLock({ commands.last { $0.command.id == command.id }.flatMap { place($0.input)?.row }.map { $0 + countDropped() } }) else { return false }
        scroll(to: .row(row - 1))
        return true
    }

    /// Types a command again, in place of what is typed there. It is never
    /// run from here: what a program prints can pass for a command, so the
    /// user sees it and presses Return. False when something else is running,
    /// or when a line of it would run by itself.
    public func typeAgain(_ text: String) -> Bool {
        guard isRunning, !isBusy, !text.unicodeScalars.contains(where: { $0.value == 0x1B }) else { return false }
        let waitsForReturn = lock.withLock { mode(2004) }
        guard waitsForReturn || !text.contains(where: \.isNewline) else { return false }
        // To the end of the line, and delete all of it.
        press(KeyPress(code: 14, modifiers: .control, plain: 0x65))
        press(KeyPress(code: 32, modifiers: .control, plain: 0x75))
        return paste(text) == .pasted
    }
}
