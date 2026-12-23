/// Moves the cursor the way it looks on screen.
///
/// Programs move their cursor through the text in the order it is stored.
/// In a line with Arabic that is not the order on screen, so an arrow key
/// may have to become the other one, or several of them.
public enum CursorMotion {
    public enum Side: Sendable { case left, right }

    /// How many characters forward (or back, when negative) the program's
    /// cursor has to go for it to move one place to a side. Nil when the key
    /// should reach the program as it is.
    public static func steps(_ side: Side, row: ScreenRow, order: RowOrder, column: Int) -> Int? {
        guard order.isReordered, let editing = order.editing, order.visual.indices.contains(column) else { return nil }
        let step = side == .left ? -1 : 1
        var place = order.visual[column] + step
        // Over the second half of a wide character.
        while order.logical.indices.contains(place), row.cells[order.logical[place]].width == .tail, order.logical[place] != column { place += step }
        if order.logical.indices.contains(place) {
            let target = order.logical[place]
            if editing.columns.contains(target) {
                let range = min(column, target)..<max(column, target)
                let count = range.count { row.cells[$0].width != .tail }
                return target > column ? count : -count
            }
        }
        // At the edge of the text on screen: on to where the text goes on,
        // or stay.
        if editing.isRightToLeft { return -step }
        return order.isRightToLeft(column) ? 0 : nil
    }

    /// The same for the cursor to go to a cell. Nil when that is not in the
    /// text the cursor is in. A cell after the text means its end.
    public static func steps(toRow row: Int, column: Int, on screen: Screen, orders: [RowOrder]) -> Int? {
        guard let cursor = screen.cursor, screen.rows.indices.contains(cursor.row), orders.indices.contains(cursor.row) else { return nil }
        let line = screen.line(around: cursor.row)
        guard line.contains(row) else { return nil }
        let cells = line.flatMap { screen.rows[$0].cells }
        let from = (cursor.row - line.lowerBound) * screen.columns + cursor.column
        var to = (row - line.lowerBound) * screen.columns + column
        // What the shell marked as typed; else what looks like an input.
        var first: Int, end: Int
        if let start = cells.firstIndex(where: { $0.role == .input && !$0.isBlank }) {
            first = min(start, from)
            end = (cells.lastIndex { $0.role == .input && !$0.isBlank } ?? start) + 1
        } else if let editing = orders[cursor.row].editing {
            let base = (cursor.row - line.lowerBound) * screen.columns
            (first, end) = (base + editing.columns.lowerBound, base + editing.columns.upperBound)
            end = (cells[first..<min(end, cells.count)].lastIndex { !$0.isBlank } ?? first - 1) + 1
        } else { return nil }
        guard to >= first else { return nil }
        to = min(to, max(end, from))
        guard from < cells.count || to < cells.count else { return nil }
        let count = cells[min(from, to)..<min(cells.count, max(from, to))].count { $0.width != .tail }
        return to > from ? count : -count
    }
}
