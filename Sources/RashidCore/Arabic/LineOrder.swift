import CSheenBidi

public enum TextDirection: String, Sendable, CaseIterable, Codable {
    /// From the first letter of each line, anchored to the left.
    case automatic
    /// Lines with right-to-left text start at the right edge.
    case rightToLeft
    case leftToRight
}

/// Where the cells of one row go on screen. The grid itself never changes:
/// this only says in which order its cells are drawn.
public struct RowOrder: Equatable, Sendable {
    /// The column of the grid drawn at each place, from left to right.
    public var logical: [Int]
    /// The place on screen of each column of the grid.
    public var visual: [Int]
    /// The embedding level of each column. Odd levels read right to left.
    public var levels: [UInt8]
    /// False when every cell stays where it is.
    public var isReordered: Bool
    /// In the row with the cursor, the text the cursor can move in.
    public var editing: Editing?
    /// The parts with right-to-left text. RowShape sets each as running
    /// text; everything else stays on the grid.
    public var flows: [Flow] = []

    public struct Flow: Equatable, Sendable {
        /// On screen, from left to right.
        public var places: Range<Int>
        /// Held at its right end, not its left one.
        public var startsAtRight: Bool
    }

    /// Text the arrow keys move through: an input without its prompt, or a
    /// line without its marker.
    public struct Editing: Equatable, Sendable {
        public var columns: Range<Int>
        public var isRightToLeft: Bool
    }

    public init(columns: Int) {
        logical = Array(0..<columns)
        visual = logical
        levels = Array(repeating: 0, count: columns)
        isReordered = false
    }

    @inline(__always)
    public func isRightToLeft(_ column: Int) -> Bool {
        column < levels.count && levels[column] & 1 == 1
    }
}

/// Orders the rows of a screen for display: joins wrapped rows into lines,
/// keeps columns apart, finds each part's direction, and runs the Unicode
/// Bidirectional Algorithm (UAX #9) over it.
public enum LineOrder {
    /// With arabicAtRight, a line of Arabic in the automatic direction starts
    /// at the right edge. Prompts, tables and boxes stay where they are.
    public static func order(_ screen: Screen, direction: TextDirection, arabicAtRight: Bool = false) -> [RowOrder] {
        var result: [RowOrder] = []
        result.reserveCapacity(screen.rows.count)
        var start = 0
        while start < screen.rows.count {
            var end = start
            while end + 1 < screen.rows.count, screen.rows[end].wraps { end += 1 }
            var cursor: (row: Int, column: Int)?
            if let at = screen.cursor, (start...end).contains(at.row) { cursor = (at.row - start, at.column) }
            // Text beside a picture stays where the program put it: at the
            // other edge it could be over the picture.
            let isPlaced = !screen.pictures.isEmpty && screen.hasPicture(in: start...end)
            result += order(line: Array(screen.rows[start...end]), columns: screen.columns, cursor: cursor,
                            direction: isPlaced && direction == .rightToLeft ? .automatic : direction, arabicAtRight: arabicAtRight && !isPlaced)
            start = end + 1
        }
        return result
    }

    /// The rows of one line, from its first to the one that does not wrap.
    static func order(line rows: [ScreenRow], columns: Int, cursor: (row: Int, column: Int)?, direction: TextDirection,
                      arabicAtRight: Bool = false) -> [RowOrder] {
        var orders = rows.map { RowOrder(columns: $0.cells.count) }
        guard rows.contains(where: { $0.cells.contains { Script.mayBeRightToLeft($0.scalar) } }) else { return orders }

        let text = LineText(rows: rows, cursor: cursor)
        let (parts, walls) = text.parts(direction: direction, arabicAtRight: arabicAtRight)
        let isAtRight = parts.count == 1 && parts[0].base == 1
        var levels = [UInt8](repeating: 0, count: text.scalars.count)
        var bases = [UInt8](repeating: 0, count: text.scalars.count)
        var reading = LineReading(text.scalars, typedAt: text.typedAt)
        for part in parts {
            let base = part.base ?? reading.base(of: text.withoutBox(part.range))
            let spans = reading.spans(in: part.range, base: base, findsSentences: direction == .automatic && text.isOutput(part.range))
            resolve(part.range, of: reading, base: base, spans: spans, into: &levels)
            for index in part.range { bases[index] = base }
        }

        for row in rows.indices {
            let slice = text.rowRange(row)
            guard !slice.isEmpty else { continue }
            var order = orders[row]
            for part in parts {
                let range = part.range.clamped(to: slice)
                guard !range.isEmpty else { continue }
                reorder(range, levels: &levels, base: bases[range.lowerBound], text: text,
                        endsRow: range.upperBound == slice.upperBound, into: &order)
                if levels[range].contains(where: { $0 & 1 == 1 }) || text.scalars[range].contains(where: Script.isArabicDigit) {
                    let end = text.columns[range.upperBound - 1] + text.widths[range.upperBound - 1]
                    order.flows.append(.init(places: text.columns[range.lowerBound]..<end, startsAtRight: isAtRight))
                }
            }
            if isAtRight { anchorRight(&order, end: text.columns[slice.upperBound - 1] + text.widths[slice.upperBound - 1]) }
            for (visual, logical) in order.logical.enumerated() { order.visual[logical] = visual }
            order.isReordered = order.levels.contains { $0 != 0 } || order.logical != order.visual
            if let cursor, cursor.row == row {
                order.editing = text.editing(row: row, column: cursor.column, walls: walls, bases: bases)
            }
            orders[row] = order
        }
        return orders
    }

