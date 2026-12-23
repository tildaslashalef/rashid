import CoreGraphics
import Foundation
import Testing
@testable import RashidCore

@Suite struct RowShapeTests {
    let fonts = Fonts(size: 13, arabicScale: 1.22, backingScale: 2)

    func shape(_ text: String, columns: Int = 40, joinsNext: Bool = false) -> (ScreenRow, RowShape) {
        let row = ScreenRow(text, columns: columns)
        let order = LineOrder.order(Screen(columns: columns, rows: [row], selections: [nil]), direction: .automatic)[0]
        return (row, RowShape(row: row, order: order, fonts: fonts, joinsNext: joinsNext))
    }

    @Test func latinSitsOnTheGrid() {
        let (_, shape) = shape("ls -la")
        #expect(shape.glyphs.count == 1)
        #expect(shape.edges[3].lowerBound == 3 * fonts.cell.width)
    }

    @Test(arguments: ["مرحبا", "السلام", "لا إله", "ريالًا", "قهوة عربية", "كل"])
    func lettersFillTheirCellsWithoutGaps(text: String) {
        let (row, shape) = shape(text)
        let end = row.textEnd
        // Each letter ends where the next one starts, right to left.
        for column in 0..<(end - 1) {
            #expect(abs(shape.edges[column].lowerBound - shape.edges[column + 1].upperBound) < 0.01)
            #expect(shape.edges[column].upperBound > shape.edges[column].lowerBound)
        }
        #expect(shape.edges[0].upperBound == CGFloat(end) * fonts.cell.width)
        #expect(shape.edges[end - 1].lowerBound == 0)
    }

    @Test func aPointFindsTheLetterUnderIt() {
        let (_, shape) = shape("cat ملاحظات.md")
        for column in 0..<14 {
            let edge = shape.edges[column]
            #expect(shape.column(at: (edge.lowerBound + edge.upperBound) / 2, fonts: fonts) == column)
        }
    }

    @Test func wordsAreNotStretchedTooFar() {
        let (_, shape) = shape("ا اا ملاحظات المشكلة")
        #expect(shape.stretches.allSatisfy { $0 <= Fonts.widest })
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
