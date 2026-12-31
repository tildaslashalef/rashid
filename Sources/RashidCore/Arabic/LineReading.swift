/// A stretch of a line that is read on its own, whatever is around it.
struct ReadingSpan {
    enum Kind {
        /// From left to right, and stands in its line as a Latin word does:
        /// a path, an option, a name with signs.
        case word
        /// From left to right, and stands in its line as a number does.
        case number
        /// From right to left.
        case sentence
    }

    var range: Range<Int>
    var kind: Kind
    var spans: [ReadingSpan] = []

    /// The level its own text starts from, before it takes its place.
    var base: UInt8 { kind == .sentence ? 1 : 0 }

    /// The letter that stands for all of it while the text around it is
    /// ordered.
    var placeholder: UInt32 { switch kind { case .word: 0x41; case .number: 0x31; case .sentence: 0x0627 } }
}

/// Finds the stretches of a line that UAX #9 alone would take apart, because
/// it knows letters but not words: paths, options, dates, quotations, and an
/// Arabic sentence in a line that starts in English. The rules only ever
/// join what they are sure of; a line with a structure of its own, such as
/// JSON or a log with fields, keeps it.
struct LineReading {
    /// The line, with the separators of paths turned into Latin letters, so
    /// that they keep the names around them in order.
    private(set) var scalars: [UInt32]
    /// Where the next letter goes, in the line being typed.
    private let typedAt: Int?

    init(_ scalars: [UInt32], typedAt: Int?) { (self.scalars, self.typedAt) = (scalars, typedAt) }

    // MARK: Words

    private enum Script { case arabic, latin, number, symbol }

    /// What is between two spaces, or longer when a quotation or brackets
    /// with Arabic in them hold it together.
    private struct Word {
        var range: Range<Int>
        var script: Script
        var enclosures: [Enclosure]
        var arabic = 0, latin = 0
        /// The words before it, or after it, belong to something else.
        var stopsBefore = false, stopsAfter = false

        /// It can stand between the words of an Arabic sentence.
        var isPlain: Bool { (script == .latin || script == .number) && !stopsBefore && !stopsAfter }
    }

    /// The inside of a quotation or of brackets.
    private struct Enclosure {
        var content: Range<Int>
        var isQuotation: Bool
        /// With its marks.
        var whole: Range<Int>
    }

    private static let closers: [UInt32: UInt32] = [0x28: 0x29, 0x5B: 0x5D, 0x7B: 0x7D, 0xAB: 0xBB, 0x201C: 0x201D]
    private static let openers = Dictionary(uniqueKeysWithValues: closers.map { ($1, $0) })
    private static let quotes: Set<UInt32> = [0x22, 0x27, 0x60]
    /// - & + / . ... ! ?
    private static let sentenceSigns: Set<[UInt32]> = [[0x2D], [0x26], [0x2B], [0x2F], [0x2E], [0x2E, 0x2E, 0x2E], [0x21], [0x3F]]
    private static func isQuotation(_ scalar: UInt32) -> Bool { quotes.contains(scalar) || scalar == 0xAB || scalar == 0x201C }

    private static func isDigit(_ scalar: UInt32) -> Bool { (0x30...0x39).contains(scalar) }
    private static func isLetter(_ scalar: UInt32) -> Bool { (0x41...0x5A).contains(scalar) || (0x61...0x7A).contains(scalar) }
    private static func strength(_ scalar: UInt32) -> RashidCore.Script.Strength {
        RashidCore.Script.isMarkOfDirection(scalar) ? .none : RashidCore.Script.strength(scalar)
    }

    private func has(_ range: Range<Int>, _ test: (UInt32) -> Bool) -> Bool { scalars[range].contains(where: test) }
    private func hasArabic(_ range: Range<Int>) -> Bool { has(range) { Self.strength($0) == .right } }

    /// 1 when the first letter is Arabic.
    func base(of range: Range<Int>) -> UInt8 {
        scalars[range].first { Self.strength($0) != .none }.map(Self.strength) == .right ? 1 : 0
    }

