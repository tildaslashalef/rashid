import Foundation
import Testing
@testable import RashidCore

/// Persian, Urdu and Hebrew. What is written for Arabic holds for them, and
/// these are the places where they differ.
@Suite struct LanguageTests {
    @Test(arguments: [
        // The joiner that keeps letters apart belongs to the letter before it.
        ("این پرونده را در cart.ts ویرایش کنم", "‹کنم ویرایش ›cart.ts‹ در را پرونده این›"),
        ("یہ فائل src/tax.ts میں محفوظ ہے", "‹ہے محفوظ میں ›src/tax.ts‹ فائل یہ›"),
        ("הקובץ cart.ts נשמר בהצלחה", "‹בהצלחה נשמר ›cart.ts‹ הקובץ›"),
        ("error: הקובץ config.json לא נמצא", "error: ‹נמצא לא ›config.json‹ הקובץ›"),
        ("fix: قیمت را اصلاح کن", "fix: ‹کن اصلاح را قیمت›"),
    ])
    func sentencesAreReadWhole(text: String, expected: String) { #expect(read(text) == expected) }

    /// Persian digits count from left to right, with their own separators,
    /// and a date is one number.
    @Test(arguments: ["۱۲۳٬۴۵۶", "۲٫۵", "۱۴۰۳/۰۵/۱۲"])
    func numbersStayWhole(number: String) {
        #expect(read("قیمت " + number + " ریال").contains(number))
    }

    @Test func theInvisibleJoinerKeepsLettersApart() {
        let fonts = Fonts(FontChoice(), backingScale: 2)
        func width(_ text: String) -> CGFloat {
            let row = ScreenRow(text, columns: 20)
            let order = LineOrder.order(Screen(columns: 20, rows: [row], selections: [nil]), direction: .automatic, arabicAtRight: false)[0]
            let shape = RowShape(row: row, order: order, fonts: fonts)
            return shape.edges[0].upperBound - shape.edges[row.textEnd - 1].lowerBound
        }
        #expect(ScreenRow("می\u{200C}خواهم", columns: 20).textEnd == ScreenRow("میخواهم", columns: 20).textEnd)
        #expect(width("می\u{200C}خواهم") != width("میخواهم"))
    }

    @Test(arguments: [("می\u{200C}خواهم", "میخواهم"), ("کتاب", "كتاب"), ("שָׁלוֹם", "שלום"), ("۱۴۰۳", "1403"), ("یہ", "يه")])
    func searchKnowsTheirLetters(written: String, asked: String) {
        #expect(Folding.fold(written) == Folding.fold(asked))
    }
}
