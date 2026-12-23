/// The keys typed since the cursor was last moved some other way, so that a
/// word typed on the wrong keyboard can be typed again on the right one.
///
/// Going by the keys is exact, where going by the letters is not: on some
/// Arabic keyboards two keys type لا, and so does one.
public struct TypedKeys: Sendable {
    struct Key: Equatable, Sendable {
        var code: UInt16
        var isShifted: Bool
        var text: String
        var isSpace: Bool { text == " " }
        var isRightToLeft: Bool { text.unicodeScalars.contains { Script.mayBeRightToLeft($0.value) } }
        var isMark: Bool { text.unicodeScalars.allSatisfy { Script.isMark($0.value) } }
    }

    private(set) var keys: [Key] = []
    /// Where the words begin that were typed again just now.
    private var done: Int?
    /// Enough for any line that somebody looks back over.
    private static let limit = 400

    public init() {}

    public mutating func type(_ text: String, code: UInt16, isShifted: Bool) {
        done = nil
        if keys.count == Self.limit { keys.removeFirst(Self.limit / 2) }
        keys.append(Key(code: code, isShifted: isShifted, text: text))
    }

    public mutating func clear() { (keys, done) = ([], nil) }

    /// Backspace.
    public mutating func deleteLast() {
        done = nil
        // A key can type two letters, and only one of them goes. A mark goes
        // together with its letter.
        guard let last = keys.last, last.text.unicodeScalars.count == 1, !last.isMark else { clear(); return }
        keys.removeLast()
    }

    /// The word to type again: the last one, and after that the one before.
    private var word: Range<Int>? {
        var end = done ?? keys.count
        while end > 0, keys[end - 1].isSpace { end -= 1 }
        guard end > 0 else { return nil }
        let start = keys[..<end].lastIndex(where: \.isSpace).map { $0 + 1 } ?? 0
        return start..<end
    }

    /// Whether that word is in Arabic letters, or in others from right to
    /// left, and should become Latin.
    public var isRightToLeft: Bool? { word.map { keys[$0].contains(where: \.isRightToLeft) } }

    /// What to do with the line: delete so many letters, then type a text.
    public struct Change: Equatable, Sendable {
        public var deletes: Int
        public var text: String
    }

    /// Types the word again with what each key types on another keyboard.
    public mutating func retype(on keyboard: (_ code: UInt16, _ isShifted: Bool) -> String?) -> Change? {
        guard let word, let wasRightToLeft = isRightToLeft else { return nil }
        // The word before the ones just done is in the right letters.
        if let done, done < keys.count, keys[done...].contains(where: \.isRightToLeft) == wasRightToLeft { return nil }
        let old = keys[word.lowerBound...]
        var new = keys
        for index in word {
            guard let text = keyboard(keys[index].code, keys[index].isShifted), !text.isEmpty else { return nil }
            if !wasRightToLeft, index == word.lowerBound || index == word.upperBound - 1, Self.encloses(keys[index].text), !Self.isLetter(text) { continue }
            new[index].text = text
        }
        guard new != keys else { return nil }
        // Line editors delete marks together with their letter. One at the
        // start of the word took the space before it, or goes by itself.
        var deletes = old.reduce(0) { $0 + $1.text.unicodeScalars.count { !Script.isMark($0.value) } }
        var before = ""
        if old.first?.isMark == true {
            deletes += 1
            if word.lowerBound > 0 { before = keys[word.lowerBound - 1].text }
        }
        keys = new
        done = word.lowerBound
        return Change(deletes: deletes, text: before + new[word.lowerBound...].map(\.text).joined())
    }

    /// A quote or a bracket around a word is most likely meant as it is.
    private static func encloses(_ text: String) -> Bool { text.count == 1 && "\"'`()[]{}<>".contains(text) }
    private static func isLetter(_ text: String) -> Bool { text.unicodeScalars.contains { $0.properties.isAlphabetic } }
}

extension TextDirection {
    /// Whether a text has letters that go from right to left.
    public static func isRightToLeft(_ text: String) -> Bool { text.unicodeScalars.contains { Script.mayBeRightToLeft($0.value) } }
}