    private func enclosure(at start: Int, in range: Range<Int>) -> Enclosure? {
        let open = scalars[start]
        var close: Int?
        if Self.quotes.contains(open) {
            // An apostrophe inside a word opens nothing.
            guard start == range.lowerBound || [0x20, 0x3D, 0x28, 0x5B, 0x7B, 0x3A, 0x2C].contains(scalars[start - 1]) else { return nil }
            close = (start + 1..<range.upperBound).first { scalars[$0] == open && scalars[$0 - 1] != 0x5C }
        } else if let closer = Self.closers[open] {
            var depth = 0
            close = (start..<range.upperBound).first { index in
                if scalars[index] == open { depth += 1 } else if scalars[index] == closer { depth -= 1 }
                return depth == 0
            }
        } else {
            return nil
        }
        if let close { return Enclosure(content: start + 1..<close, isQuotation: Self.isQuotation(open), whole: start..<close + 1) }
        // The end of a quotation being typed is still to come.
        guard Self.isQuotation(open), let typedAt, range.contains(typedAt), typedAt > start else { return nil }
        return Enclosure(content: start + 1..<range.upperBound, isQuotation: true, whole: start..<range.upperBound)
    }

    private func words(in range: Range<Int>) -> [Word] {
        var words: [Word] = []
        var index = range.lowerBound
        while index < range.upperBound {
            guard scalars[index] != 0x20 else { index += 1; continue }
            let start = index
            var enclosures: [Enclosure] = []
            while index < range.upperBound, scalars[index] != 0x20 || index > start && scalars[index - 1] == 0x5C {
                if let found = enclosure(at: index, in: range) {
                    if hasArabic(found.content) { enclosures.append(found); index = found.whole.upperBound; continue }
                    if isCode(found, in: start) { index = found.whole.upperBound; continue }
                    // So that its closing mark opens nothing.
                    if Self.quotes.contains(scalars[index]), !has(found.content, { $0 == 0x20 }) { index = found.whole.upperBound; continue }
                }
                index += 1
            }
            words.append(word(start..<index, enclosures))
        }
        return words
    }

    /// Brackets that belong to the name before them, as in "foo(a, b)" and
    /// "items[a, b]", or that a link's address follows: "[a guide](https://…)".
    private func isCode(_ enclosure: Enclosure, in start: Int) -> Bool {
        guard !enclosure.isQuotation else { return false }
        let open = enclosure.whole.lowerBound, end = enclosure.whole.upperBound
        if scalars[open] == 0x5B, end < scalars.count, scalars[end] == 0x28 { return true }
        guard open > start else { return false }
        let before = scalars[open - 1]
        return Self.isLetter(before) || Self.isDigit(before) || [0x5F, 0x29, 0x5D, 0x3E].contains(before)
    }

