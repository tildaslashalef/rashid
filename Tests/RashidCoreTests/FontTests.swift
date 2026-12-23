import CoreGraphics
import Testing
@testable import RashidCore

@MainActor @Suite struct FontTests {
    @Test func theMacsFontsAreFound() {
        #expect(FontLibrary.fixedFamilies().contains("Menlo"))
        let arabic = FontLibrary.arabicFamilies()
        #expect(arabic.contains("Geeza Pro") && !arabic.contains("Menlo"))
        #expect(FontLibrary.styles(of: "").contains("Regular"))
        #expect(!FontLibrary.styles(of: "Menlo").contains { $0.contains("Italic") })
    }

    @Test func aChosenFontIsUsed() {
        var choice = FontChoice()
        choice.family = "Menlo"
        #expect(Fonts(choice, backingScale: 2).plain.familyName == "Menlo")
        // One that is gone gives way to the system's.
        choice.family = "No Such Font"
        #expect(Fonts(choice, backingScale: 2).cell == Fonts(FontChoice(), backingScale: 2).cell)
    }

    @Test func everyArabicFontSetsAWord() {
        let row = ScreenRow("مُحَمَّدٌ في مصر", columns: 40)
        let order = LineOrder.order(Screen(columns: 40, rows: [row], selections: [nil]), direction: .automatic)[0]
        for family in FontLibrary.arabicFamilies() {
            var choice = FontChoice()
            choice.arabicFamily = family
            let shape = RowShape(row: row, order: order, fonts: Fonts(choice, backingScale: 2))
            #expect(shape.edges[0].upperBound > shape.edges[row.textEnd - 1].lowerBound, "\(family)")
        }
    }
}
