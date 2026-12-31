/// A colour as programs send it.
public struct RGB: Hashable, Sendable {
    public var r, g, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { (self.r, self.g, self.b) = (r, g, b) }
}

/// One cell of the grid.
public struct Cell: Equatable, Sendable {
    public struct Style: OptionSet, Hashable, Sendable {
        public let rawValue: UInt16
        public init(rawValue: UInt16) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1 << 0)
        public static let italic = Style(rawValue: 1 << 1)
        public static let faint = Style(rawValue: 1 << 2)
        public static let inverse = Style(rawValue: 1 << 4)
        public static let invisible = Style(rawValue: 1 << 5)
        public static let strikethrough = Style(rawValue: 1 << 6)
        public static let overline = Style(rawValue: 1 << 7)
    }

    public enum Width: UInt8, Sendable { case narrow, wide, tail }

    /// What a shell with prompt marks (OSC 133) says the cell is part of.
    public enum Role: UInt8, Sendable { case output, input, prompt }

    /// 0 in a cell nothing was ever written to.
    public var scalar: UInt32
    /// Combining marks on the scalar, such as tashkeel.
    public var marks: [UInt32]
    public var width: Width
    public var style: Style
    /// 0 none, 1 single, 2 double, 3 curly, 4 dotted, 5 dashed.
    public var underline: UInt8
    public var foreground: RGB?
    public var background: RGB?
    public var role: Role

    public init(scalar: UInt32 = 0, marks: [UInt32] = [], width: Width = .narrow, style: Style = [], underline: UInt8 = 0,
                foreground: RGB? = nil, background: RGB? = nil, role: Role = .output) {
        self.scalar = scalar
        self.marks = marks
        self.width = width
        self.style = style
        self.underline = underline
        self.foreground = foreground
        self.background = background
        self.role = role
    }

    public var isBlank: Bool { scalar == 0 || scalar == 0x20 }
}

public struct ScreenRow: Equatable, Sendable {
    public var cells: [Cell]
    /// The line goes on in the next row.
    public var wraps: Bool
    /// The row goes on from the one above.
    public var continues: Bool

    public init(cells: [Cell], wraps: Bool = false, continues: Bool = false) {
        self.cells = cells
        self.wraps = wraps
        self.continues = continues
    }

    /// One scalar per column, for tests and for plain rows.
    public init(_ text: String, columns: Int, wraps: Bool = false, continues: Bool = false) {
        var cells: [Cell] = []
        for scalar in text.unicodeScalars {
            // The joiners have no place of their own either.
            if scalar.properties.canonicalCombiningClass != .notReordered || (0x200C...0x200D).contains(scalar.value), !cells.isEmpty {
                cells[cells.count - 1].marks.append(scalar.value)
            } else {
                cells.append(Cell(scalar: scalar.value))
            }
        }
        cells += Array(repeating: Cell(), count: max(0, columns - cells.count))
        self.init(cells: cells, wraps: wraps, continues: continues)
    }

    /// The columns up to the last one with something in it.
    public var textEnd: Int { (cells.lastIndex { !$0.isBlank } ?? -1) + 1 }
}

public enum CursorShape: String, Sendable, CaseIterable { case block, bar, underline, hollow }

public struct Cursor: Equatable, Sendable {
    public var row: Int
    public var column: Int
    public var shape: CursorShape
    public var visible: Bool

    public init(row: Int, column: Int, shape: CursorShape = .block, visible: Bool = true) {
        self.row = row
        self.column = column
        self.shape = shape
        self.visible = visible
    }
}

/// The pointer a program asks for (OSC 22), in the library's order.
public enum PointerShape: Int, Sendable {
    case standard, contextMenu, help, link, progress, wait, cell, crosshair, text, verticalText, alias, copy, move, noDrop, notAllowed, grab, grabbing,
         allScroll, resizeColumn, resizeRow, resizeTop, resizeRight, resizeBottom, resizeLeft, resizeTopRight, resizeTopLeft, resizeBottomRight,
         resizeBottomLeft, resizeLeftRight, resizeUpDown, resizeRising, resizeFalling, zoomIn, zoomOut
}

/// Everything needed to draw a terminal once. It holds the rows on screen,
/// and a few above them so that a wrapped line scrolled half out of view
/// keeps its direction.
public struct Screen: Equatable, Sendable {
    public var columns: Int
    /// The rows above the screen that come first in rows.
    public var above: Int
    /// The number of the first of rows, counted as in Position.
    public var firstRow = 0
    public var rows: [ScreenRow]
    /// The selected columns of each row, both ends included.
    public var selections: [ClosedRange<Int>?]
    /// Its row counts from the first in rows.
    public var cursor: Cursor?
    public var pointer = PointerShape.text
    /// In the order to draw them.
    public var pictures: [ScreenPicture] = []
    /// The commands in view, by the row they were typed in.
    public var commands: [Int: Command] = [:]
    /// The command whose output goes on from above the first row in view.
    public var commandAbove: Command?
    /// The rows the user marked.
    public var bookmarks: Set<Int> = []
    /// When a picture that plays goes on.
    public var nextFrame: Duration?

    public init(columns: Int = 0, above: Int = 0, rows: [ScreenRow] = [], selections: [ClosedRange<Int>?] = [], cursor: Cursor? = nil) {
        self.columns = columns
        self.above = above
        self.rows = rows
        self.selections = selections
        self.cursor = cursor
    }
}

extension Screen {
    /// The rows of the line that a row is part of.
    public func line(around row: Int) -> ClosedRange<Int> {
        var first = row, last = row
        while first > 0, rows[first - 1].wraps { first -= 1 }
        while last + 1 < rows.count, rows[last].wraps { last += 1 }
        return first...last
    }

    /// The text of some rows, and the cell each character is in.
    public func characters(in lines: ClosedRange<Int>) -> (text: [Character], cells: [(row: Int, column: Int)]) {
        var text: [Character] = [], cells: [(row: Int, column: Int)] = []
        for row in lines {
            for (column, cell) in rows[row].cells.enumerated() where cell.width != .tail {
                var letter = String.UnicodeScalarView()
                letter.append(Unicode.Scalar(cell.scalar == 0 ? 0x20 : cell.scalar) ?? " ")
                letter.append(contentsOf: cell.marks.compactMap(Unicode.Scalar.init))
                text.append(String(letter).first ?? " ")
                cells.append((row, column))
            }
        }
        return (text, cells)
    }
}
