import Foundation
import Testing
import UniformTypeIdentifiers
@testable import RashidCore

@Suite struct SearchTests {
    private func count(_ query: String, in text: String) -> Int {
        TextSearch(query)?.matches(in: [.init(row: 0, rows: 1, text: text)]).count ?? 0
    }

    @Test func arabicIsFoundHoweverItIsWritten() {
        #expect(count("العربية", in: "العَرَبِيَّةُ لُغَةٌ") == 1)
        #expect(count("العَرَبِيَّة", in: "العربيه") == 1)
        #expect(count("احمد", in: "أحمد وإحمد وآحمد") == 3)
        #expect(count("علي", in: "على") == 1)
        #expect(count("محمد", in: "محـــمد") == 1)
        #expect(count("كتب", in: "قرأ") == 0)
    }

    @Test func caseDoesNotMatter() {
        #expect(count("error", in: "Error: ERROR") == 2)
        #expect(count("cafe", in: "Café") == 1)
        #expect(TextSearch("ً") == nil && TextSearch("") == nil)
    }

    @Test func aMatchGoesOnInTheNextRow() {
        let rows = [ScreenRow("aa مرح", columns: 6, wraps: true), ScreenRow("با bb", columns: 6, continues: true)]
        let found = TextSearch("مَرحبا")!.columns(in: rows[...])
        #expect(found.count == 1)
        #expect(found[0].map(\.row) == [0, 1])
        #expect(found[0].map(\.columns) == [3...5, 0...1])
    }

    @Test func linesKnowTheirRow() {
        let search = TextSearch("x")!
        let found = search.matches(in: [.init(row: 2, rows: 1, text: "x x"), .init(row: 7, rows: 4, text: "aaaaaaax")])
        #expect(found == [.init(line: 2, occurrence: 0, row: 2), .init(line: 2, occurrence: 1, row: 2), .init(line: 7, occurrence: 0, row: 10)])
    }

    private func address(_ text: String, at word: String) -> String? {
        let characters = Array(text)
        let index = text.distance(from: text.startIndex, to: text.range(of: word)!.lowerBound)
        return Links.address(in: characters, at: index).map { String(characters[$0.range]) }
    }

    @Test func addressesEndWhereTheyShould() {
        #expect(address("see https://example.com/a?b=1.", at: "example") == "https://example.com/a?b=1")
        #expect(address("(https://en.wikipedia.org/wiki/Rosetta_(disambiguation))", at: "wiki") == "https://en.wikipedia.org/wiki/Rosetta_(disambiguation)")
        #expect(address("راجع https://ar.wikipedia.org/wiki/مصر، ثم", at: "wikipedia") == "https://ar.wikipedia.org/wiki/مصر")
        #expect(address("nothing here", at: "here") == nil)
        #expect(address("javascript:alert(1)", at: "alert") == nil)
        #expect(address("https://", at: "https") == nil)
    }

    @Test func pathsLoseTheirLineNumber() {
        func path(_ text: String, at word: String) -> String? {
            Links.path(in: Array(text), at: text.distance(from: text.startIndex, to: text.range(of: word)!.lowerBound))?.path
        }
        #expect(path("Sources/App.swift:12:5: error", at: "App") == "Sources/App.swift")
        #expect(path("in (README.md).", at: "README") == "README.md")
        #expect(path("مستندات/ملف.txt", at: "ملف") == "مستندات/ملف.txt")
    }

    @Test func otherArabicScriptsAndDigitsAreOne() {
        #expect(count("علی", in: "علي") == 1 && count("كتاب", in: "کتاب") == 1)
        #expect(count("250", in: "السعر ٢٥٠") == 1 && count("۲۵۰", in: "٢٥٠ 250") == 2)
    }

    @Test func onlyInertTextOpensInItsApp() {
        let inert = ["txt", "md", "swift", "json", "yaml", "csv", "log"], active = ["sh", "command", "html", "xhtml", "svg", "xml", "mobileconfig", "plist", "py"]
        for name in inert { #expect(UTType(filenameExtension: name).map(LinkSafety.isInert) == true, "\(name)") }
        for name in active { #expect(UTType(filenameExtension: name).map(LinkSafety.isInert) != true, "\(name)") }
    }

    @Test func aCacheForgetsWhatIsNotUsed() {
        var cache = BoundedCache<Int, Int>(limit: 10)
        for number in 0..<1000 {
            cache[number] = number
            #expect(cache[0] == 0)
        }
        #expect(cache.count <= 20 && cache[500] == nil && cache[999] == 999)
    }
}
