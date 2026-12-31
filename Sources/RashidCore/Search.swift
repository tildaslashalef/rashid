import Foundation

/// Text as search compares it: without case, accents or tashkeel, and with
/// the forms of alef, yeh and teh marbuta that people write interchangeably
/// made one.
public enum Folding {
    public static func fold(_ text: String) -> String {
        String(String.UnicodeScalarView(scalars(of: text)))
    }

    static func scalars(of text: String) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars { fold(scalar, into: &out) }
        return out
    }

    @inline(__always)
    static func fold(_ scalar: Unicode.Scalar, into out: inout [Unicode.Scalar]) {
        // Most of what a terminal shows.
        if scalar.value < 0x80 {
            out.append((0x41...0x5A).contains(scalar.value) ? Unicode.Scalar(scalar.value + 32)! : scalar)
        } else if (0x0600...0x06FF).contains(scalar.value) {
            if let letter = arabic[Int(scalar.value) - 0x0600] { out.append(letter) }
        } else {
            out += folded(scalar)
        }
    }

    /// What each character of the Arabic block becomes; nil for nothing.
    private static let arabic: [Unicode.Scalar?] = (0x0600...0x06FF).map { folded(Unicode.Scalar(UInt32($0))!).first }

    private static func folded(_ scalar: Unicode.Scalar) -> [Unicode.Scalar] {
        var found: [Unicode.Scalar] = []
        for part in String(scalar).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch part {
            // Neither a stretched line nor a joiner is typed when looking.
            case "ـ", "\u{200C}", "\u{200D}": break
            // Persian and Urdu have their own yeh, kaf and heh.
            case "ى", "ی": found.append("ي")
            case "ک": found.append("ك")
            case "ة", "ہ", "ە": found.append("ه")
            case "ٱ": found.append("ا")
            case "٠"..."٩": found.append(Unicode.Scalar(part.value - 0x0660 + 0x30)!)
            case "۰"..."۹": found.append(Unicode.Scalar(part.value - 0x06F0 + 0x30)!)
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
        needle = Folding.scalars(of: query)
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
            if text[start] == needle[0], needle.indices.allSatisfy({ text[start + $0] == needle[$0] }) {
                found.append(start..<start + needle.count)
                start += needle.count
            } else {
                start += 1
            }
        }
        return found
    }

    public func matches(in lines: [Line]) -> [Match] {
        var found: [Match] = []
        for line in lines {
            // The user typed on, and nobody waits for this any more.
            if Task.isCancelled { return [] }
            let text = Folding.scalars(of: line.text)
            for (index, range) in ranges(in: text).enumerated() {
                found.append(Match(line: line.row, occurrence: index, row: line.row + min(line.rows - 1, range.lowerBound * line.rows / max(1, text.count))))
            }
        }
        return found
    }

    /// The columns of each match in rows that make up one line, by row.
    public func columns(in rows: ArraySlice<ScreenRow>) -> [[(row: Int, columns: ClosedRange<Int>)]] {
        var text: [Unicode.Scalar] = [], places: [(row: Int, column: Int)] = []
        for row in rows.indices {
            let end = rows[row].wraps ? rows[row].cells.count : rows[row].textEnd
            for column in 0..<end where rows[row].cells[column].width != .tail {
                let value = rows[row].cells[column].scalar
                Folding.fold(value == 0 ? " " : Unicode.Scalar(value) ?? " ", into: &text)
                while places.count < text.count { places.append((row, column)) }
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