    // MARK: Levels

    /// UAX #9 up to rule I2, for one part. Its spans are each one letter to
    /// the text around them, and then take their own order in that place, as
    /// rule HL4 allows.
    private static func resolve(_ range: Range<Int>, of reading: LineReading, base: UInt8, spans: [ReadingSpan], into levels: inout [UInt8]) {
        var scalars = Array(reading.scalars[range])
        for span in spans { for index in span.range { scalars[index - range.lowerBound] = span.placeholder } }
        resolve(scalars, base: base, into: &levels, at: range.lowerBound)
        for span in spans {
            let outer = levels[span.range.lowerBound]
            resolve(span.range, of: reading, base: span.base, spans: span.spans, into: &levels)
            for index in span.range { levels[index] += outer - span.base }
        }
    }

    private static func resolve(_ scalars: [UInt32], base: UInt8, into levels: inout [UInt8], at start: Int) {
        scalars.withUnsafeBufferPointer { buffer in
            var sequence = SBCodepointSequence(stringEncoding: SBStringEncoding(SBStringEncodingUTF32),
                                               stringBuffer: UnsafeRawPointer(buffer.baseAddress!), stringLength: SBUInteger(buffer.count))
            guard let algorithm = SBAlgorithmCreate(&sequence) else { return }
            defer { SBAlgorithmRelease(algorithm) }
            guard let paragraph = SBAlgorithmCreateParagraph(algorithm, 0, SBUInteger(buffer.count), base) else { return }
            defer { SBParagraphRelease(paragraph) }
            let count = min(buffer.count, Int(SBParagraphGetLength(paragraph)))
            if let resolved = SBParagraphGetLevelsPtr(paragraph) {
                for index in 0..<count { levels[start + index] = resolved[index] }
            }
        }
    }

    // MARK: Order

    /// Rules L1 and L2 for the part of a row in range.
    private static func reorder(_ range: Range<Int>, levels: inout [UInt8], base: UInt8, text: LineText, endsRow: Bool,
                                into order: inout RowOrder) {
        // L1: spaces at the end of a row take the part's own direction.
        var end = range.upperBound
        if endsRow {
            while end > range.lowerBound, text.scalars[end - 1] == 0x20 {
                end -= 1
                levels[end] = base
            }
        }
        // A wide character is one unit, so that its two halves stay together.
        var units: [(columns: Range<Int>, level: UInt8)] = []
        var index = range.lowerBound
        while index < range.upperBound {
            let first = text.columns[index]
            units.append((first..<(first + text.widths[index]), levels[index]))
            index += 1
        }
        // L2: from the highest level down to 1, reverse what is at or above it.
        let highest = units.map(\.level).max() ?? 0
        if highest > 0 {
            for level in stride(from: highest, through: 1, by: -1) {
                var start = 0
                while start < units.count {
                    guard units[start].level >= level else { start += 1; continue }
                    var stop = start
                    while stop < units.count, units[stop].level >= level { stop += 1 }
                    units[start..<stop].reverse()
                    start = stop
                }
            }
        }
        var place = text.columns[range.lowerBound]
        for unit in units {
            for column in unit.columns where column < order.logical.count && place < order.logical.count {
                order.logical[place] = column
                order.levels[column] = unit.level
                place += 1
            }
        }
    }

    /// Moves a row's text to the right edge, its empty cells to the left.
    private static func anchorRight(_ order: inout RowOrder, end: Int) {
        guard end < order.logical.count else { return }
        order.logical = Array(order.logical[end...]) + Array(order.logical[..<end])
        let shift = order.logical.count - end
        order.flows = order.flows.map { .init(places: $0.places.lowerBound + shift..<$0.places.upperBound + shift, startsAtRight: $0.startsAtRight) }
    }
}

