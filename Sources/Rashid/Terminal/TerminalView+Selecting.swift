import AppKit
import RashidCore

/// Selecting with the keys: a place that moves through the text and, once
/// it is held, the text from there on.
struct KeySelection {
    var head: TerminalSession.Position
    var anchor: TerminalSession.Position?
    var granularity = TerminalSession.Granularity.cell
    /// Where Up and Down aim, through shorter lines.
    var x: CGFloat?
}

extension TerminalView {
    /// What Copy copies.
    var selectedText: String? { block?.text ?? session.selectedText }

    // MARK: A block

    /// Rows are counted from the first in the snapshot.
    private func number(_ row: Int) -> Int { screen.firstRow + row }

    func startBlock(at point: CGPoint) {
        session.clearSelection()
        block = BlockSelection(row: number(cell(at: point).row + screen.above), x: point.x - Self.inset.left)
        seeBlock()
    }

    func extendBlock(to point: CGPoint) {
        block?.extend(toRow: number(cell(at: point).row + screen.above), x: point.x - Self.inset.left)
        seeBlock()
    }

    /// Shows the block what its rows look like, while they are in view.
    func seeBlock() {
        guard block != nil else { return }
        for row in screen.rows.indices where row >= screen.above { block?.see(screen.rows[row], shape: shape(row), at: number(row)) }
        needsDisplay = true
    }

    func drawBlock(_ row: Int, _ context: CGContext) {
        guard let block else { return }
        context.setFillColor(painter.color(palette.selection, opacity: palette.selectionOpacity))
        for span in block.spans(shape(row), at: number(row)) {
            context.fill(CGRect(x: span.lowerBound, y: rect(ofRow: row).minY, width: span.upperBound - span.lowerBound, height: fonts.cell.height))
        }
    }

    // MARK: A click in the input

    /// Takes the program's cursor to a point, with the arrow keys it knows.
    func moveCursor(to point: CGPoint) {
        let at = cell(at: point)
        guard let steps = CursorMotion.steps(toRow: at.row + screen.above, column: at.column, on: screen, orders: orders) else { NSSound.beep(); return }
        for _ in 0..<abs(steps) { session.press(KeyPress(code: steps < 0 ? KeyCode.left : KeyCode.right)) }
    }

    // MARK: With the keys

    @objc func selectWithKeys(_ sender: Any?) {
        guard keySelection == nil else { stopKeySelection(); return }
        block = nil
        session.clearSelection()
        let row = screen.cursor.map(\.row) ?? screen.rows.count - 1
        guard screen.rows.indices.contains(row), row >= screen.above else { return }
        keySelection = KeySelection(head: .init(row: number(row), column: min(screen.cursor?.column ?? 0, screen.columns - 1)))
    }

    func stopKeySelection() {
        guard keySelection != nil else { return }
        keySelection = nil
        session.clearSelection()
    }

    func drawKeySelection(_ row: Int, _ context: CGContext) {
        guard let head = keySelection?.head, head.row == number(row), let edge = shape(row).edges.indices.contains(head.column) ? shape(row).edges[head.column] : nil else { return }
        let box = CGRect(x: edge.lowerBound, y: rect(ofRow: row).minY, width: max(edge.upperBound - edge.lowerBound, 3), height: fonts.cell.height)
        context.setStrokeColor(painter.color(palette.cursor))
        context.setLineWidth(1.5)
        context.addPath(CGPath(roundedRect: box.insetBy(dx: -0.5, dy: 1), cornerWidth: 2, cornerHeight: 2, transform: nil))
        context.strokePath()
    }

    /// A key while selecting. The letters are the ones of vi, by their place
    /// on the keyboard, so that they work on an Arabic one.
    func select(with key: KeyPress) {
        guard var selection = keySelection else { return }
        let shift = key.modifiers.contains(.shift), page = max(1, screen.rows.count - screen.above - 2)
        let byWord = key.modifiers.contains(.option), toEdge = key.modifiers.contains(.command)
        let isControl = key.modifiers.contains(.control)
        let isArrow = [KeyCode.left, KeyCode.right, KeyCode.up, KeyCode.down].contains(key.code)
        // Shift with an arrow selects at once, as everywhere on the Mac.
        if isArrow, shift, selection.anchor == nil { selection.anchor = selection.head }
        let letter = isArrow || !key.modifiers.isDisjoint(with: [.command, .option]) ? nil : KeyCode.latin(key.code)
        var keepsX = false
        switch (key.code, letter) {
        case (KeyCode.escape, _), (_, "q"): stopKeySelection(); return
        case (KeyCode.enter, _), (_, "y"): copy(nil); stopKeySelection(); return
        case (_, "v"), (_, " "):
            let granularity: TerminalSession.Granularity = shift && letter == "v" ? .line : .cell
            selection.anchor = selection.anchor == nil || selection.granularity != granularity ? selection.anchor ?? selection.head : nil
            selection.granularity = granularity
        case (KeyCode.left, _) where toEdge: selection.head = edge(of: selection.head, isRight: false)
        case (KeyCode.right, _) where toEdge: selection.head = edge(of: selection.head, isRight: true)
        case (KeyCode.left, _) where byWord: selection.head = word(from: selection.head, toRight: false)
        case (KeyCode.right, _) where byWord: selection.head = word(from: selection.head, toRight: true)
        case (KeyCode.left, _), (_, "h"): selection.head = beside(selection.head, step: -1)
        case (KeyCode.right, _), (_, "l"): selection.head = beside(selection.head, step: 1)
        case (KeyCode.up, _), (_, "k"): move(&selection, rows: -1); keepsX = true
        case (KeyCode.down, _), (_, "j"): move(&selection, rows: 1); keepsX = true
        case (116, _): move(&selection, rows: -page); keepsX = true
        case (121, _): move(&selection, rows: page); keepsX = true
        case (_, "b") where isControl, (_, "u") where isControl: move(&selection, rows: -page); keepsX = true
        case (_, "f") where isControl, (_, "d") where isControl: move(&selection, rows: page); keepsX = true
        case (_, "w"), (_, "e"): selection.head = word(from: selection.head, isForward: true)
        case (_, "b"): selection.head = word(from: selection.head, isForward: false)
        case (_, "0"): selection.head.column = 0
        case (_, "4") where shift: if let end = row(of: selection.head)?.textEnd { selection.head.column = max(0, end - 1) }
        case (_, "g"): move(&selection, rows: shift ? Int.max / 2 : -Int.max / 2); keepsX = true
        case (115, _): move(&selection, rows: -Int.max / 2); keepsX = true
        case (119, _): move(&selection, rows: Int.max / 2); keepsX = true
        default: return
        }
        if !keepsX { selection.x = nil }
        keySelection = selection
        if let anchor = selection.anchor { session.select(from: anchor, to: selection.head, by: selection.granularity) } else { session.clearSelection() }
    }

