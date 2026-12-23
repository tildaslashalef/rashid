import CoreText
import Foundation

/// One row ready to draw: its glyphs, and where each column is on screen.
///
/// Characters read left to right sit on the grid. A right-to-left word is
/// shaped whole, then fitted to the cells it takes, so its letters keep
/// their proportions and their joins; edges says where each one ended up,
/// for the cursor, the selection and the mouse.
public struct RowShape {
    /// Glyphs drawn together, in one font and colour.
    struct Glyphs {
        var font: CTFont
        var glyphs: [CGGlyph]
        /// From the origin.
        var positions: [CGPoint]
        /// Where the origin is, from the left of the row.
        var origin: CGFloat
        /// How much the glyphs are widened.
        var stretch: CGFloat = 1
        /// The column whose colour they take.
        var column: Int
        /// Positions count from the start of the row, so more can follow.
        var isOnGrid = false
    }

    public let order: RowOrder
    /// The left and right edge of each column of the grid.
    public private(set) var edges: [ClosedRange<CGFloat>]
    private(set) var glyphs: [Glyphs] = []
    /// The columns drawn as shapes (BoxDrawing).
    private(set) var boxes: [Int] = []
    /// How much each right-to-left word was widened, for the inspector.
    public private(set) var stretches: [CGFloat] = []

    public init(row: ScreenRow, order: RowOrder, fonts: Fonts, joinsPrevious: Bool = false, joinsNext: Bool = false) {
        self.order = order
        let width = fonts.cell.width
        edges = order.visual.map { CGFloat($0) * width...CGFloat($0 + 1) * width }
        let cells = row.cells

        var place = 0
        while place < order.logical.count {
            let column = order.logical[place]
            let cell = cells[column]
            guard !cell.isBlank, cell.width != .tail, !cell.style.contains(.invisible) else { place += 1; continue }
            if order.isRightToLeft(column) {
                // A word: neighbours on screen that follow each other, right
                // to left, in the text.
                var last = place
                while last + 1 < order.logical.count, order.logical[last + 1] == order.logical[last] - 1,
                      order.levels[order.logical[last + 1]] == order.levels[column], !cells[order.logical[last + 1]].isBlank {
                    last += 1
                }
                let columns = order.logical[last]...column
                addWord(columns, place: place, cells: cells, fonts: fonts,
                        joinsPrevious: joinsPrevious && columns.lowerBound == 0,
                        joinsNext: joinsNext && columns.upperBound == cells.count - 1)
                place = last + 1
            } else {
                addCell(column, place: place, cells: cells, fonts: fonts)
                place += cell.width == .wide ? 2 : 1
            }
        }
    }

    // MARK: Left to right

    private mutating func addCell(_ column: Int, place: Int, cells: [Cell], fonts: Fonts) {
        let cell = cells[column]
        if BoxDrawing.covers(cell.scalar) { boxes.append(column); return }
        let origin = CGFloat(place) * fonts.cell.width
        if cell.marks.isEmpty, let (font, glyph) = fonts.glyph(cell.scalar, style: cell.style) {
            // Most text: joined to the run before it when nothing changes.
            if var run = glyphs.last, run.isOnGrid, run.font === font, Ink(cells[run.column]) == Ink(cell) {
                run.glyphs.append(glyph)
                run.positions.append(CGPoint(x: origin, y: 0))
                glyphs[glyphs.count - 1] = run
            } else {
                glyphs.append(Glyphs(font: font, glyphs: [glyph], positions: [CGPoint(x: origin, y: 0)], origin: 0, column: column, isOnGrid: true))
            }
            return
        }
        // Emoji sequences and letters with marks.
        let line = Self.line(Self.string(cell), font: fonts.face(cell.style))
        for run in Self.runs(of: line) {
            glyphs.append(Glyphs(font: run.font, glyphs: run.glyphs, positions: run.positions, origin: origin, column: column))
        }
    }

    // MARK: Right to left

