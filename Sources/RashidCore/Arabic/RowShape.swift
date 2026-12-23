import CoreText
import Foundation

/// One row ready to draw: its glyphs, and where each column is on screen.
///
/// Text without Arabic sits on the grid. A part with Arabic is set as
/// running text: every letter has the same size and its own width, the gaps
/// between words are even, and Latin characters keep the width of a cell.
/// What it leaves of its cells is after its end. edges says where each
/// column ended up, for the cursor, the selection and the mouse.
public struct RowShape {
    /// Glyphs drawn together, in one font and colour.
    struct Glyphs {
        var font: CTFont
        var glyphs: [CGGlyph]
        /// From the origin.
        var positions: [CGPoint]
        /// Where the origin is, from the left of the row.
        var origin: CGFloat
        /// Less than 1 when the glyphs had to be narrowed.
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
    /// What running text leaves of its cells when no empty ones follow, with
    /// the column whose background goes on there.
    private(set) var leftovers: [(range: ClosedRange<CGFloat>, column: Int)] = []
    /// The columns drawn as shapes (BoxDrawing).
    private(set) var boxes: [Int] = []
    /// How much the words of each part with Arabic were narrowed: 1 unless a
    /// row is too full for them.
    private(set) var stretches: [CGFloat] = []

    public init(row: ScreenRow, order: RowOrder, fonts: Fonts, joinsPrevious: Bool = false, joinsNext: Bool = false) {
        self.order = order
        let width = fonts.cell.width
        edges = order.visual.map { CGFloat($0) * width...CGFloat($0 + 1) * width }
        let cells = row.cells

        var place = 0
        while place < order.logical.count {
            if let flow = order.flows.first(where: { $0.places.contains(place) }) {
                set(flow, cells: cells, fonts: fonts, joinsPrevious: joinsPrevious, joinsNext: joinsNext)
                place = flow.places.upperBound
                continue
            }
            let column = order.logical[place]
            if fonts.choice.joinsSymbols, let count = addSign(at: place, cells: cells, fonts: fonts) { place += count; continue }
            addCell(column, x: CGFloat(place) * width, cells: cells, fonts: fonts)
            place += cells[column].width == .wide ? 2 : 1
        }
    }

    // MARK: Running text

    private enum Piece {
        case word(Word, columns: ClosedRange<Int>)
        /// A character, or a space, with its width.
        case cell(place: Int, count: Int, width: CGFloat)
        case gap(place: Int)
    }

