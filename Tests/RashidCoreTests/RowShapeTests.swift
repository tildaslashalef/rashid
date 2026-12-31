import CoreGraphics
import CoreText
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

    /// They were drawn small and thin, from another font than the letters.
    @Test(arguments: ["والسعر ٢٥٠", "قیمت ۱۲۳۴ تومان", "النسبة ٣٫٥ والمجموع ١٬٢٥٠"])
    func arabicDigitsLookLikeTheLetters(text: String) {
        let (row, shape) = shape(text)
        let names = Set(shape.glyphs.map { CTFontCopyPostScriptName($0.font) as String })
        #expect(names.count == 1, "\(names)")
        #expect(shape.glyphs.allSatisfy { CTFontGetSize($0.font) == fonts.size * fonts.choice.arabicScale })
        let gaps = (0..<row.textEnd).filter { row.cells[$0].isBlank }.map { shape.edges[$0].upperBound - shape.edges[$0].lowerBound }
        #expect(gaps.allSatisfy { abs($0 - fonts.gap) < 0.01 }, "\(gaps)")
        // A number is read from left to right.
        let digits = (0..<row.textEnd).filter { Script.isArabicDigit(row.cells[$0].scalar) }
        for (one, next) in zip(digits, digits.dropFirst()) where next == one + 1 {
            #expect(abs(shape.edges[one].upperBound - shape.edges[next].lowerBound) < 0.01)
        }
    }

    @Test func aNumberAloneIsSetToo() {
        let (_, shape) = shape("٢٥٠")
        #expect(shape.edges[0].lowerBound == 0 && shape.edges[1].lowerBound == shape.edges[0].upperBound)
        #expect(shape.glyphs.allSatisfy { CTFontGetSize($0.font) == fonts.size * fonts.choice.arabicScale })
    }

    /// Needs a font with signs of its own; says nothing on a Mac without it.
    @Test(.enabled(if: FontLibrary.fixedFamilies().contains("JetBrainsMono Nerd Font Mono"))) func signsOnlyOnTheGrid() {
        func glyphs(_ text: String, joins: Bool) -> [[CGGlyph]] {
            var choice = FontChoice()
            (choice.family, choice.joinsSymbols) = ("JetBrainsMono Nerd Font Mono", joins)
            let fonts = Fonts(choice, backingScale: 2)
            let row = ScreenRow(text, columns: 24)
            let order = LineOrder.order(Screen(columns: 24, rows: [row], selections: [nil]), direction: .automatic, arabicAtRight: false)[0]
            return RowShape(row: row, order: order, fonts: fonts).glyphs.map(\.glyphs)
        }
        let plain = glyphs("a != b", joins: false).flatMap(\.self)
        #expect(plain.count == 4)
        #expect(glyphs("a != b", joins: true).flatMap(\.self) != plain)
        // The sign is made for reading left to right.
        #expect(glyphs("عالم != 12", joins: true).contains([plain[2], plain[1]]))
        #expect(glyphs("عالم != 12", joins: false).contains([plain[2], plain[1]]))
        // It ends where running text starts, and nothing is drawn twice.
        #expect(glyphs("❯>=a مرحبا", joins: true).flatMap(\.self).count == glyphs("❯>=a مرحبا", joins: false).flatMap(\.self).count)
        #expect(glyphs("$ >=مرحبا", joins: true).flatMap(\.self).count == glyphs("$ >=مرحبا", joins: false).flatMap(\.self).count)
    }

    /// Whatever stands before an input with Arabic, each cell is drawn once.
    @Test(.enabled(if: FontLibrary.fixedFamilies().contains("JetBrainsMono Nerd Font Mono"))) func aSignStopsAtRunningText() {
        func count(joins: Bool) -> Int {
            var choice = FontChoice()
            (choice.family, choice.joinsSymbols) = ("JetBrainsMono Nerd Font Mono", joins)
            var order = RowOrder(columns: 24)
            order.flows = [.init(places: 1..<9, startsAtRight: false)]
            return RowShape(row: ScreenRow(">=a مرحبا", columns: 24), order: order, fonts: Fonts(choice, backingScale: 2)).glyphs.map(\.glyphs.count).reduce(0, +)
        }
        #expect(count(joins: true) == count(joins: false))
    }
}
