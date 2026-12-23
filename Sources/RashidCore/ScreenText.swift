import Foundation

/// The rows in view as plain text, in the order it is read, for assistive
/// technology: each row is a line, and every character knows its cell.
public struct ScreenText {
    public let text: NSString
    /// Without the line breaks.
    public let lines: [NSRange]
    /// Where the next letter typed goes.
    public let cursor: Int?
    /// The columns of the character each unit belongs to, by line.
    private let columns: [[ClosedRange<Int>]]
    private let firstRow: Int

    public init(_ screen: Screen) {
        var text = "", length = 0
        var lines: [NSRange] = [], columns: [[ClosedRange<Int>]] = [], cursor: Int?
        for row in screen.rows.indices.dropFirst(screen.above) {
            let cells = screen.rows[row].cells
            let isCursors = screen.cursor?.row == row
            // An empty place before the cursor was typed, or is the prompt's.
            let end = min(cells.count, max(screen.rows[row].textEnd, isCursors ? screen.cursor!.column : 0))
            var owners: [ClosedRange<Int>] = []
            for column in 0..<end where cells[column].width != .tail {
                if isCursors, column == screen.cursor!.column { cursor = length + owners.count }
                var piece = String.UnicodeScalarView()
                let isHidden = cells[column].scalar == 0 || cells[column].style.contains(.invisible)
                piece.append(isHidden ? " " : Unicode.Scalar(cells[column].scalar) ?? " ")
                if !isHidden { piece.append(contentsOf: cells[column].marks.compactMap(Unicode.Scalar.init)) }
                let string = String(piece)
                text += string
                owners += Array(repeating: column...column + (cells[column].width == .wide ? 1 : 0), count: string.utf16.count)
            }
            if isCursors, cursor == nil { cursor = length + owners.count }
            lines.append(NSRange(location: length, length: owners.count))
            columns.append(owners)
            text += "\n"
            length += owners.count + 1
        }
        self.text = text as NSString
        (self.lines, self.columns, self.cursor, firstRow) = (lines, columns, cursor, screen.above)
    }

    /// The part of a range that is there. Anything can be asked for.
    public func inside(_ range: NSRange) -> NSRange? {
        guard range.location >= 0, range.location <= text.length, range.length >= 0 else { return nil }
        return NSRange(location: range.location, length: min(range.length, text.length - range.location))
    }

    /// The line a character is in; its line break belongs to it.
    public func line(at index: Int) -> Int {
        max(0, (lines.firstIndex { $0.location > index } ?? lines.count) - 1)
    }

    /// The columns that a range of characters has in each row of the screen
    /// it is in.
    public func cells(of range: NSRange) -> [(row: Int, columns: ClosedRange<Int>)] {
        lines.indices.compactMap { line in
            guard let part = lines[line].intersection(range), part.length > 0 else { return nil }
            let owners = columns[line][part.location - lines[line].location..<part.upperBound - lines[line].location]
            return (firstRow + line, owners.first!.lowerBound...owners.last!.upperBound)
        }
    }

    /// The characters that some columns of a row hold.
    public func range(row: Int, columns wanted: ClosedRange<Int>) -> NSRange? {
        let line = row - firstRow
        guard lines.indices.contains(line), let first = columns[line].firstIndex(where: wanted.overlaps), let last = columns[line].lastIndex(where: wanted.overlaps) else { return nil }
        return NSRange(location: lines[line].location + first, length: last - first + 1)
    }
}