    private func word(_ range: Range<Int>, _ enclosures: [Enclosure]) -> Word {
        var word = Word(range: range, script: .symbol, enclosures: enclosures)
        if hasArabic(range) { word.script = .arabic } else if has(range, { Self.strength($0) == .left }) { word.script = .latin } else if has(range, RashidCore.Script.isNumber) { word.script = .number }
        var others = 0
        if enclosures.isEmpty {
            word.arabic = word.script == .arabic ? 1 : 0
            word.latin = word.script == .latin ? 1 : 0
        } else {
            for part in scalars[range].split(separator: 0x20) {
                if part.contains(where: { Self.strength($0) == .right }) { word.arabic += 1 } else if part.contains(where: { Self.strength($0) == .left }) { word.latin += 1; others += 1 } else { others += 1 }
            }
        }

        // What is outside of its quotations and brackets.
        var outside: [UInt32] = []
        var index = range.lowerBound
        while index < range.upperBound {
            if let enclosure = enclosures.first(where: { $0.whole.lowerBound == index }) { index = enclosure.whole.upperBound; continue }
            if !RashidCore.Script.isMarkOfDirection(scalars[index]) { outside.append(scalars[index]) }
            index += 1
        }
        // A field, an address, or fields in brackets.
        if outside.contains(where: { [0x3D, 0x7C, 0x40].contains($0) }) || Self.hasScheme(outside) || others > word.arabic && !enclosures.isEmpty {
            word.stopsBefore = true
            word.stopsAfter = true
        }
        if let last = outside.last, [0x3A, 0x2C, 0x3B].contains(last) { word.stopsAfter = true }
        // "//", "=>", "&&": code, not a sign between the words of a sentence.
        if word.script == .symbol, outside.allSatisfy({ $0 < 0x80 }), !outside.isEmpty, !Self.sentenceSigns.contains(outside) {
            word.stopsBefore = true
            word.stopsAfter = true
        }
        for (open, close) in Self.closers {
            let difference = outside.count { $0 == open } - outside.count { $0 == close }
            if difference > 0 { word.stopsBefore = true } else if difference < 0 { word.stopsAfter = true }
        }
        for quote in [0x22, 0x60] as [UInt32] where outside.count(where: { $0 == quote }) % 2 == 1 {
            if outside.first == quote { word.stopsBefore = true } else { word.stopsAfter = true }
        }
        return word
    }

    private static func hasScheme(_ text: some Collection<UInt32>) -> Bool {
        let text = Array(text)
        guard text.count > 3 else { return false }
        return (1..<text.count - 2).contains { text[$0] == 0x3A && text[$0 + 1] == 0x2F && text[$0 + 2] == 0x2F && isLetter(text[$0 - 1]) }
    }

    /// A word without the brackets and quotation marks around it, and the
    /// punctuation of the sentence after it.
    private func core(_ range: Range<Int>) -> Range<Int> {
        var (start, end) = (range.lowerBound, range.upperBound)
        while end > start, RashidCore.Script.isMarkOfDirection(scalars[end - 1]) { end -= 1 }
        while start < end {
            let last = scalars[end - 1], first = scalars[start]
            if [0x2E, 0x2C, 0x3A, 0x3B, 0x21, 0x3F, 0x061F, 0x060C, 0x061B, 0x2026].contains(last) { end -= 1; continue }
            if end - start > 1, Self.closers[first] == last || Self.quotes.contains(first) && first == last { start += 1; end -= 1; continue }
            func count(_ scalar: UInt32) -> Int { scalars[start..<end].count { $0 == scalar } }
            if let open = Self.openers[last], count(open) < count(last) { end -= 1; continue }
            if let close = Self.closers[first], count(close) < count(first) { start += 1; continue }
            if Self.quotes.contains(first), count(first) == 1 { start += 1; continue }
            if Self.quotes.contains(last), count(last) == 1 { end -= 1; continue }
            break
        }
        return start..<max(start, end)
    }

    // MARK: Finding them

    /// The spans of a part of the line that starts from a level. Sentences
    /// are looked for in what programs print, not in what is being typed,
    /// where the words would jump as the sentence grows.
    mutating func spans(in range: Range<Int>, base: UInt8, findsSentences: Bool) -> [ReadingSpan] {
        guard hasArabic(range) else { return [] }
        let words = words(in: range)
        if base == 1 { return words.flatMap { inArabic($0, findsSentences: findsSentences) } }
        guard findsSentences else { return words.flatMap { inEnglish($0, findsSentences: false) } }

        var found: [ReadingSpan] = []
        var index = 0
        while index < words.count {
            guard words[index].script == .arabic else {
                if let span = plain(words[index]) { found.append(span) }
                index += 1
                continue
            }
            let last = sentence(from: index, in: words)
            if last == index {
                found += inEnglish(words[index], findsSentences: true)
            } else {
                let range = self.extent(of: words[index...last])
                found.append(ReadingSpan(range: range, kind: .sentence, spans: spans(in: range, base: 1, findsSentences: true)))
            }
            index = last + 1
        }
        return found
    }

