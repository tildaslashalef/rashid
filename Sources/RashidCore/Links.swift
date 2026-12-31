import Foundation

/// Finds what can be opened in a line of text.
public enum Links {
    /// The schemes that open without asking. Anything else could start a
    /// program with what the terminal shows.
    public static let safeSchemes: Set<String> = ["http", "https", "mailto"]

    /// The address around a character of a line, and where it is.
    public static func address(in text: [Character], at index: Int) -> (url: URL, range: ClosedRange<Int>)? {
        guard text.indices.contains(index), !ends(text[index]) else { return nil }
        var start = index, end = index
        while start > 0, !ends(text[start - 1]) { start -= 1 }
        while end + 1 < text.count, !ends(text[end + 1]) { end += 1 }
        // What comes before the scheme is not part of it: "(see https://…".
        let word = String(text[start...end])
        guard let scheme = word.range(of: #"(https?://|mailto:)"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        start += word.distance(from: word.startIndex, to: scheme.lowerBound)
        while end > start, isTrailing(text[end], in: text[start...end]) { end -= 1 }
        guard index >= start, index <= end, let url = URL(string: String(text[start...end])), url.scheme != nil,
              url.scheme?.lowercased() == "mailto" || url.host() != nil else { return nil }
        return (url, start...end)
    }

    /// A path around a character of a line, without the line number that
    /// compilers put after it. Whether there is such a file is for the caller.
    public static func path(in text: [Character], at index: Int) -> (path: String, range: ClosedRange<Int>)? {
        guard text.indices.contains(index), !ends(text[index]), !isAround(text[index]) else { return nil }
        var start = index, end = index
        while start > 0, !ends(text[start - 1]), !isAround(text[start - 1]) { start -= 1 }
        while end + 1 < text.count, !ends(text[end + 1]), !isAround(text[end + 1]) { end += 1 }
        while end > start, ".,;:!?،؛؟".contains(text[end]) { end -= 1 }
        guard index <= end else { return nil }
        let path = String(text[start...end]).replacing(/(:\d+){1,2}$/, with: "")
        return path.isEmpty ? nil : (path, start...end)
    }

    private static func ends(_ character: Character) -> Bool {
        character.isWhitespace || "\"'`<>|«»“”،؛؟".contains(character) || character.unicodeScalars.contains { $0.value == 0 || (0x2500...0x257F).contains($0.value) }
    }

    private static func isAround(_ character: Character) -> Bool { "()[]{}=".contains(character) }

    /// Punctuation of the sentence, not of the address.
    private static func isTrailing(_ character: Character, in text: ArraySlice<Character>) -> Bool {
        if ".,;:!?*_".contains(character) { return true }
        for (open, close) in [("(", ")"), ("[", "]"), ("{", "}")] as [(Character, Character)] where character == close {
            return text.count { $0 == open } < text.count { $0 == close }
        }
        return false
    }
}