    /// Sets a part with Arabic from its left end to its right one.
    private mutating func set(_ flow: RowOrder.Flow, cells: [Cell], fonts: Fonts, joinsPrevious: Bool, joinsNext: Bool) {
        let logical = order.logical, unit = fonts.cell.width
        func isArabic(_ place: Int) -> Bool { flow.places.contains(place) && order.isRightToLeft(logical[place]) }
        func isDigit(_ place: Int) -> Bool { flow.places.contains(place) && Script.isArabicDigit(cells[logical[place]].scalar) }
        /// A separator between two digits belongs to the number.
        func isNumber(_ place: Int) -> Bool {
            isDigit(place) || flow.places.contains(place) && Script.isArabicSeparator(cells[logical[place]].scalar) && place > flow.places.lowerBound && isDigit(place - 1) && isDigit(place + 1)
        }
        func isBlank(_ place: Int) -> Bool { cells[logical[place]].isBlank || cells[logical[place]].style.contains(.invisible) }

        var pieces: [Piece] = []
        var place = flow.places.lowerBound
        var previousIsWord = false
        while place < flow.places.upperBound {
            let column = logical[place]
            if isBlank(place) {
                var end = place
                while isArabic(end), isBlank(end) { end += 1 }
                if previousIsWord, end > place, isArabic(end) || isDigit(end) {
                    // Between two words, or a word and a number.
                    pieces += (place..<end).map { .gap(place: $0) }
                    place = end
                } else {
                    let count = cells[column].width == .wide ? 2 : 1
                    pieces.append(.cell(place: place, count: count, width: unit * CGFloat(count)))
                    place += count
                    previousIsWord = false
                }
            } else if isDigit(place), !order.isRightToLeft(column) {
                // Digits are read left to right, in the letters' own font.
                var last = place
                while isNumber(last + 1), logical[last + 1] == logical[last] + 1 { last += 1 }
                let columns = column...logical[last]
                pieces.append(.word(Self.word(cells[columns], isRightToLeft: false, fonts: fonts, joinsPrevious: false, joinsNext: false), columns: columns))
                place = last + 1
                previousIsWord = true
            } else if isArabic(place), cells[column].width == .narrow {
                // A word: neighbours on screen that follow each other, right
                // to left, in the text.
                var last = place
                while isArabic(last + 1), logical[last + 1] == logical[last] - 1, order.levels[logical[last + 1]] == order.levels[column],
                      !isBlank(last + 1), cells[logical[last + 1]].width == .narrow { last += 1 }
                let columns = logical[last]...column
                pieces.append(.word(Self.word(cells[columns], isRightToLeft: true, fonts: fonts, joinsPrevious: joinsPrevious && columns.lowerBound == 0,
                                              joinsNext: joinsNext && columns.upperBound == cells.count - 1), columns: columns))
                place = last + 1
                previousIsWord = true
            } else {
                let count = cells[column].width == .wide ? 2 : 1
                pieces.append(.cell(place: place, count: count, width: unit * CGFloat(count)))
                place += count
                previousIsWord = false
            }
        }

        // The room is its own cells and the empty ones after its end.
        var free = 0
        if flow.startsAtRight {
            while flow.places.lowerBound - free > 0, isBlank(flow.places.lowerBound - free - 1) { free += 1 }
        } else {
            while flow.places.upperBound + free < logical.count, isBlank(flow.places.upperBound + free) { free += 1 }
        }
        let reachesEdge = flow.startsAtRight ? flow.places.lowerBound == free : flow.places.upperBound + free == logical.count
        let room = (CGFloat(flow.places.count) + (reachesEdge ? CGFloat(free) : max(0, CGFloat(free) - 0.5))) * unit

        var words: CGFloat = 0, gaps: CGFloat = 0, rest: CGFloat = 0
        for piece in pieces {
            switch piece {
            case .word(let word, _): words += word.width
            case .gap: gaps += fonts.gap
            case .cell(_, _, let width): rest += width
            }
        }
        // Too full: closer words first, then narrower ones.
        let narrower = min(1, max(0.6, gaps > 0 ? (room - rest - words) / gaps : 1))
        let stretch = min(1, max(0.5, words > 0 ? (room - rest - gaps * narrower) / words : 1))
        func snapped(_ value: CGFloat) -> CGFloat { (value / fonts.pixel).rounded(narrower < 1 || stretch < 1 ? .down : .toNearestOrAwayFromZero) * fonts.pixel }
        func width(_ piece: Piece) -> CGFloat {
            switch piece {
            case .word(let word, _): snapped(word.width * stretch)
            case .gap: snapped(fonts.gap * narrower)
            case .cell(_, _, let width): width
            }
        }
        stretches.append(stretch)

        let total = pieces.reduce(0) { $0 + width($1) }
        let left = flow.startsAtRight ? CGFloat(flow.places.upperBound) * unit - total : CGFloat(flow.places.lowerBound) * unit
        var x = left
        for piece in pieces {
            let end = x + width(piece)
            switch piece {
            case .word(let word, let columns): add(word, at: columns, from: x, to: end, stretch: stretch, cells: cells)
            case .gap(let place): edges[logical[place]] = x...end
            case .cell(let place, let count, _):
                for half in 0..<count where flow.places.contains(place + half) {
                    edges[logical[place + half]] = x + CGFloat(half) * unit...x + CGFloat(half + 1) * unit
                }
                addCell(logical[place], x: x, cells: cells, fonts: fonts)
            }
            x = end
        }

        let first = CGFloat(flow.places.lowerBound) * unit, last = CGFloat(flow.places.upperBound) * unit
        if free == 0, flow.startsAtRight, left > first { leftovers.append((first...left, logical[flow.places.lowerBound])) }
        if free == 0, !flow.startsAtRight, x < last { leftovers.append((x...last, logical[flow.places.upperBound - 1])) }

        // The empty cells beside it fill up to it, or give way.
        for step in 0..<free {
            let place = flow.startsAtRight ? flow.places.lowerBound - 1 - step : flow.places.upperBound + step
            let edge = edges[logical[place]]
            if flow.startsAtRight {
                edges[logical[place]] = min(edge.lowerBound, left)...(step == 0 ? left : min(edge.upperBound, left))
            } else {
                edges[logical[place]] = (step == 0 ? x : max(edge.lowerBound, x))...max(edge.upperBound, x)
            }
        }
    }

