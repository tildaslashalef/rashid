import Foundation
import GhosttyVt

extension TerminalSession {
    // MARK: Selection

    /// A cell, its row counted with the ones that are gone, so that it stays
    /// the same while the screen scrolls and old rows go.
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
        return Position(row: bar.firstRow + min(max(0, row), max(0, bar.length - 1)), column: column)
    }

    func reference(_ position: Position) -> GhosttyGridRef? {
        reference(row: position.row - countDropped(), column: position.column)
    }

    /// The same with a row as the library counts it.
    func reference(row: Int, column: Int = 0) -> GhosttyGridRef? {
        guard row >= 0 else { return nil }
        var reference = GhosttyGridRef()
        return ghostty_terminal_grid_ref(terminal, Self.point(row: row, column: min(column, columns - 1)), &reference) == GHOSTTY_SUCCESS ? reference : nil
    }

    private func wraps(row: Int) -> Bool {
        guard var reference = reference(row: row) else { return false }
        var raw: GhosttyRow = 0
        var wraps = false
        guard ghostty_grid_ref_row(&reference, &raw) == GHOSTTY_SUCCESS else { return false }
        ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &wraps)
        return wraps
    }

    public var hasSelection: Bool {
        lock.withLock {
            var selection = GhosttySelection()
            return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS
        }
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

    func clearSelectionLocked() {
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

    /// Some of the lines it holds, wrapped rows joined, and the row to go on
    /// from for the rest; nil when these are the last.
    func lines(from first: Int, rows count: Int) -> (lines: [TextSearch.Line], next: Int?) {
        let (text, wrapped, start, next): (String, [Bool], Int, Int?) = lock.withLock {
            let dropped = countDropped()
            var total = 0
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_TOTAL_ROWS, &total)
            let start = max(0, first - dropped)
            guard start < total else { return ("", [], first, nil) }
            var end = min(total, start + count) - 1
            // To the end of a line.
            while end + 1 < total, wraps(row: end) { end += 1 }
            guard let from = reference(row: start), let to = reference(row: end, column: columns - 1),
                  let text = text(GhosttySelection(start: from, end: to, rectangle: false), joinsRows: false) else { return ("", [], first, nil) }
            return (text, (start...end).map(wraps), start + dropped, end + 1 < total ? end + 1 + dropped : nil)
        }
        var lines: [TextSearch.Line] = []
        var isOpen = false
        for (row, part) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if isOpen { lines[lines.count - 1].text += part; lines[lines.count - 1].rows += 1 } else { lines.append(.init(row: start + row, rows: 1, text: String(part))) }
            isOpen = wrapped.indices.contains(row) && wrapped[row]
        }
        return (lines, next)
    }

    /// Finds a text in everything from a row on. What is before settled in
    /// the answer can't change any more, so the next search can go on there.
    public func matches(of search: TextSearch, from first: Int = 0) -> (matches: [TextSearch.Match], settled: Int, dropped: Int) {
        defer { packWhenQuiet() }
        var found: [TextSearch.Match] = []
        var next: Int? = first
        // A part at a time, so that nothing waits long for the lock.
        while let from = next, !Task.isCancelled {
            let part = lines(from: from, rows: 2000)
            found += search.matches(in: part.lines)
            next = part.next
        }
        return lock.withLock {
            let dropped = countDropped()
            var history = 0
            ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBACK_ROWS, &history)
            while history > 0, wraps(row: history - 1) { history -= 1 }
            return (found, dropped + history, dropped)
        }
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
                guard var reference = reference(row: row) else { continue }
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

    /// The selected text with its colours, as HTML.
    public func selectedHTML(foreground: RGB, background: RGB) -> String? {
        let raw: String? = lock.withLock {
            var selection = GhosttySelection()
            guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS else { return nil }
            return text(selection, as: GHOSTTY_FORMATTER_FORMAT_HTML)
        }
        return raw.map { ColoredText.html($0, foreground: foreground, background: background) }
    }

    func text(_ selection: GhosttySelection?, joinsRows: Bool = true, as format: GhosttyFormatterFormat = GHOSTTY_FORMATTER_FORMAT_PLAIN) -> String? {
        var formatter: GhosttyFormatter?
        guard ghostty_formatter_terminal_new(nil, &formatter, terminal) == GHOSTTY_SUCCESS, let formatter else { return nil }
        defer { ghostty_formatter_free(formatter) }
        var format = format
        var yes = true
        ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EMIT, &format)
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
}
