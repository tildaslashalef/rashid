import CoreGraphics
import Foundation
import Testing
@testable import RashidCore

/// The text of a screen as it is seen, row by row.
func seen(_ rows: [ScreenRow], columns: Int, cursor: Cursor? = nil, direction: TextDirection = .automatic) -> [String] {
    let screen = Screen(columns: columns, rows: rows, selections: rows.map { _ in nil }, cursor: cursor)
    return zip(rows, LineOrder.order(screen, direction: direction)).map { row, order in
        var text = String.UnicodeScalarView()
        for column in order.logical {
            if let cursor, cursor.column == column, row.cells[column].scalar == 0 { text.append("▮"); continue }
            text.append(row.cells[column].isBlank ? " " : Unicode.Scalar(row.cells[column].scalar)!)
        }
        return String(text)
    }
}

func seen(_ text: String, columns: Int = 24, cursor: Int? = nil, direction: TextDirection = .automatic) -> String {
    let line = seen([ScreenRow(text, columns: columns)], columns: columns,
                    cursor: cursor.map { Cursor(row: 0, column: $0) }, direction: direction)[0]
    return direction == .rightToLeft ? String(line.drop { $0 == " " }) : line.trimmedEnd
}

/// Letters reversed, as they are laid out from left to right.
func mirrored(_ text: String) -> String { String(String.UnicodeScalarView(text.unicodeScalars.reversed())) }

@Suite struct LineOrderTests {
    @Test func latinStaysWhereItIs() {
        let row = ScreenRow("cargo build --release", columns: 30)
        let order = LineOrder.order(Screen(columns: 30, rows: [row], selections: [nil]), direction: .automatic)
        #expect(!order[0].isReordered)
        #expect(order[0].logical == Array(0..<30))
    }

    @Test func arabicReadsRightToLeft() {
        #expect(seen("مرحبا") == mirrored("مرحبا"))
        #expect(seen("مرحبا يا عالم") == mirrored("مرحبا يا عالم"))
    }

    @Test func latinInsideArabicKeepsItsOrder() {
        #expect(seen("الدالة total تعمل") == mirrored("تعمل") + " total " + mirrored("الدالة"))
    }

    @Test func arabicInsideLatinKeepsTheLinesDirection() {
        #expect(seen("echo مرحبا done") == "echo " + mirrored("مرحبا") + " done")
    }

    @Test func numbersStayWhole() {
        #expect(seen("بسعر 19.95 وخصم 10%") == mirrored("%") + "10 " + mirrored("وخصم") + " 19.95 " + mirrored("بسعر"))
    }

    @Test func filenamesInACommandReadLeftToRight() {
        #expect(seen("cat docs/ملاحظات.md") == "cat docs/" + mirrored("ملاحظات") + ".md")
    }

    @Test func aMarkerStaysAtTheLeft() {
        #expect(seen("> المجموع غلط") == "> " + mirrored("المجموع غلط"))
        #expect(seen("● نقلت total") == "● total " + mirrored("نقلت"))
    }

    /// The x of a finished task says nothing about the text's direction.
    @Test(arguments: ["- [ ] ", "- [x] ", "* [X] ", "+ [x] ", "• [-] ", "[ ] ", "[x] ", "  - [x] ", "1. [x] ", "2) [ ] "])
    func aTaskStartsWhereItsTextSays(box: String) {
        func order(_ text: String, atRight: Bool) -> RowOrder {
            LineOrder.order(Screen(columns: 40, rows: [ScreenRow(text, columns: 40)], selections: [nil]), direction: .automatic, arabicAtRight: atRight)[0]
        }
        let indent = box.prefix { $0 == " " }.count
        let arabic = order(box + "مراجعة الدفع", atRight: true)
        #expect(arabic.visual[indent] == 39 - indent)
        #expect(!order(box + "review مراجعة", atRight: true).isRightToLeft(indent))
        // At the left the box comes first, whatever is in it.
        let left = order(box + "مراجعة الدفع", atRight: false)
        #expect(left.isRightToLeft(box.count))
        // After a number it is read with the text, finished or not.
        guard box.first?.isNumber != true else {
            #expect(left.visual == order("1. [ ] مراجعة الدفع", atRight: false).visual)
            return
        }
        #expect((0..<box.count).allSatisfy { left.visual[$0] == $0 })
    }

    @Test func tasksThatGrepFoundStartAlike() {
        #expect(seen("a.md:1:- [x] مرحبا يا عالم", columns: 40).replacing("x", with: " ") == seen("a.md:1:- [ ] مرحبا يا عالم", columns: 40))
    }

    @Test func aBoxAloneIsNoArabicLine() {
        #expect(seen("- [x] done") == "- [x] done")
        #expect(seen("[x] ") == "[x]")
        // Not a task: a note, an index, a letter that means something.
        #expect(seen("[a] مرحبا") == "[a] " + mirrored("مرحبا"))
    }