    /// The last word of the sentence that starts at a word, or that word.
    private func sentence(from start: Int, in words: [Word]) -> Int {
        // Arabic words with nothing but numbers and signs between them read
        // as one anyway.
        var last = start, tight = start
        var onlyTight = true
        while !words[last].stopsAfter, let next = words[(last + 1)...].firstIndex(where: { $0.script == .arabic }), !words[next].stopsBefore {
            let between = words[(last + 1)..<next]
            if between.allSatisfy({ $0.script != .latin && !$0.stopsBefore && !$0.stopsAfter }) {
                last = next
                if onlyTight { tight = next }
            } else if between.count(where: { $0.script == .latin }) <= 3, between.allSatisfy(\.isPlain) {
                last = next
                onlyTight = false
            } else {
                break
            }
        }
        /// Two Arabic words side by side, and no more Latin words than
        /// Arabic ones.
        func isSentence(_ words: ArraySlice<Word>) -> Bool {
            (words.contains { $0.arabic > 1 } || zip(words, words.dropFirst()).contains { $0.script == .arabic && $1.script == .arabic })
                && words.reduce(0) { $0 + $1.arabic } >= words.reduce(0) { $0 + $1.latin }
        }
        if !onlyTight, !isSentence(words[start...last]) { return tight }
        // A few plain words that end the line end the sentence.
        let tail = words[(last + 1)...]
        if !words[last].stopsAfter, (1...3).contains(tail.count), tail.allSatisfy(\.isPlain), isSentence(words[start...]) { return words.count - 1 }
        return last
    }

    /// From the first word to the last, without what belongs to the line
    /// around them.
    private func extent(of words: ArraySlice<Word>) -> Range<Int> {
        var (start, end) = (words.first!.range.lowerBound, words.last!.range.upperBound)
        func count(_ scalar: UInt32) -> Int { scalars[start..<end].count { $0 == scalar } }
        while end > start + 1 {
            let last = scalars[end - 1]
            if [0x3A, 0x2C, 0x3B].contains(last) || Self.openers[last].map({ count($0) < count(last) }) == true || [0x22, 0x60].contains(last) && count(last) % 2 == 1 { end -= 1 } else { break }
        }
        while start < end - 1 {
            let first = scalars[start]
            if Self.closers[first].map({ count($0) < count(first) }) == true || [0x22, 0x60].contains(first) && count(first) % 2 == 1 { start += 1 } else { break }
        }
        return start..<end
    }

    /// A word without Arabic, after Arabic in an English line: it takes the
    /// line's direction, digits and signs too.
    private func plain(_ word: Word) -> ReadingSpan? {
        if word.script == .symbol { return word.stopsAfter ? ReadingSpan(range: word.range, kind: .word) : nil }
        let core = core(word.range)
        return core.isEmpty ? nil : ReadingSpan(range: core, kind: .word)
    }

    /// The spans of one word in an English line.
    private mutating func inEnglish(_ word: Word, findsSentences: Bool) -> [ReadingSpan] {
        if word.script == .arabic, word.enclosures.isEmpty {
            if let path = path(word) { return [path] }
            return []
        }
        if word.script == .number, let number = number(word) { return [number] }
        var found = word.enclosures.flatMap { enclosure -> [ReadingSpan] in
            guard enclosure.isQuotation, base(of: enclosure.content) == 1 else { return spans(in: enclosure.content, base: 0, findsSentences: findsSentences) }
            return [ReadingSpan(range: enclosure.content, kind: .sentence, spans: spans(in: enclosure.content, base: 1, findsSentences: findsSentences))]
        }
        // In a list of strings the comma belongs to the list.
        if let last = word.enclosures.last?.whole.upperBound, last < word.range.upperBound, [0x2C, 0x3A, 0x3B].contains(scalars[last]) {
            found.append(ReadingSpan(range: last..<last + 1, kind: .word))
        }
        return found
    }

