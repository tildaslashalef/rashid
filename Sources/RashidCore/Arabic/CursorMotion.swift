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
}
