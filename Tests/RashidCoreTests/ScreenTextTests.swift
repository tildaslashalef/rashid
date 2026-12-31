import Foundation
import Testing
@testable import RashidCore

@Suite struct ScreenTextTests {
    private let screen = Screen(columns: 20, above: 1, rows: [ScreenRow("above", columns: 20), ScreenRow("$ echo مَرْحَبا", columns: 20), ScreenRow("مرحبا", columns: 20), ScreenRow("$ ", columns: 20)],
                                selections: [nil, nil, nil, nil], cursor: Cursor(row: 3, column: 2))

    @Test func theTextIsWhatIsReadInView() {
        let text = ScreenText(screen)
        #expect(text.text as String == "$ echo مَرْحَبا\nمرحبا\n$ \n")
        #expect(text.lines.map { text.text.substring(with: $0) } == ["$ echo مَرْحَبا", "مرحبا", "$ "])
        #expect(text.cursor == text.text.length - 1)
        #expect(text.line(at: text.cursor!) == 2)
        #expect(text.line(at: 0) == 0)
    }

    /// VoiceOver and other tools can ask for anything.
    @Test func oddRangesAreCutOrRefused() {
        let text = ScreenText(screen)
        #expect(text.inside(NSRange(location: NSNotFound, length: 1)) == nil)
        #expect(text.inside(NSRange(location: -1, length: 2)) == nil)
        #expect(text.inside(NSRange(location: 5, length: .max)) == NSRange(location: 5, length: text.text.length - 5))
        #expect(text.line(at: -3) == 0)
    }

    @Test func bothHalvesOfAWideCharacterAreIt() {
        let cells = [Cell(scalar: 0x4E2D, width: .wide), Cell(width: .tail), Cell(scalar: 0x61)]
        let text = ScreenText(Screen(columns: 3, rows: [ScreenRow(cells: cells)], selections: [nil]))
        #expect(text.range(row: 0, columns: 1...1) == NSRange(location: 0, length: 1))
        #expect(text.cells(of: NSRange(location: 0, length: 1)).map(\.columns) == [0...1])
    }

    /// A mark has no cell of its own.
    @Test func charactersKnowTheirCells() {
        let text = ScreenText(screen)
        let word = text.text.range(of: "مَرْحَبا")
        #expect(text.cells(of: word).map(\.columns) == [7...11])
        #expect(text.cells(of: word).map(\.row) == [1])
        #expect(text.range(row: 1, columns: 7...11) == word)
        let both = NSRange(location: 0, length: NSMaxRange(text.lines[1]))
        #expect(text.cells(of: both).map(\.row) == [1, 2])
        #expect(text.range(row: 3, columns: 5...9) == nil)
    }
}