/// A line's characters, one for each cell, with the rows joined.
struct LineText {
    struct Part {
        var range: Range<Int>
        /// 0 or 1, or nil to take it from the first letter.
        var base: UInt8?
    }

    private(set) var scalars: [UInt32] = []
    /// The column of each character in its own row.
    private(set) var columns: [Int] = []
    private(set) var widths: [Int] = []
    private var roles: [Cell.Role] = []
    private var colors: [RGB?] = []
    private var rowStarts: [Int] = []
    /// The place kept for the next letter, after the text being typed.
    private(set) var typedAt: Int?
    private let hasCursor: Bool

    init(rows: [ScreenRow], cursor: (row: Int, column: Int)?) {
        hasCursor = cursor != nil
        for (number, row) in rows.enumerated() {
            rowStarts.append(scalars.count)
            var end = row.wraps ? row.cells.count : row.textEnd
            var typing = false
            if !row.wraps, let last = row.cells.lastIndex(where: { $0.role == .input && $0.scalar != 0 }), last + 1 >= end, last + 1 < row.cells.count {
                // An input always keeps a place for the next letter, so that
                // the text stays still while the cursor moves through it.
                end = last + 2
                typing = true
            } else if let cursor, cursor.row == number, !row.wraps, cursor.column >= end, cursor.column < row.cells.count,
               end > 0 || row.continues, row.cells[end..<cursor.column].allSatisfy({ $0.scalar == 0x20 }) {
                // The cursor comes right after the text: it is where the next
                // letter goes, so it takes a place in the line.
                end = cursor.column + 1
                typing = true
            }
            var place: Int?
            if let cursor, cursor.row == number, !typing { place = Self.placeInBox(row, cursor: cursor.column) }
            for column in 0..<end where row.cells[column].width != .tail {
                if column == place { typedAt = scalars.count }
                let cell = row.cells[column]
                scalars.append(cell.scalar == 0 ? 0x20 : cell.scalar)
                columns.append(column)
                widths.append(cell.width == .wide && column + 1 < row.cells.count ? 2 : 1)
                roles.append(cell.role)
                colors.append(cell.foreground)
            }
            if typing {
                typedAt = scalars.count - 1
                if scalars.count > 1 { roles[scalars.count - 1] = roles[scalars.count - 2] }
            }
        }
        rowStarts.append(scalars.count)
        placeCursor()
    }

    /// Where the next letter goes in a row between two vertical rules, as an
    /// input in a box has them.
    private static func placeInBox(_ row: ScreenRow, cursor: Int) -> Int? {
        let cells = row.cells, end = row.textEnd
        guard end > 2, let left = cells.firstIndex(where: { !$0.isBlank }), left < cursor, cursor < end - 1,
              Script.isColumnRule(cells[left].scalar), Script.isColumnRule(cells[end - 1].scalar),
              let last = cells[(left + 1)..<(end - 1)].lastIndex(where: { !$0.isBlank }),
              !cells[(left + 1)...last].contains(where: { Script.isColumnRule($0.scalar) }) else { return nil }
        let after = last + (cells[last].width == .wide ? 2 : 1)
        // Farther than a few spaces, the cursor isn't after this text.
        guard cursor - after <= 3, after < end - 1 else { return nil }
        return max(after, cursor)
    }

    func rowRange(_ row: Int) -> Range<Int> { rowStarts[row]..<rowStarts[row + 1] }

    /// What a program printed, as far as the shell says.
    func isOutput(_ range: Range<Int>) -> Bool { range.first.map { roles[$0] == .output } ?? false }

    /// The cursor after the text continues in the direction of the last
    /// letter: after Arabic, the next one appears to its left.
    private mutating func placeCursor() {
        guard let end = typedAt else { return }
        var index = end - 1
        while index >= 0 {
            switch Script.strength(scalars[index]) {
            case .right: scalars[end] = 0x200F; return
            case .left: scalars[end] = 0x200E; return
            // After a quotation, the direction is the one from before it.
            case .none: index = (opening(of: index) ?? index) - 1
            }
        }
    }

