import Foundation

/// Text from the terminal as a page to read: the lines that a program broke
/// at its width are paragraphs again, lists have their markers apart, and
/// what stands in columns keeps them.
public struct Page: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph
        case item(marker: String)
        /// Code, tables, drawings: every line as it is.
        case fixed
    }

    /// A stretch that is read against its paragraph, or on its own in it,
    /// such as a path between Arabic words.
    public struct Stretch: Equatable, Sendable {
        /// In UTF-16, as text views count.
        public var range: NSRange
        public var isRightToLeft: Bool
    }

    public struct Part: Equatable, Sendable {
        public var kind: Kind
        public var text: String
        /// How deep it is in lists, from 0.
        public var level: Int
        /// An empty line comes before it.
        public var isApart: Bool
        public var isRightToLeft = false
        public var stretches: [Stretch] = []
        /// The texts in the columns of a fixed part with Arabic in it. Each
        /// is ordered on its own, so that the columns keep their places.
        public var columns: [NSRange] = []
    }

    public private(set) var parts: [Part] = []

    /// Longer text than this is cut: nobody reads a log of a million lines
    /// as a page.
    static let longest = 400_000
    public private(set) var isCut = false

    public var isEmpty: Bool { parts.isEmpty }

    public init(_ text: String) {
        let kept = text.prefix(Self.longest)
        isCut = kept.endIndex != text.endIndex
        let lines = kept.split(separator: "\n", omittingEmptySubsequences: false).map(Line.init)
        let margin = lines.lazy.filter { !$0.isBlank }.map(\.indent).min() ?? 0
        var isApart = false, isFenced = false
        /// The list items around the line: where each marker and its text are.
        var items: [(marker: Int, text: Int)] = []
        var open: [Line] = [], openKind = Kind.paragraph, openIsApart = false

        func close() {
            guard !open.isEmpty else { return }
            for (index, text) in Self.joined(open).enumerated() {
                add(Part(kind: index == 0 ? openKind : .paragraph, text: text, level: items.count, isApart: index == 0 && openIsApart))
            }
            open = []
        }
        func fix(_ line: Line, from column: Int) {
            close()
            let text = String(repeating: " ", count: max(0, line.indent - column)) + line.text
            if let last = parts.last, last.kind == .fixed, !isApart || isFenced {
                parts[parts.count - 1].text += (isApart ? "\n\n" : "\n") + text
            } else {
                add(Part(kind: .fixed, text: text, level: items.count, isApart: isApart))
            }
            isApart = false
        }

        for line in lines {
            if line.isBlank { close(); isApart = !parts.isEmpty; continue }
            if isFenced, !line.text.hasPrefix("```") { fix(line, from: items.last?.text ?? margin); continue }
            // Back out of the items it isn't under.
            if line.marker == nil, let last = items.last, line.indent < last.text {
                close()
                items.removeAll { line.indent < $0.text }
            }
            if line.text.hasPrefix("```") { close(); isFenced.toggle(); isApart = !parts.isEmpty; continue }
            if let marker = line.marker {
                close()
                items.removeAll { $0.marker >= line.indent }
                items.append((line.indent, line.indent + marker.width))
                (open, openKind, openIsApart, isApart) = ([marker.rest], .item(marker: marker.text), isApart, false)
                continue
            }
            if line.isInColumns || line.indent - (items.last?.text ?? margin) >= 4 { fix(line, from: items.last?.text ?? margin); continue }
            if open.isEmpty { (openKind, openIsApart, isApart) = (.paragraph, isApart, false) }
            open.append(line)
        }
        close()
        for index in parts.indices where parts[index].kind == .fixed { parts[index].columns = Self.columns(parts[index].text) }
    }

    private mutating func add(_ part: Part) {
        var part = part
        if part.kind != .fixed { (part.isRightToLeft, part.stretches) = Self.reading(part.text) }
        parts.append(part)
    }

    // MARK: Lines

    private struct Line {
        var indent: Int
        var text: Substring
        var width: Int

        init(_ line: Substring) {
            let start = line.firstIndex { $0 != " " } ?? line.endIndex
            indent = line.distance(from: line.startIndex, to: start)
            text = line[start...]
            while text.last == " " || text.last == "\r" { text.removeLast() }
            width = Page.width(text)
        }

        var isBlank: Bool { text.isEmpty }
        var firstWord: Substring { text.prefix { $0 != " " } }

        /// Two or more spaces inside, a tab, or parts of a box.
        var isInColumns: Bool {
            text.contains("  ") || text.contains("\t") || text.contains(" | ") || text.unicodeScalars.contains { (0x2500...0x259F).contains($0.value) }
        }

        /// A sign or a number that starts an item of a list.
        var marker: (text: String, width: Int, rest: Line)? {
            let word = firstWord
            guard word.endIndex != text.endIndex, let last = word.last else { return nil }
            let digits = word.dropLast()
            let isNumber = ".)-".contains(last) && (1...3).contains(digits.count) && digits.unicodeScalars.allSatisfy { Script.isNumber($0.value) }
            guard isNumber || (word.count == 1 && "-*+•‣◦▪●○–—·⏺".contains(last)) else { return nil }
            let rest = Line(text[word.endIndex...])
            guard !rest.isInColumns else { return nil }
            return (String(word), word.count + rest.indent, rest)
        }

        /// Looks like one of many records, not like the middle of a sentence.
        func isRecord(after previous: Line) -> Bool {
            firstWord == previous.firstWord || "[/{<$#".contains(text.first ?? " ") || text.prefix(4).allSatisfy(\.isNumber)
        }
    }

    /// Cells it takes on the grid, near enough.
    private static func width(_ text: Substring) -> Int {
        text.unicodeScalars.reduce(0) { sum, scalar in
            let value = scalar.value
            if value >= 0x300, Script.isMark(value) { return sum }
            return sum + ((0x1100...0x115F).contains(value) || (0x2E80...0xD7FF).contains(value) || (0x1F300...0x1FAFF).contains(value) ? 2 : 1)
        }
    }

    /// Lines without a break between them. They are one paragraph when each
    /// was broken because its next word had no room; a line that ends
    /// earlier has to end a sentence. Otherwise they are a list of some
    /// kind, and stay as they are.
    private static func joined(_ lines: [Line]) -> [String] {
        let apart = lines.map { String($0.text) }
        let limit = lines.map(\.width).max() ?? 0
        guard lines.count > 1, limit >= 40 else { return apart }
        var out = [apart[0]]
        for (previous, line) in zip(lines, lines.dropFirst()) {
            if line.isRecord(after: previous) { return apart }
            if previous.width + 1 + width(line.firstWord) > limit, previous.text.contains(" ") {
                out[out.count - 1] += " " + line.text
            } else if ".:!?؟…".contains(previous.text.last ?? " ") {
                out.append(String(line.text))
            } else { return apart }
        }
        return out
    }

    // MARK: Direction

    private static func columns(_ text: String) -> [NSRange] {
        guard text.unicodeScalars.contains(where: { Script.mayBeRightToLeft($0.value) }) else { return [] }
        let gaps = text.matches(of: #/ *[\u{2500}-\u{259F}]+ *|  +| \| |\t|\n/#).map(\.range)
        let starts = [text.startIndex] + gaps.map(\.upperBound), ends = gaps.map(\.lowerBound) + [text.endIndex]
        return zip(starts, ends).filter { $0 < $1 }.map { NSRange($0..<$1, in: text) }
    }

    /// A paragraph goes the way that most of its words do. Which parts of it
    /// are read as one is what the terminal decides for a line.
    private static func reading(_ text: String) -> (isRightToLeft: Bool, stretches: [Stretch]) {
        var right = 0, left = 0
        for word in text.unicodeScalars.split(separator: " ") {
            switch word.lazy.map({ Script.strength($0.value) }).first(where: { $0 != .none }) {
            case .right: right += 1
            case .left: left += 1
            default: break
            }
        }
        guard right > 0 else { return (false, []) }
        let isRightToLeft = right >= left
        let scalars = Array(text.unicodeScalars)
        var offsets = [0]
        offsets.reserveCapacity(scalars.count + 1)
        for scalar in scalars { offsets.append(offsets.last! + UTF16.width(scalar)) }
        var reading = LineReading(scalars.map(\.value), typedAt: nil)
        let found = reading.spans(in: 0..<scalars.count, base: isRightToLeft ? 1 : 0, findsSentences: true)
        // The outer ones first.
        return (isRightToLeft, found.flatMap { [$0] + $0.spans }.map { span in
            let start = offsets[span.range.lowerBound]
            return Stretch(range: NSRange(location: start, length: offsets[span.range.upperBound] - start), isRightToLeft: span.kind == .sentence)
        })
    }
}
