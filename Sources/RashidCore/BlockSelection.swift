import CoreGraphics

/// A selection that is a rectangle on screen. What looks selected is what is
/// copied: in a line with Arabic these are other cells than the ones between
/// two columns of the grid, so each row is asked for the cells in the
/// rectangle, and their text is copied in the order it was written.
///
/// It keeps the rows it has seen, for the ones that scroll out of view.
public struct BlockSelection {
    private var anchor: (row: Int, x: CGFloat)
    private var head: (row: Int, x: CGFloat)
    private var seen: [Int: (row: ScreenRow, shape: RowShape)] = [:]

    /// Rows are counted as in TerminalSession.Position.
    public init(row: Int, x: CGFloat) {
        anchor = (row, x)
        head = anchor
    }

    public var rows: ClosedRange<Int> { min(anchor.row, head.row)...max(anchor.row, head.row) }

    public mutating func extend(toRow row: Int, x: CGFloat) { head = (row, x) }

    /// Notes what a row looks like now.
    public mutating func see(_ row: ScreenRow, shape: RowShape, at number: Int) {
        if rows.contains(number) { seen[number] = (row, shape) }
    }

    /// The cells whose middle is in the rectangle, in the order of the text.
    private func columns(_ shape: RowShape) -> [Int] {
        let left = min(anchor.x, head.x), right = max(anchor.x, head.x)
        return shape.edges.indices.filter {
            let middle = (shape.edges[$0].lowerBound + shape.edges[$0].upperBound) / 2
            return left <= middle && middle <= right
        }
    }

    public func spans(_ shape: RowShape, at number: Int) -> [ClosedRange<CGFloat>] {
        rows.contains(number) ? shape.spans(of: Set(columns(shape))) : []
    }

    public var text: String {
        rows.map { number in
            guard let (row, shape) = seen[number] else { return "" }
            var text = String.UnicodeScalarView()
            var last: Int?
            for column in columns(shape) where row.cells[column].width != .tail {
                let cell = row.cells[column]
                // Two pieces of the text that only meet on screen.
                if let last, column > last + 2 || column == last + 2 && row.cells[column - 1].width != .tail {
                    if cell.isBlank, text.last == " " { continue }
                    if !cell.isBlank, text.last != " " { text.append(" ") }
                }
                text.append(Unicode.Scalar(cell.scalar == 0 ? 0x20 : cell.scalar) ?? " ")
                text.append(contentsOf: cell.marks.compactMap(Unicode.Scalar.init))
                last = column
            }
            while text.last == " " { text.removeLast() }
            return String(text)
        }.joined(separator: "\n")
    }
}