    /// Where the quotation or bracket that a character closes begins.
    private func opening(of index: Int) -> Int? {
        let closing = scalars[index]
        let pairs: [UInt32: UInt32] = [0x29: 0x28, 0x5D: 0x5B, 0x7D: 0x7B, 0xBB: 0xAB, 0x201D: 0x201C, 0x2019: 0x2018]
        if let open = pairs[closing] {
            var depth = 0
            for at in stride(from: index, through: 0, by: -1) {
                if scalars[at] == closing { depth += 1 } else if scalars[at] == open { depth -= 1 }
                if depth == 0 { return at }
            }
            return nil
        }
        guard [0x22, 0x27, 0x60].contains(closing) else { return nil }
        let before = scalars[..<index].indices.filter { scalars[$0] == closing && roles[$0] == roles[index] }
        return before.count % 2 == 1 ? before.last : nil
    }

    /// The parts of the line that are ordered on their own, and the walls
    /// between them that the cursor does not cross.
    func parts(direction: TextDirection, arabicAtRight: Bool) -> (parts: [Part], walls: [Int]) {
        let first = scalars.firstIndex { $0 != 0x20 } ?? 0
        var cuts: [Int] = []
        var columnsApart = false
        let last = typedAt == scalars.count - 1 ? scalars.count - 1 : scalars.count
        var index = first
        while index < last {
            let scalar = scalars[index]
            if Script.isColumnRule(scalar) || (scalar == 0x7C && isAlone(index)) {
                cuts += [index, index + 1]
                columnsApart = columnsApart || scalar != 0x7C
            } else if scalar == 0x20 {
                var end = index
                while end < last, scalars[end] == 0x20 { end += 1 }
                if end - index >= 2, end < last, end != typedAt {
                    cuts += [index, end]
                    columnsApart = true
                }
                index = end
                continue
            }
            index += 1
        }

        let place = placeEnd(from: first)
        if let place { cuts.append(place) }

        var walls = walls(from: first, columnsApart: columnsApart)
        if !columnsApart, direction == .rightToLeft || (arabicAtRight && direction == .automatic && cuts.isEmpty && isArabicLine(from: first)) {
            return ([Part(range: 0..<scalars.count, base: 1)], walls)
        }
        // What is in a box has its own direction, as a line has.
        let boxed = boxed(from: first, cuts: cuts)
        var marker = 0
        if let boxed {
            marker = markerEnd(from: boxed.lowerBound, isIndented: false).map { min($0, boxed.upperBound) } ?? boxed.lowerBound
            walls = Array(Set(walls + [boxed.lowerBound, marker, boxed.upperBound])).sorted()
        }

        var starts = Set(cuts)
        starts.formUnion(walls)
        if first > 0 { starts.insert(first) }

        let edges = ([0] + starts.filter { $0 > 0 && $0 < scalars.count }.sorted() + [scalars.count])
        let base: UInt8? = direction == .leftToRight || columnsApart ? 0 : nil
        let parts = zip(edges, edges.dropFirst()).map { start, end in
            if let boxed, boxed.contains(start), start >= marker {
                return Part(range: start..<end, base: direction == .leftToRight ? 0 : direction == .rightToLeft ? 1 : nil)
            }
            return Part(range: start..<end, base: roles[start] == .prompt || start < place ?? 0 ? 0 : base)
        }
        return (parts, walls)
    }

    /// A line of output whose first letter is Arabic.
    private func isArabicLine(from first: Int) -> Bool {
        let text = scalars[(box(from: first)?.upperBound ?? first)...]
        guard roles.allSatisfy({ $0 == .output }), text.first(where: { Script.strength($0) != .none }).map(Script.strength) == .right else { return false }
        // An input stays at its marker, and a line number in its column.
        guard markerEnd(from: first) != nil else { return true }
        return !hasCursor && !Script.isNumber(scalars[first])
    }

    /// The text of a line that starts with a vertical rule and has at most
    /// one more, at its end: one text in a box, not a table.
    private func boxed(from first: Int, cuts: [Int]) -> Range<Int>? {
        let rules = scalars.indices.filter { Script.isColumnRule(scalars[$0]) }
        guard let left = rules.first, left == first, rules.count <= 2,
              let last = scalars.lastIndex(where: { $0 != 0x20 && !Script.isMarkOfDirection($0) }), rules.count == 1 || rules[1] == last else { return nil }
        let inside = (left + 1)..<(rules.count == 2 ? last : scalars.count)
        guard let start = inside.first(where: { scalars[$0] != 0x20 }), let end = inside.last(where: { scalars[$0] != 0x20 }),
              !cuts.contains(where: { $0 > start && $0 <= end }) else { return nil }
        return start..<(end + 1)
    }

    /// Where a prompt ends and what is typed after it starts, and where a
    /// line's marker ends. The cursor does not move across these.
    private func walls(from first: Int, columnsApart: Bool) -> [Int] {
        var walls = (1..<max(1, scalars.count)).filter { roles[$0 - 1] != roles[$0] }
        if walls.isEmpty, !columnsApart, let marker = markerEnd(from: first) { walls.append(marker) }
        return walls
    }