    // MARK: Left to right

    /// Symbols that follow each other and look alike, drawn as one sign when
    /// the font has it. How many cells that took, or nil.
    private mutating func addSign(at place: Int, cells: [Cell], fonts: Fonts) -> Int? {
        func isSymbol(_ cell: Cell) -> Bool { cell.scalar < 0x7F && Self.symbols.contains(UInt8(cell.scalar)) && cell.marks.isEmpty && !cell.style.contains(.invisible) }
        let first = order.logical[place]
        guard isSymbol(cells[first]) else { return nil }
        var end = place + 1
        // Running text beside it is set on its own.
        let limit = order.flows.map(\.places.lowerBound).filter { $0 > place }.min() ?? order.logical.count
        while end < limit, order.logical[end] == first + end - place, isSymbol(cells[order.logical[end]]), Ink(cells[order.logical[end]]) == Ink(cells[first]),
              cells[order.logical[end]].style == cells[first].style { end += 1 }
        guard end > place + 1, let runs = fonts.sign(cells[first..<first + end - place].map(\.scalar), style: cells[first].style).runs else { return nil }
        for run in runs { glyphs.append(Glyphs(font: run.font, glyphs: run.glyphs, positions: run.positions, origin: CGFloat(place) * fonts.cell.width, column: first)) }
        return end - place
    }

    private static let symbols = Set("!#$%&()*+,-./:;<=>?@[\\]^_{|}~".utf8)