    /// The spans of one word in an Arabic line.
    private mutating func inArabic(_ word: Word, findsSentences: Bool) -> [ReadingSpan] {
        switch word.script {
        case .symbol: return []
        case .number: return number(word).map { [$0] } ?? []
        case .latin:
            let core = core(word.range)
            return core.isEmpty ? [] : [ReadingSpan(range: core, kind: .word)]
        case .arabic: break
        }
        if word.enclosures.isEmpty { return path(word).map { [$0] } ?? names(in: word.range) }
        return word.enclosures.flatMap { enclosure -> [ReadingSpan] in
            guard enclosure.isQuotation, base(of: enclosure.content) == 0 else { return spans(in: enclosure.content, base: 1, findsSentences: findsSentences) }
            return [ReadingSpan(range: enclosure.content, kind: .word, spans: spans(in: enclosure.content, base: 0, findsSentences: findsSentences))]
        }
    }

    /// A date, a time, a range: digits with signs that would turn it around.
    private func number(_ word: Word) -> ReadingSpan? {
        let core = core(word.range)
        guard has(core, Self.isDigit), has(core, { !Self.isDigit($0) && ![0x2E, 0x2C, 0x25].contains($0) }), !has(core, RashidCore.Script.isArabicDigit) else { return nil }
        return ReadingSpan(range: core, kind: .number)
    }

    /// Latin names joined to Arabic letters, as in "الـC++".
    private func names(in range: Range<Int>) -> [ReadingSpan] {
        var found: [ReadingSpan] = []
        var index = range.lowerBound
        while index < range.upperBound {
            guard Self.isLetter(scalars[index]) else { index += 1; continue }
            var end = index
            while end < range.upperBound, Self.strength(scalars[end]) != .right { end += 1 }
            let core = core(index..<end)
            if !core.isEmpty { found.append(ReadingSpan(range: core, kind: .word)) }
            index = end
        }
        return found
    }

    /// A path or an address with Arabic in it.
    private mutating func path(_ word: Word) -> ReadingSpan? {
        var core = core(word.range)
        // Right after the last letter comes the place for the next one.
        if core.upperBound < word.range.upperBound, scalars[core.upperBound..<word.range.upperBound].allSatisfy(RashidCore.Script.isMarkOfDirection) { core = core.lowerBound..<word.range.upperBound }
        let text = scalars[core].filter { !RashidCore.Script.isMarkOfDirection($0) }
        guard text.count > 1 else { return nil }
        let slash: UInt32 = 0x2F, dot: UInt32 = 0x2E
        let isAddress = Self.hasScheme(text)

        // "name.swift:12:5": the numbers are not part of the extension.
        var name = text[...]
        while let colon = name.lastIndex(of: 0x3A), colon + 1 < name.endIndex, name[(colon + 1)...].allSatisfy(Self.isDigit) { name = name[..<colon] }
        var extensionDot: Int?
        if let at = name.lastIndex(of: dot), at > 0, at + 1 < name.endIndex, name.endIndex - at <= 9, Self.isLetter(name[at + 1]) || name[(at + 1)...].contains(where: Self.isLetter),
           name[(at + 1)...].allSatisfy({ Self.isLetter($0) || Self.isDigit($0) }) { extensionDot = at }

        let hasSlash = text.contains(slash)
        let isPath = isAddress || extensionDot != nil || text.first == slash || text.starts(with: [0x7E, slash]) || text.starts(with: [dot, slash]) || text.starts(with: [dot, dot, slash])
            || hasSlash && (text.last == slash || text.contains(where: Self.isLetter))
        guard isPath, !text.contains(0x3D) || isAddress else { return nil }

        var position = 0
        for index in core where !RashidCore.Script.isMarkOfDirection(scalars[index]) {
            let isSeparator = [slash, 0x5C, 0x3A].contains(scalars[index]) || position == extensionDot || isAddress && [0x3F, 0x3D, 0x26, 0x23, dot].contains(scalars[index])
            if isSeparator { scalars[index] = 0x41 }
            position += 1
        }
        return ReadingSpan(range: core, kind: .word)
    }
}