    func editing(row: Int, column: Int, walls: [Int], bases: [UInt8]) -> RowOrder.Editing? {
        let slice = rowRange(row)
        guard let at = slice.last(where: { columns[$0] <= column }) else { return nil }
        let start = max(slice.lowerBound, walls.last { $0 <= at } ?? 0)
        let end = min(slice.upperBound, walls.first { $0 > at } ?? scalars.count)
        guard start < end else { return nil }
        // One more place after the last letter, where the next one goes.
        let last = columns[end - 1] + widths[end - 1]
        return RowOrder.Editing(columns: columns[start]..<(end == scalars.count && typedAt == nil ? last + 1 : last), isRightToLeft: bases[at] == 1)
    }

    private func isAlone(_ index: Int) -> Bool {
        index > 0 && scalars[index - 1] == 0x20 && index + 1 < scalars.count && scalars[index + 1] == 0x20
    }

    /// The end of a place in a file, as grep -n and compilers put it before
    /// a text: "name.swift:12:", "name.swift:12:5:".
    private func placeEnd(from first: Int) -> Int? {
        guard roles.allSatisfy({ $0 == .output }), let colon = scalars[first...].firstIndex(where: { $0 == 0x3A || $0 == 0x20 }), scalars[colon] == 0x3A else { return nil }
        // A name with an extension, so that a time or a field isn't taken for it.
        let name = scalars[first..<colon]
        guard let dot = name.lastIndex(of: 0x2E), dot > first, (1...8).contains(colon - dot - 1), name[(dot + 1)...].allSatisfy({ $0 < 0x80 && Script.strength($0) == .left || (0x30...0x39).contains($0) }),
              name[(dot + 1)...].contains(where: { Script.strength($0) == .left }) else { return nil }
        var end: Int?
        var index = colon + 1
        while let next = scalars[index...].firstIndex(where: { !(0x30...0x39).contains($0) }), next > index, scalars[next] == 0x3A {
            index = next + 1
            end = index
        }
        return end.flatMap { $0 < scalars.count ? $0 : nil }
    }

    /// The box of a task and what is before it: "[x]", "- [ ]", "2. [x]".
    /// What is in it says how far the task is, nothing about its text.
    private func box(from first: Int) -> Range<Int>? {
        var index = first
        while index < scalars.count, (0x30...0x39).contains(scalars[index]) { index += 1 }
        // -, *, + and •, or a number with . or )
        let signs: Set<UInt32> = index > first ? [0x2E, 0x29] : [0x2D, 0x2A, 0x2B, 0x2022]
        if index < scalars.count, signs.contains(scalars[index]) { index += 1 }
        if index > first {
            guard index < scalars.count, scalars[index] == 0x20 else { return nil }
            index += 1
        }
        guard index + 3 < scalars.count, scalars[index] == 0x5B, scalars[index + 2] == 0x5D, scalars[index + 3] == 0x20 else { return nil }
        let sign = scalars[index + 1]
        guard sign == 0x78 || sign == 0x58 || Script.strength(sign) == .none && !Script.isNumber(sign) else { return nil }
        return first..<index + 3
    }

    /// What the direction of a part is taken from.
    func withoutBox(_ range: Range<Int>) -> Range<Int> {
        guard let first = range.first(where: { scalars[$0] != 0x20 }), let box = box(from: first), box.upperBound < range.upperBound else { return range }
        return box.upperBound..<range.upperBound
    }

    /// The end of a leading marker and its space: "❯ ", "> ", "● ", "- ",
    /// "- [x] ".
    private func markerEnd(from first: Int, isIndented: Bool? = nil) -> Int? {
        if !Script.isNumber(scalars[first]), let box = box(from: first) { return box.upperBound + 1 }
        var index = first
        // A line number, as editors and pagers show: set in from the edge,
        // or in another colour than the text. "5 منتجات" is neither.
        while index < scalars.count, (0x30...0x39).contains(scalars[index]) { index += 1 }
        if index > first {
            guard index + 1 < scalars.count, scalars[index] == 0x20, isIndented ?? (first > 0) || colors[first] != colors[index + 1] else { return nil }
            return index + 1
        }
        while index < scalars.count, scalars[index] != 0x20 {
            let scalar = scalars[index]
            if Script.strength(scalar) != .none || Script.isNumber(scalar) || index - first >= 3 { return nil }
            index += 1
        }
        guard index > first, index < scalars.count else { return nil }
        return index + 1
    }
}