    @Test func columnsStayInTheirPlaces() {
        #expect(seen("README.md   ملاحظات.md", columns: 30) == "README.md   " + mirrored("ملاحظات") + ".md")
        #expect(seen("1 │ قهوة عربية │ 19.95", columns: 30) == "1 │ " + mirrored("قهوة عربية") + " │ 19.95")
        #expect(seen("1 | قهوة عربية | 19.95", columns: 30) == "1 | " + mirrored("قهوة عربية") + " | 19.95")
    }

    @Test func theCursorComesAfterTheLastLetter() {
        #expect(seen("❯ مرحبا", cursor: 7) == "❯ ▮" + mirrored("مرحبا"))
        #expect(seen("❯ مرحبا ", cursor: 8) == "❯ ▮ " + mirrored("مرحبا"))
        #expect(seen("❯ مرحبا ab", cursor: 10) == "❯ ab▮ " + mirrored("مرحبا"))
        #expect(seen("❯ echo مرحبا", cursor: 12) == "❯ echo ▮" + mirrored("مرحبا"))
    }

    @Test func theCursorFarFromTheTextChangesNothing() {
        #expect(seen("مرحبا", cursor: 15) == mirrored("مرحبا") + "          ▮")
    }

    @Test func anInputIsSeparateFromItsPrompt() {
        var row = ScreenRow("me@mac ~ % مرحبا ab", columns: 24)
        for column in 0..<11 { row.cells[column].role = .prompt }
        for column in 11..<19 { row.cells[column].role = .input }
        #expect(seen([row], columns: 24)[0].trimmed == "me@mac ~ % ab  " + mirrored("مرحبا"))
    }

    @Test func aWrappedLineKeepsItsDirection() {
        let rows = [ScreenRow("مرحبا يا", columns: 8, wraps: true), ScreenRow("ab عالم", columns: 8, continues: true)]
        #expect(seen(rows, columns: 8) == [mirrored("مرحبا يا"), mirrored("عالم") + " ab "])
    }

    @Test func rightToLeftStartsAtTheRightEdge() {
        let line = seen([ScreenRow("> مرحبا", columns: 12)], columns: 12, direction: .rightToLeft)[0]
        #expect(line == "     " + mirrored("مرحبا") + " >")
        #expect(seen([ScreenRow("cargo build", columns: 12)], columns: 12, direction: .rightToLeft)[0] == "cargo build ")
    }

    @Test func leftToRightCanBeForced() {
        #expect(seen("مرحبا total", direction: .leftToRight) == mirrored("مرحبا") + " total")
    }

    /// Walks the cursor with one arrow key and returns the places it takes.
    func walk(_ side: CursorMotion.Side, _ text: String, from start: Int, count: Int) -> [Int] {
        var column = start
        var places: [Int] = []
        var row = ScreenRow(text, columns: 24)
        for column in 0..<row.textEnd { row.cells[column].role = column < 2 ? .prompt : .input }
        for _ in 0...count {
            let order = LineOrder.order(Screen(columns: 24, rows: [row], selections: [nil], cursor: Cursor(row: 0, column: column)), direction: .automatic)[0]
            places.append(order.visual[column])
            let steps = CursorMotion.steps(side, row: row, order: order, column: column) ?? (side == .left ? -1 : 1)
            // The program stops at the ends of its text.
            column = min(max(2, column + steps), row.textEnd)
        }
        return places
    }

    @Test func aClosedQuotationGoesBackToTheDirectionAroundIt() {
        // While it is typed, the next letter goes to the left of the word;
        // once closed, both quotes are around it and the cursor is after.
        func row(_ text: String) -> (String, Int) {
            let row = ScreenRow(text, columns: 24)
            let order = LineOrder.order(Screen(columns: 24, rows: [row], selections: [nil], cursor: Cursor(row: 0, column: row.textEnd)), direction: .automatic)[0]
            return (String(String.UnicodeScalarView(order.logical.compactMap { Unicode.Scalar(row.cells[$0].scalar == 0 ? 0x20 : row.cells[$0].scalar) })).trimmingCharacters(in: .whitespaces), order.visual[row.textEnd])
        }
        #expect(row("say \"مرحبا").1 == 5)
        #expect(row("say \"مرحبا\"") == ("say \"" + String("مرحبا".reversed()) + "\"", 11))
        #expect(row("say (مرحبا)") == ("say (" + String("مرحبا".reversed()) + ")", 11))
    }

    @Test func lineNumbersStayAtTheLeft() {
        #expect(seen([ScreenRow("  12 قبل", columns: 12)], columns: 12)[0].trimmedEnd == "  12 " + mirrored("قبل"))
        // A number that belongs to the sentence is read first, at the right.
        #expect(seen([ScreenRow("5 قبل", columns: 12)], columns: 12)[0].trimmed == mirrored("قبل") + " 5")
        var row = ScreenRow("5 قبل", columns: 12)
        row.cells[0].foreground = RGB(120, 120, 120)
        #expect(seen([row], columns: 12)[0].trimmed == "5 " + mirrored("قبل"))
    }

