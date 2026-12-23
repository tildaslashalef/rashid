import Foundation

/// Text as search compares it: without case, accents or tashkeel, and with
/// the forms of alef, yeh and teh marbuta that people write interchangeably
/// made one.
public enum Folding {
    public static func fold(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars { out.append(contentsOf: fold(scalar)) }
        return String(out)
    }

    static func fold(_ scalar: Unicode.Scalar) -> [Unicode.Scalar] {
        // Most of what a terminal shows.
        if scalar.value < 0x80 { return (0x41...0x5A).contains(scalar.value) ? [Unicode.Scalar(scalar.value + 32)!] : [scalar] }
        var found: [Unicode.Scalar] = []
        for part in String(scalar).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch part {
            case "ـ": break
            case "ى": found.append("ي")
            case "ة": found.append("ه")
            case "ٱ": found.append("ا")
            default:
                if part.properties.generalCategory == .nonspacingMark || Script.controlsDirection(part.value) { continue }
                found.append(part)
            }
        }
        return found
    }
}

/// Finds text in a terminal.
public struct TextSearch: Sendable {
    private let needle: [Unicode.Scalar]

    /// Nil when there is nothing to look for.
    public init?(_ query: String) {
        needle = query.unicodeScalars.flatMap(Folding.fold)
        if needle.isEmpty { return nil }
    }

    /// A line of the terminal, wrapped rows joined.
    public struct Line: Sendable {
        /// Its first row, counted from the top of the scrollback.
        public var row: Int
        public var rows: Int
        public var text: String

        public init(row: Int, rows: Int, text: String) { (self.row, self.rows, self.text) = (row, rows, text) }
    }

    public struct Match: Equatable, Sendable {
        /// The first row of its line.
        public var line: Int
        /// Which one it is of the matches in the line.
        public var occurrence: Int
        /// About the row it is on, for scrolling to it.
        public var row: Int
    }

    private func ranges(in text: [Unicode.Scalar]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        var start = 0
        while start + needle.count <= text.count {
            if text[start] == needle[0], text[start..<start + needle.count].elementsEqual(needle) {
                found.append(start..<start + needle.count)
                start += needle.count
            } else {
                start += 1
            }
        }
        return found
    }

    public func matches(in lines: [Line]) -> [Match] {
        lines.flatMap { line -> [Match] in
            let text = line.text.unicodeScalars.flatMap(Folding.fold)
            return ranges(in: text).enumerated().map { index, range in
                Match(line: line.row, occurrence: index, row: line.row + min(line.rows - 1, range.lowerBound * line.rows / max(1, text.count)))
            }
        }
    }

    /// The columns of each match in rows that make up one line, by row.
    public func columns(in rows: ArraySlice<ScreenRow>) -> [[(row: Int, columns: ClosedRange<Int>)]] {
        var text: [Unicode.Scalar] = [], places: [(row: Int, column: Int)] = []
        for row in rows.indices {
            let end = rows[row].wraps ? rows[row].cells.count : rows[row].textEnd
            for column in 0..<end where rows[row].cells[column].width != .tail {
                let value = rows[row].cells[column].scalar
                for scalar in Folding.fold(value == 0 ? " " : Unicode.Scalar(value) ?? " ") {
                    text.append(scalar)
                    places.append((row, column))
                }
            }
        }
        return ranges(in: text).map { range in
            var found: [(row: Int, columns: ClosedRange<Int>)] = []
            for place in places[range] {
                let end = place.column + (rows[place.row].cells[place.column].width == .wide ? 1 : 0)
                if let last = found.last, last.row == place.row {
                    found[found.count - 1].columns = last.columns.lowerBound...max(last.columns.upperBound, end)
                } else {
                    found.append((place.row, place.column...end))
                }
            }
            return found
        }
    }
}
