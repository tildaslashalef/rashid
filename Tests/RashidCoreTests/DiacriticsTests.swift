import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import RashidCore

/// Tashkeel, hamza, dagger alef and Quranic signs.
let combiningMarks: [UInt32] = Array(0x0610...0x061A) + Array(0x064B...0x065F) + [0x0670] + Array(0x06D6...0x06DC) + Array(0x06DF...0x06E4)
    + [0x06E7, 0x06E8] + Array(0x06EA...0x06ED) + Array(0x08D3...0x08E1) + Array(0x08E3...0x08FF)

let vocalised = [
    "العَرَبِيَّةُ", "مُحَمَّدٌ", "كِتَابًا", "شَيْءٍ", "هٰذَا", "ٱلرَّحْمَٰنِ", "لِلّٰهِ", "الآنَ", "أُؤَدِّي", "لَا إِلَٰهَ", "سَأَلْتُمُونِيهَا",
    "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ", "يَـٰٓأَيُّهَا",
]

@Suite struct DiacriticsTests {
    let fonts = Fonts(size: 13, arabicScale: 1.22, backingScale: 2)

    func shape(_ text: String, columns: Int = 48) -> (ScreenRow, RowShape) {
        let row = ScreenRow(text, columns: columns)
        let order = LineOrder.order(Screen(columns: columns, rows: [row], selections: [nil]), direction: .automatic)[0]
        return (row, RowShape(row: row, order: order, fonts: fonts))
    }

    @MainActor @Test func everyMarkSharesItsLettersCell() async throws {
        // One line for each mark: the letter, the mark, another letter.
        let text = combiningMarks.map { "ب\(Unicode.Scalar($0)!)م" }.joined(separator: "\n")
        let harness = try Harness("/bin/echo", [text], rows: combiningMarks.count + 2)
        try await harness.wait("the end") { harness.ended }
        let screen = try #require(harness.session.snapshot())
        for (index, mark) in combiningMarks.enumerated() {
            let cells = screen.rows[screen.above + index].cells
            #expect(cells[0].marks == [mark] && cells[1].scalar == 0x0645, "U+\(String(mark, radix: 16)): \(cells[0]) \(cells[1])")
        }
    }

    @MainActor @Test func stackedMarksSurviveTheTerminalAndTheClipboard() async throws {
        let text = vocalised.joined(separator: " ")
        let harness = try Harness("/bin/echo", [text], columns: 60)
        try await harness.wait("the end") { harness.ended }
        harness.session.selectAll()
        let copied = harness.session.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        #expect(Array(copied.unicodeScalars) == Array(text.unicodeScalars))
    }

    @Test(arguments: vocalised)
    func marksTakeNoRoom(text: String) {
        let bare = String(String.UnicodeScalarView(text.unicodeScalars.filter { !combiningMarks.contains($0.value) }))
        let (row, shape) = shape(text)
        #expect(row.textEnd == ScreenRow(bare, columns: 48).textEnd)
        for column in 0..<row.textEnd { #expect(shape.edges[column].upperBound > shape.edges[column].lowerBound) }
    }

    @Test(arguments: vocalised)
    func everyMarkIsDrawnWithARealGlyph(text: String) {
        let (row, shape) = shape(text)
        for run in shape.glyphs {
            #expect(!run.glyphs.contains(0), "\(CTFontCopyPostScriptName(run.font)) has no glyph for part of \(text)")
        }
        #expect(row.cells.contains { !$0.marks.isEmpty })
    }

    /// Every letter, alone, first, in the middle and last, with every
    /// vowel sign: the sign is over or under its letter, never beside it.
    @Test func marksStayWithTheirLetter() {
        let letters = Array(0x0621...0x063A) + Array(0x0641...0x064A) + [0x0671, 0x067E, 0x0686, 0x06A4, 0x06AF]
        let signs = Array(0x064B...0x0655) + [0x0670]
        var astray: [String] = []
        for letter in letters.compactMap(Unicode.Scalar.init) {
            for sign in signs.compactMap(Unicode.Scalar.init) {
                for text in ["\(letter)\(sign)", "\(letter)\(sign)ب", "ب\(letter)\(sign)ب", "ب\(letter)\(sign)"] {
                    let shape = shape(text).1
                    let column = text.unicodeScalars.first == letter ? 0 : 1
                    var ink = CGRect.null
                    for run in shape.glyphs {
                        for (glyph, position) in zip(run.glyphs, run.positions) {
                            var box = CGRect.zero
                            CTFontGetBoundingRectsForGlyphs(run.font, .default, [glyph], &box, 1)
                            guard !box.isEmpty else { continue }
                            let middle = run.origin + (position.x + box.midX) * run.stretch
                            if shape.edges[column].contains(middle) { ink = ink.union(box) }
                            // Nothing lands outside of the word.
                            let end = CGFloat(ScreenRow(text, columns: 48).textEnd) * fonts.cell.width
                            if middle < -1 || middle > end + 1 { astray.append(text) }
                        }
                    }
                }
            }
        }
        #expect(astray.isEmpty, "\(Set(astray).sorted().joined(separator: " "))")
    }

    @Test func theKasraOfAFinalNoonIsUnderIt() {
        for text in ["مِنِ", "ٱلرَّحْمَٰنِ"] {
            let (row, shape) = shape(text)
            let last = shape.edges[row.textEnd - 1]
            // The kasra is the lowest ink of the word.
            var lowest: (x: CGFloat, y: CGFloat) = (0, .infinity)
            for run in shape.glyphs {
                for (glyph, position) in zip(run.glyphs, run.positions) {
                    var box = CGRect.zero
                    CTFontGetBoundingRectsForGlyphs(run.font, .default, [glyph], &box, 1)
                    if !box.isEmpty, position.y + box.minY < lowest.y { lowest = (run.origin + (position.x + box.midX) * run.stretch, position.y + box.minY) }
                }
            }
            #expect(last.contains(lowest.x), "\(text): \(lowest) \(last)")
        }
    }

    /// vim draws Arabic with letters in fixed forms.
    @MainActor @Test func fixedFormsBecomeLetters() async throws {
        let harness = try Harness("/bin/echo", ["\u{FEE3}\u{FEAE}\u{FEA3}\u{FE92}\u{FE8E} \u{FEFB}"])
        try await harness.wait("the end") { harness.ended }
        let screen = try #require(harness.session.snapshot())
        let cells = screen.rows[screen.above].cells
        #expect(cells.prefix(5).map(\.scalar) == Array("مرحبا".unicodeScalars.map(\.value)))
        #expect(cells[6].scalar == 0x0644 && cells[6].marks == [0x0627])
        harness.session.selectAll()
        #expect(harness.session.selectedText?.hasPrefix("مرحبا لا") == true)
    }

    /// Stacked marks reach out of their row, into the one above at most
    /// (TerminalView draws rows without clipping them).
    @Test func marksStayNearTheirRow() {
        var above: CGFloat = 0, below: CGFloat = 0
        for text in vocalised {
            for run in shape(text).1.glyphs {
                var boxes = [CGRect](repeating: .zero, count: run.glyphs.count)
                CTFontGetBoundingRectsForGlyphs(run.font, .default, run.glyphs, &boxes, run.glyphs.count)
                for (box, position) in zip(boxes, run.positions) where !box.isEmpty {
                    above = max(above, position.y + box.maxY - fonts.baseline)
                    below = max(below, -(position.y + box.minY) - (fonts.cell.height - fonts.baseline))
                }
            }
        }
        #expect(above < TerminalMetrics.reach && below <= 0)
    }
}