    private mutating func addCell(_ column: Int, x origin: CGFloat, cells: [Cell], fonts: Fonts) {
        let cell = cells[column]
        guard !cell.isBlank, cell.width != .tail, !cell.style.contains(.invisible) else { return }
        if BoxDrawing.covers(cell.scalar) { boxes.append(column); return }
        if cell.marks.isEmpty, let (font, glyph) = fonts.glyph(cell.scalar, style: cell.style) {
            // Most text: joined to the run before it when nothing changes.
            if let last = glyphs.indices.last, glyphs[last].isOnGrid, glyphs[last].font === font, Ink(cells[glyphs[last].column]) == Ink(cell) {
                glyphs[last].glyphs.append(glyph)
                glyphs[last].positions.append(CGPoint(x: origin, y: 0))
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

    // MARK: Words

    /// A word set whole, so that its letters join, or a number in the digits
    /// of Arabic or Persian. It doesn't know where it is or its colours, so
    /// the same one serves wherever it comes up (Fonts.words).
    final class Word {
        let isRightToLeft: Bool
        let line: CTLine
        private(set) var runs: [Run]
        let width: CGFloat
        /// The cell of the word each UTF-16 unit belongs to.
        let owners: [Int]
        let start: Int

        fileprivate init(_ cells: ArraySlice<Cell>, isRightToLeft: Bool, fonts: Fonts, joinsPrevious: Bool, joinsNext: Bool) {
            self.isRightToLeft = isRightToLeft
            let text = NSMutableAttributedString()
            var owners: [Int] = []
            // The order is settled already: read all of it one way.
            let direction = Int((isRightToLeft ? CTWritingDirection.rightToLeft : .leftToRight).rawValue) | kCTWritingDirectionOverride
            func append(_ string: String, font: CTFont, owner: Int) {
                text.append(NSAttributedString(string: string, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                    NSAttributedString.Key(kCTWritingDirectionAttributeName as String): [direction],
                ]))
                owners += Array(repeating: owner, count: string.utf16.count)
            }
            // Letters keep their joined forms across a wrap in the middle of a word.
            let joiner = "\u{200D}"
            if joinsPrevious { append(joiner, font: fonts.arabicFace([]), owner: 0) }
            for (owner, cell) in cells.enumerated() {
                append(RowShape.string(cell), font: Script.mayBeRightToLeft(cell.scalar) ? fonts.arabicFace(cell.style) : fonts.plainFace(cell.style), owner: owner)
            }
            if joinsNext { append(joiner, font: fonts.arabicFace([]), owner: cells.count - 1) }
            self.owners = owners
            start = joinsPrevious ? 1 : 0
            line = CTLineCreateWithAttributedString(text)
            width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            runs = RowShape.runs(of: line)
            if cells.contains(where: { !$0.marks.isEmpty }) { RowShape.settleMarks(in: &runs, text: text.string as NSString, gap: fonts.size * 0.05) }
        }

        /// Everything that decides how it looks.
        fileprivate static func key(_ cells: ArraySlice<Cell>, isRightToLeft: Bool, joinsPrevious: Bool, joinsNext: Bool) -> [UInt32] {
            var key: [UInt32] = []
            key.reserveCapacity(cells.count * 2 + 1)
            key.append((isRightToLeft ? 1 : 0) | (joinsPrevious ? 2 : 0) | (joinsNext ? 4 : 0))
            for cell in cells {
                key.append(cell.scalar | (cell.style.contains(.bold) ? 1 << 31 : 0) | (cell.style.contains(.italic) ? 1 << 30 : 0))
                key += cell.marks
                key.append(0)
            }
            return key
        }
    }

    private static func word(_ cells: ArraySlice<Cell>, isRightToLeft: Bool, fonts: Fonts, joinsPrevious: Bool, joinsNext: Bool) -> Word {
        let key = Word.key(cells, isRightToLeft: isRightToLeft, joinsPrevious: joinsPrevious, joinsNext: joinsNext)
        if let known = fonts.words[key] { return known }
        let made = Word(cells, isRightToLeft: isRightToLeft, fonts: fonts, joinsPrevious: joinsPrevious, joinsNext: joinsNext)
        fonts.words[key] = made
        return made
    }

    private mutating func add(_ word: Word, at columns: ClosedRange<Int>, from left: CGFloat, to right: CGFloat, stretch: CGFloat, cells: [Cell]) {
        func owner(_ index: Int) -> Int { columns.lowerBound + word.owners[min(index, word.owners.count - 1)] }
        for run in word.runs {
            // Split where the colour changes; the letters stay joined.
            var start = 0
            while start < run.glyphs.count {
                let first = owner(run.indices[start])
                var end = start + 1
                while end < run.glyphs.count, Ink(cells[owner(run.indices[end])]) == Ink(cells[first]) { end += 1 }
                glyphs.append(Glyphs(font: run.font, glyphs: Array(run.glyphs[start..<end]), positions: Array(run.positions[start..<end]),
                                     origin: left, stretch: stretch, column: first))
                start = end
            }
        }

        // Where each letter's edges are, from the carets Core Text gives.
        // It shares a ligature such as lam-alef between its letters.
        var unit = word.start
        for column in columns {
            let length = Self.string(cells[column]).utf16.count
            let one = left + CTLineGetOffsetForStringIndex(word.line, unit, nil) * stretch
            let other = left + CTLineGetOffsetForStringIndex(word.line, unit + length, nil) * stretch
            edges[column] = min(one, other)...max(one, other)
            unit += length
        }
        // The ends of the word are the ends of its letters.
        let (atLeft, atRight) = word.isRightToLeft ? (columns.upperBound, columns.lowerBound) : (columns.lowerBound, columns.upperBound)
        edges[atRight] = min(edges[atRight].lowerBound, right)...right
        edges[atLeft] = left...max(left, edges[atLeft].upperBound)
    }

    /// Brings marks back to their letter. SF Arabic puts some beside it: the
    /// kasra of a final noon, for one.
    fileprivate static func settleMarks(in runs: inout [Run], text: NSString, gap: CGFloat) {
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
        func distance(_ edge: ClosedRange<CGFloat>) -> CGFloat { max(edge.lowerBound - x, x - edge.upperBound, 0) }
        return edges.indices.min { distance(edges[$0]) < distance(edges[$1]) } ?? guess
    }

    /// The parts of the row a range of columns covers: one for each stretch
    /// that is unbroken on screen.
    public func spans(_ columns: ClosedRange<Int>) -> [ClosedRange<CGFloat>] { spans { columns.contains($0) } }

    func spans(of columns: Set<Int>) -> [ClosedRange<CGFloat>] { spans { columns.contains($0) } }

    private func spans(where isIncluded: (Int) -> Bool) -> [ClosedRange<CGFloat>] {
        var spans: [ClosedRange<CGFloat>] = []
        for column in order.logical where isIncluded(column) {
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

    fileprivate static func string(_ cell: Cell) -> String {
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

    static func runs(of line: CTLine) -> [Run] {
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