    private func row(of position: TerminalSession.Position) -> ScreenRow? {
        let row = position.row - screen.firstRow
        return screen.rows.indices.contains(row) ? screen.rows[row] : nil
    }

    /// The next letter on that side of the screen, whatever the direction.
    private func beside(_ position: TerminalSession.Position, step: Int) -> TerminalSession.Position {
        let index = position.row - screen.firstRow
        guard screen.rows.indices.contains(index), orders[index].visual.indices.contains(position.column) else { return position }
        let order = orders[index]
        var place = order.visual[position.column] + step
        while order.logical.indices.contains(place), screen.rows[index].cells[order.logical[place]].width == .tail { place += step }
        guard order.logical.indices.contains(place) else { return position }
        return .init(row: position.row, column: order.logical[place])
    }

    private func edge(of position: TerminalSession.Position, isRight: Bool) -> TerminalSession.Position {
        let index = position.row - screen.firstRow
        guard screen.rows.indices.contains(index), screen.rows[index].textEnd > 0 else { return position }
        let columns = 0..<screen.rows[index].textEnd, visual = orders[index].visual
        let column = isRight ? columns.max { visual[$0] < visual[$1] } : columns.min { visual[$0] < visual[$1] }
        return .init(row: position.row, column: column ?? position.column)
    }

    private func word(from position: TerminalSession.Position, toRight: Bool) -> TerminalSession.Position {
        let index = position.row - screen.firstRow
        guard orders.indices.contains(index) else { return position }
        return word(from: position, isForward: toRight != orders[index].isRightToLeft(position.column))
    }

    /// The start of the next word in the text, or of this one or the last.
    private func word(from position: TerminalSession.Position, isForward: Bool) -> TerminalSession.Position {
        var index = position.row - screen.firstRow
        guard screen.rows.indices.contains(index) else { return position }
        func isStart(_ row: ScreenRow, _ column: Int) -> Bool { !row.cells[column].isBlank && (column == 0 ? !row.continues : row.cells[column - 1].isBlank) }
        var column = position.column + (isForward ? 1 : -1)
        while screen.rows.indices.contains(index) {
            let row = screen.rows[index]
            let places = isForward ? Array(stride(from: column, to: row.cells.count, by: 1)) : Array(stride(from: min(column, row.cells.count - 1), through: 0, by: -1))
            if let found = places.first(where: { isStart(row, $0) }) {
                var selection = KeySelection(head: position)
                move(&selection, rows: screen.firstRow + index - position.row)
                return .init(row: selection.head.row, column: found)
            }
            index += isForward ? 1 : -1
            column = isForward ? 0 : Int.max
        }
        return position
    }

    /// Up or down on screen, which scrolls along.
    private func move(_ selection: inout KeySelection, rows: Int) {
        let bar = session.scrollbar
        let firstOfAll = bar.firstRow - bar.offset
        let target = min(max(firstOfAll, selection.head.row + rows), firstOfAll + bar.total - 1)
        let index = selection.head.row - screen.firstRow
        if selection.x == nil, shapes.indices.contains(index), shape(index).edges.indices.contains(selection.head.column) {
            let edge = shape(index).edges[selection.head.column]
            selection.x = (edge.lowerBound + edge.upperBound) / 2
        }
        if target < bar.firstRow { session.scroll(to: .row(target)); refresh() }
        if target >= bar.firstRow + bar.length { session.scroll(to: .row(target - bar.length + 1)); refresh() }
        selection.head.row = target
        let shown = target - screen.firstRow
        if screen.rows.indices.contains(shown), let x = selection.x { selection.head.column = shape(shown).column(at: x, fonts: fonts) }
    }
}