    /// An input in a box: the cursor comes after its last letter.
    @Test func theCursorComesAfterTheTextInABox() {
        let row = ScreenRow("│ > مرحبا          │", columns: 20)
        func place(_ column: Int) -> (Int, String) {
            let cursor = Cursor(row: 0, column: column)
            let order = LineOrder.order(Screen(columns: 20, rows: [row], selections: [nil], cursor: cursor), direction: .automatic)[0]
            return (order.visual[column], seen([row], columns: 20, cursor: cursor)[0])
        }
        #expect(place(9).0 == 4)
        #expect(place(9).1 == "│ >  " + mirrored("مرحبا") + "         │")
        // The text stays still when the cursor goes back into it.
        #expect(place(8).0 == 5 && place(8).1 == place(9).1)
        #expect(place(10).0 == 4)
    }

    @Test func aBoxHasItsOwnDirection() {
        #expect(seen("│ > اكتب total هنا    │", columns: 30) == "│ > " + mirrored("هنا") + " total " + mirrored("اكتب") + "    │")
        #expect(seen("│ ls مرحبا done │", columns: 30) == "│ ls " + mirrored("مرحبا") + " done │")
        // A table's cells keep the direction of the table.
        #expect(seen("│ ملاحظات.md │ 12 │", columns: 30) == "│ " + mirrored("ملاحظات") + ".md │ 12 │")
    }

    @Test func arabicLinesCanStartAtTheRight() {
        func right(_ text: String, cursor: Int? = nil) -> String {
            let row = ScreenRow(text, columns: 16)
            let screen = Screen(columns: 16, rows: [row], selections: [nil], cursor: cursor.map { Cursor(row: 0, column: $0) })
            let order = LineOrder.order(screen, direction: .automatic, arabicAtRight: true)[0]
            return String(String.UnicodeScalarView(order.logical.map { Unicode.Scalar(row.cells[$0].scalar == 0 ? 0x20 : row.cells[$0].scalar)! }))
        }
        #expect(right("مرحبا ab.") == "       .ab " + mirrored("مرحبا"))
        #expect(right("- مرحبا") == "         " + mirrored("مرحبا") + " -")
        #expect(right("ab مرحبا").hasPrefix("ab "))
        #expect(right("> مرحبا", cursor: 7).hasPrefix("> "))
        #expect(right("a │ مرحبا").hasPrefix("a │ "))
        #expect(right("  12 مرحبا").hasPrefix("  12 "))
    }

    @Test func arrowsFollowTheScreen() {
        // Through an Arabic word in an English line and out the other side.
        #expect(walk(.right, "❯ ls نص عربي x", from: 2, count: 12) == Array(2...14))
        #expect(walk(.left, "❯ ls نص عربي x", from: 13, count: 11) == Array((2...13).reversed()))
        // From the end of an Arabic input to its start, which is at the right.
        #expect(walk(.right, "❯ مرحبا", from: 7, count: 4) == [2, 3, 4, 5, 6])
    }

    @Test func aWideCharacterStaysInOnePiece() {
        var row = ScreenRow("سلام", columns: 8)
        row.cells[4] = Cell(scalar: 0x1F600, width: .wide)
        row.cells[5] = Cell(width: .tail)
        let order = LineOrder.order(Screen(columns: 8, rows: [row], selections: [nil]), direction: .automatic)[0]
        #expect(order.logical == [4, 5, 3, 2, 1, 0, 6, 7])
    }

    @Test(arguments: ["مرحبا ab 12 (نص) c", "❯ git commit -m \"إصلاح الخصم\" && ls", "a│ب│c  د  e", "١٢٣ abc"])
    func everyColumnIsDrawnOnce(text: String) {
        for direction in TextDirection.allCases {
            let row = ScreenRow(text, columns: 44)
            let order = LineOrder.order(Screen(columns: 44, rows: [row], selections: [nil]), direction: direction)[0]
            #expect(order.logical.sorted() == Array(0..<44))
            #expect(order.logical.enumerated().allSatisfy { order.visual[$1] == $0 })
        }
    }
}

extension String {
    var trimmed: String { String(trimmedEnd.drop { $0 == " " }) }
    var trimmedEnd: String { String(reversed().drop { $0 == " " }.reversed()) }

    /// At the right edge it could be over the picture.
    @Test func textBesideAPictureStaysWhereItIs() throws {
        let image = CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                            provider: CGDataProvider(data: Data([0]) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        var screen = Screen(columns: 12, rows: [ScreenRow("سلام", columns: 12), ScreenRow("سلام", columns: 12)], selections: [nil, nil])
        screen.pictures = [ScreenPicture(image: PictureImage(image: image, generation: 1), layer: .aboveText, order: 0, row: 1, column: 6, rows: 1, columns: 4, frame: .zero, source: .zero)]
        let orders = LineOrder.order(screen, direction: .automatic, arabicAtRight: true)
        #expect(orders[0].visual[0] == 11)
        #expect(orders[1].visual[0] == 3)
    }
}
