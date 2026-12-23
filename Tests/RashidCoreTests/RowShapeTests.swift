import CoreGraphics
import Foundation
import Testing
@testable import RashidCore

@Suite struct RowShapeTests {
    let fonts = Fonts(FontChoice(), backingScale: 2)

    func shape(_ text: String, columns: Int = 40, joinsNext: Bool = false) -> (ScreenRow, RowShape) {
        let row = ScreenRow(text, columns: columns)
        let order = LineOrder.order(Screen(columns: columns, rows: [row], selections: [nil]), direction: .automatic)[0]
        return (row, RowShape(row: row, order: order, fonts: fonts, joinsNext: joinsNext))
    }

    /// Letters used to be widened or narrowed word by word.
    @Test func everyWordHasTheSameLetters() {
        let (row, shape) = shape("في مصر أطول الدول الأفريقية من حيث المساحة العالم سش", columns: 80)
        #expect(shape.glyphs.allSatisfy { $0.stretch == 1 })
        // And the gaps between them are even.
        let gaps = (0..<row.textEnd).filter { row.cells[$0].isBlank }.map { shape.edges[$0].upperBound - shape.edges[$0].lowerBound }
        #expect(gaps.count == 9 && gaps.allSatisfy { abs($0 - fonts.gap) < 0.01 })
    }

    @Test func aFullRowStaysInside() {
        // Wide letters, in as many columns as there are.
        let text = "سش ضص سش ضص سش ضص شسش"
        let (row, shape) = shape(text, columns: text.count)
        for column in 0..<row.textEnd { #expect(shape.edges[column].lowerBound >= -0.01 && shape.edges[column].upperBound <= CGFloat(text.count) * fonts.cell.width + 1) }
    }

    /// So that a background goes on to the end of the row.
    @Test func aFullRowOfNarrowLettersIsCoveredToItsEnd() {
        let (_, shape) = shape("العالم اليوم", columns: 12)
        #expect(shape.leftovers.count == 1)
        #expect(shape.leftovers.first?.range.lowerBound == shape.edges[0].upperBound)
        #expect(shape.leftovers.first?.range.upperBound == 12 * fonts.cell.width)
    }

    @Test func columnsStayOnTheGrid() {
        let (row, shape) = shape("1 │ قهوة عربية   │ 19.95")
        for column in row.cells.indices where [0x2502, 0x31, 0x39, 0x35].contains(row.cells[column].scalar) {
            #expect(shape.edges[column].lowerBound == CGFloat(column) * fonts.cell.width)
        }
    }

    @Test func atTheRightEdgeTextStartsThere() {
        let row = ScreenRow("مرحبا يا عالم", columns: 40)
        let order = LineOrder.order(Screen(columns: 40, rows: [row], selections: [nil]), direction: .automatic, arabicAtRight: true)[0]
        let shape = RowShape(row: row, order: order, fonts: fonts)
        #expect(shape.edges[0].upperBound == 40 * fonts.cell.width)
        #expect(shape.edges[12].lowerBound > 27 * fonts.cell.width)
    }

    @Test func latinSitsOnTheGrid() {
        let (_, shape) = shape("ls -la")
        #expect(shape.glyphs.count == 1)
        #expect(shape.edges[3].lowerBound == 3 * fonts.cell.width)
    }

    @Test(arguments: ["مرحبا", "السلام", "لا إله", "ريالًا", "قهوة عربية", "كل"])
    func lettersFollowEachOtherWithoutGaps(text: String) {
        let (row, shape) = shape(text)
        let end = row.textEnd
        // Each letter ends where the next one starts, right to left.
        for column in 0..<(end - 1) {
            #expect(abs(shape.edges[column].lowerBound - shape.edges[column + 1].upperBound) < 0.01)
            #expect(shape.edges[column].upperBound > shape.edges[column].lowerBound)
        }
        #expect(shape.edges[0].upperBound > shape.edges[end - 1].lowerBound)
        #expect(shape.edges[end - 1].lowerBound == 0)
    }

    @Test func aPointFindsTheLetterUnderIt() {
        let (_, shape) = shape("cat ملاحظات.md")
        for column in 0..<14 {
            let edge = shape.edges[column]
            #expect(shape.column(at: (edge.lowerBound + edge.upperBound) / 2, fonts: fonts) == column)
        }
    }

    @Test func aColourChangeInsideAWordKeepsItsJoins() {
        var row = ScreenRow("مرحبا", columns: 10)
        let order = LineOrder.order(Screen(columns: 10, rows: [row], selections: [nil]), direction: .automatic)[0]
        let plain = RowShape(row: row, order: order, fonts: fonts).glyphs.flatMap(\.glyphs)
        row.cells[2].foreground = RGB(255, 0, 0)
        let coloured = RowShape(row: row, order: order, fonts: fonts)
        #expect(coloured.glyphs.flatMap(\.glyphs) == plain)
        #expect(coloured.glyphs.count == 3)
    }

    @Test func aWordCutByAWrapStaysJoined() {
        let last = shape("سلم", columns: 3).1.glyphs.flatMap(\.glyphs)
        let joined = shape("سلم", columns: 3, joinsNext: true).1.glyphs.flatMap(\.glyphs)
        #expect(last != joined)
    }

    @Test func aSelectionInMixedTextIsInPieces() {
        let (_, shape) = shape("ab مرحبا cd")
        #expect(shape.spans(0...5).count == 2)
        #expect(shape.spans(3...7).count == 1)
    }
}