    private mutating func addWord(_ columns: ClosedRange<Int>, place: Int, cells: [Cell], fonts: Fonts, joinsPrevious: Bool, joinsNext: Bool) {
        let text = NSMutableAttributedString()
        /// The column each UTF-16 unit belongs to.
        var owners: [Int] = []
        func append(_ string: String, font: CTFont, column: Int) {
            text.append(NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                // The order is settled already: read all of it right to left.
                NSAttributedString.Key(kCTWritingDirectionAttributeName as String): [Int(CTWritingDirection.rightToLeft.rawValue) | kCTWritingDirectionOverride],
            ]))
            owners += Array(repeating: column, count: string.utf16.count)
        }
        // Letters keep their joined forms across a wrap in the middle of a word.
        let joiner = "\u{200D}"
        if joinsPrevious { append(joiner, font: fonts.arabicFace([]), column: columns.lowerBound) }
        for column in columns where cells[column].width != .tail {
            let cell = cells[column]
            append(Self.string(cell), font: Script.isArabic(cell.scalar) ? fonts.arabicFace(cell.style) : fonts.face(cell.style), column: column)
        }
        if joinsNext { append(joiner, font: fonts.arabicFace([]), column: columns.upperBound) }

        let line = CTLineCreateWithAttributedString(text)
        let natural = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let room = CGFloat(columns.count) * fonts.cell.width
        let stretch = natural > 0 ? min(Fonts.widest, room / natural) : 1
        let left = CGFloat(place) * fonts.cell.width
        let origin = left + (room - natural * stretch) / 2
        if columns.contains(where: { Script.isArabic(cells[$0].scalar) }) { stretches.append(stretch) }

        var runs = Self.runs(of: line)
        if columns.contains(where: { !cells[$0].marks.isEmpty }) { Self.settleMarks(in: &runs, text: text.string as NSString, gap: fonts.size * 0.05) }
        for run in runs {
            // Split where the colour changes; the letters stay joined.
            var start = 0
            while start < run.glyphs.count {
                let owner = owners[min(run.indices[start], owners.count - 1)]
                var end = start + 1
                while end < run.glyphs.count, Ink(cells[owners[min(run.indices[end], owners.count - 1)]]) == Ink(cells[owner]) { end += 1 }
                glyphs.append(Glyphs(font: run.font, glyphs: Array(run.glyphs[start..<end]), positions: Array(run.positions[start..<end]),
                                     origin: origin, stretch: stretch, column: owner))
                start = end
            }
        }

        // Where each letter's edges are, from the carets Core Text gives.
        // It shares a ligature such as lam-alef between its letters.
        var unit = joinsPrevious ? 1 : 0
        for column in columns {
            guard cells[column].width != .tail else { continue }
            let length = Self.string(cells[column]).utf16.count
            let right = origin + CTLineGetOffsetForStringIndex(line, unit, nil) * stretch
            let leftEdge = origin + CTLineGetOffsetForStringIndex(line, unit + length, nil) * stretch
            edges[column] = min(leftEdge, right)...max(leftEdge, right)
            unit += length
        }
        // The ends of the word reach the ends of its cells.
        edges[columns.lowerBound] = min(edges[columns.lowerBound].lowerBound, left + room)...(left + room)
        edges[columns.upperBound] = left...max(left, edges[columns.upperBound].upperBound)
    }

    /// Brings marks back to their letter. SF Arabic puts some beside it: the
    /// kasra of a final noon, for one.
    private static func settleMarks(in runs: inout [Run], text: NSString, gap: CGFloat) {
        func isMark(_ index: Int) -> Bool { Script.isMark(UInt32(text.character(at: index))) }
        /// Where the ink of a glyph is, or null when it has none.
        func ink(_ run: Run, _ glyph: Int) -> CGRect {
            var box = CGRect.zero
            CTFontGetBoundingRectsForGlyphs(run.font, .default, [run.glyphs[glyph]], &box, 1)
            return box.isEmpty ? .null : box.offsetBy(dx: run.positions[glyph].x, dy: run.positions[glyph].y)
        }
        var letters: [Int: CGRect] = [:]
        var marks: [(index: Int, run: Int, glyph: Int)] = []
        for (number, run) in runs.enumerated() {
            for glyph in run.glyphs.indices {
                let index = run.indices[glyph]
                if isMark(index) { marks.append((index, number, glyph)) } else { letters[index] = (letters[index] ?? .null).union(ink(run, glyph)) }
            }
        }
        for mark in marks.sorted(by: { $0.index < $1.index }) {
            var letter = mark.index
            while letter > 0, isMark(letter) { letter -= 1 }
            guard let base = letters[letter], !base.isNull else { continue }
            var box = ink(runs[mark.run], mark.glyph)
            guard !box.isNull, box.midX < base.minX || box.midX > base.maxX else { continue }
            let dx = base.midX - box.midX
            let dy = box.midY < base.midY ? min(0, base.minY - gap - box.maxY) : max(0, base.maxY + gap - box.minY)
            runs[mark.run].positions[mark.glyph].x += dx
            runs[mark.run].positions[mark.glyph].y += dy
            box = box.offsetBy(dx: dx, dy: dy)
            letters[letter] = base.union(box)
        }
    }

    // MARK: Asking

    /// The column of the grid under a point.
    public func column(at x: CGFloat, fonts: Fonts) -> Int {
        guard !edges.isEmpty else { return 0 }
        let place = min(max(0, Int(x / fonts.cell.width)), order.logical.count - 1)
        let guess = order.logical[place]
        if edges[guess].contains(x) { return guess }
        return edges.firstIndex { $0.contains(x) } ?? guess
    }

    /// The parts of the row a range of columns covers: one for each stretch
    /// that is unbroken on screen.
    public func spans(_ columns: ClosedRange<Int>) -> [ClosedRange<CGFloat>] {
        var spans: [ClosedRange<CGFloat>] = []
        for column in order.logical where columns.contains(column) {
            let edge = edges[column]
            if let last = spans.last, edge.lowerBound - last.upperBound < 0.5 {
                spans[spans.count - 1] = min(last.lowerBound, edge.lowerBound)...max(last.upperBound, edge.upperBound)
            } else {
                spans.append(edge)
            }
        }
        return spans
    }

    // MARK: Core Text

    /// What a glyph's colour depends on.
    struct Ink: Equatable {
        var style: Cell.Style
        var foreground: RGB?
        var background: RGB?
        init(_ cell: Cell) {
            style = cell.style
            foreground = cell.foreground
            background = cell.style.contains(.inverse) ? cell.background : nil
        }
    }

    private static func string(_ cell: Cell) -> String {
        var view = String.UnicodeScalarView()
        view.append(Unicode.Scalar(cell.scalar) ?? "\u{FFFD}")
        for mark in cell.marks { if let scalar = Unicode.Scalar(mark) { view.append(scalar) } }
        return String(view)
    }

    private static func line(_ string: String, font: CTFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
    }

    struct Run {
        var font: CTFont
        var glyphs: [CGGlyph]
        var positions: [CGPoint]
        var indices: [Int]
    }

    private static func runs(of line: CTLine) -> [Run] {
        (CTLineGetGlyphRuns(line) as! [CTRun]).map { run in
            let count = CTRunGetGlyphCount(run)
            let all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &positions)
            CTRunGetStringIndices(run, all, &indices)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            return Run(font: attributes[kCTFontAttributeName] as! CTFont, glyphs: glyphs, positions: positions, indices: indices)
        }
    }
}
