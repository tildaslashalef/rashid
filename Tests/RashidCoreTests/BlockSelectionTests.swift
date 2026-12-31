import AppKit
import Testing
@testable import RashidCore

@Suite struct BlockSelectionTests {
    private let fonts = Fonts(FontChoice(), backingScale: 2)

    private func block(_ lines: [String], columns: Int = 20, from: (Int, Int), to: (Int, Int)) -> String {
        let screen = Screen(columns: columns, rows: lines.map { ScreenRow($0, columns: columns) }, selections: lines.map { _ in nil })
        let orders = LineOrder.order(screen, direction: .automatic, arabicAtRight: false)
        let width = fonts.cell.width
        var block = BlockSelection(row: from.0, x: CGFloat(from.1) * width)
        block.extend(toRow: to.0, x: CGFloat(to.1) * width)
        for row in lines.indices { block.see(screen.rows[row], shape: RowShape(row: screen.rows[row], order: orders[row], fonts: fonts), at: row) }
        return block.text
    }

    @Test func aColumnOfATable() {
        #expect(block(["one   two   three", "four  five  six", "seven eight nine"], from: (0, 6), to: (2, 11)) == "two\nfive\neight")
        // Dragged the other way.
        #expect(block(["one   two   three", "four  five  six"], from: (1, 11), to: (0, 6)) == "two\nfive")
    }

    /// The left half of an Arabic line on screen is the end of its text.
    @Test func arabicIsTakenAsItIsSeen() {
        let line = "مرحبا يا عالم"
        let left = block([line], columns: 13, from: (0, 0), to: (0, 4)), right = block([line], columns: 13, from: (0, 9), to: (0, 13))
        #expect(!left.isEmpty && line.hasSuffix(left))
        #expect(!right.isEmpty && line.hasPrefix(right))
    }

    @Test func aClickGoesToItsLetter() {
        func steps(_ text: String, cursor: Int, to column: Int, columns: Int = 20) -> Int? {
            let row = ScreenRow(cells: ScreenRow(text, columns: columns).cells.enumerated().map { index, cell in
                var cell = cell
                cell.role = index < 2 ? .prompt : .input
                return cell
            })
            let screen = Screen(columns: columns, rows: [row], selections: [nil], cursor: Cursor(row: 0, column: cursor))
            return CursorMotion.steps(toRow: 0, column: column, on: screen, orders: LineOrder.order(screen, direction: .automatic, arabicAtRight: false))
        }
        #expect(steps("$ echo hello", cursor: 12, to: 7) == -5)
        #expect(steps("$ echo hello", cursor: 7, to: 18) == 5)
        #expect(steps("$ echo مرحبا", cursor: 12, to: 9) == -3)
        // The prompt is not a place for the cursor.
        #expect(steps("$ echo hello", cursor: 12, to: 0) == nil)
    }
}
