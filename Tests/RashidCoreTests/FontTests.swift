import AppKit
import CoreText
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

    /// The fonts that come with Rashid have the names it knows them by, the
    /// styles a terminal needs, and the Arabic one all of the letters.
    @Test func theFontsThatComeWithItAreWhole() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Support/fonts").standardizedFileURL
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "ttf" }
        let fonts = files.flatMap { CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor] ?? [] }.map { CTFontCreateWithFontDescriptor($0, 13, nil) }
        let styles = Dictionary(grouping: fonts) { CTFontCopyFamilyName($0) as String }.mapValues { Set($0.map { CTFontCopyName($0, kCTFontStyleNameKey)! as String }) }
        #expect(styles == [FontLibrary.bundledPair.terminal: ["Regular", "Italic", "Medium", "Medium Italic", "Bold", "Bold Italic"], FontLibrary.bundledPair.arabic: ["Regular", "Medium", "Bold"]])

        let latin = (0x21...0x7E).map { UniChar($0) } + Array("─│┌┐└┘├┤█▌░".utf16)
        let arabic = Array("ءآأؤإئابةتثجحخدذرزسشصضطظعغفقكلمنهوىيپچژگکیہے؟،؛٠١٢٣٤٥٦٧٨٩ًٌٍَُِّْٰ".utf16)
        for font in fonts {
            let isFixed = CTFontCopyFamilyName(font) as String == FontLibrary.bundledPair.terminal, letters = isFixed ? latin : arabic
            #expect(CTFontGetSymbolicTraits(font).contains(.traitMonoSpace) == isFixed)
            var glyphs = [CGGlyph](repeating: 0, count: letters.count)
            #expect(CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count), "\(CTFontCopyFullName(font)) \(zip(letters, glyphs).filter { $1 == 0 }.map { String(UnicodeScalar($0.0)!) })")
        }
    }

    /// The choice starts with them.
    @Test func theyComeFirst() {
        #expect(FontLibrary.bundledFirst(["Andale Mono", "IBM Plex Mono", "Menlo"]) == ["IBM Plex Mono", "Andale Mono", "Menlo"])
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
