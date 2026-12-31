import Foundation
import Testing
@testable import RashidCore

@Suite struct PageTests {
    private func kinds(_ text: String) -> [String] {
        Page(text).parts.map { part in
            switch part.kind {
            case .paragraph: "p\(part.level) \(part.text)"
            case .item(let marker): "i\(part.level) \(marker) \(part.text)"
            case .fixed: "f\(part.level) \(part.text)"
            }
        }
    }

    @Test func aBrokenParagraphIsWholeAgain() {
        let text = """
        هذا نص طويل كتبه برنامج يكسر الأسطر عند عرض النافذة، ولذلك تنقسم
        الفقرة الواحدة إلى أسطر كثيرة لا علاقة لها بالمعنى ولا بالجمل
        التي فيها.

        فقرة ثانية.
        """
        let page = Page(text)
        let first = text.components(separatedBy: "\n\n")[0].replacingOccurrences(of: "\n", with: " ")
        #expect(page.parts.map(\.text) == [first, "فقرة ثانية."])
        #expect(page.parts.map(\.isRightToLeft) == [true, true])
        #expect(page.parts.map(\.isApart) == [false, true])
    }

    @Test func listsKeepTheirMarkers() {
        #expect(kinds("""
        To do before the release:

        1. Run the whole test suite on a clean machine and look at every
           picture
        2. اكتب الملاحظات
           - in English
        Done.
        """) == ["p0 To do before the release:", "i1 1. Run the whole test suite on a clean machine and look at every picture", "i1 2. اكتب الملاحظات", "i2 - in English", "p0 Done."])
    }

    /// Lines that weren't broken for want of room are not one sentence.
    @Test(arguments: [
        "Sources\nTests\nPackage.swift",
        "5f75ad2 feat: asking for the clipboard, passwords and marks\n485576f feat: what was on screen comes back\n584163b feat: blocks, the keyboard and colors for selected text",
        "warning: the file one.swift has an unused variable in it\nwarning: the file two.swift has an unused variable in it",
        "[12:01:22] the server has started and listens on port 80\n[12:01:23] the first request came from the local network",
    ])
    func recordsStayApart(text: String) {
        #expect(Page(text).parts.map(\.text) == text.split(separator: "\n").map(String.init))
    }

    @Test func whatStandsInColumnsKeepsThem() {
        let table = "name      size\ncart.ts   1 KB", code = "func a() {\n    return 1\n}"
        #expect(kinds(table) == ["f0 " + table])
        #expect(kinds("Like this:\n\n```swift\n\(code)\n```\nThen run it.") == ["p0 Like this:", "f0 " + code, "p0 Then run it."])
        #expect(kinds("• First\n  1. Second\n  ```\n  a\n    b\n  ```") == ["i1 • First", "i2 1. Second", "f1 a\n  b"])
        #expect(Page("ملف  قبل  بعد").parts[0].columns.map(\.location) == [0, 5, 10])
        let box = Page("┌────┬────┐\n│ اسم │ عدد │\n└────┴────┘").parts[0]
        #expect(box.columns.map { (box.text as NSString).substring(with: $0) } == ["اسم", "عدد"])
        #expect(kinds("┌───┐\n│ ا │\n└───┘") == ["f0 ┌───┐\n│ ا │\n└───┘"])
    }

    @Test func mostWordsDecideTheDirection() {
        #expect(Page("Swift هي لغة برمجة من Apple للأجهزة.").parts[0].isRightToLeft)
        #expect(!Page("The word سلام means peace.").parts[0].isRightToLeft)
        let path = Page("افتح الملف src/cart.ts ثم شغل الأمر").parts[0]
        #expect(path.stretches.map { (path.text as NSString).substring(with: $0.range) } == ["src/cart.ts"])
        #expect(Page("").isEmpty && Page("\n  \n").isEmpty)
    }
}
