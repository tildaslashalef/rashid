import Testing
@testable import RashidCore

@Suite struct TypedKeysTests {
    /// Some of the keys of the Mac's Arabic keyboard, and of a PC's.
    static let arabic: [String: String] = ["l": "م", "s": "س", "a": "ش", "h": "ا", "g": "ل", "-": "-", " ": " ", "i": "ه", "t": "ف", "Q": "\u{064E}", "u": "ع",
                                           "[": "ج", "\"": "'", "'": "؛", "k": "ن", "n": "ى", "?": "؟"]
    static let codes: [String: (UInt16, Bool)] = ["l": (37, false), "s": (1, false), "a": (0, false), "h": (4, false), "g": (5, false), "-": (27, false), " ": (49, false),
                                                  "i": (34, false), "t": (17, false), "Q": (12, true), "u": (32, false), "[": (33, false), "\"": (39, true),
                                                  "'": (39, false), "k": (40, false), "n": (45, false), "?": (44, true)]
    static func latin(_ code: UInt16, _ shifted: Bool) -> String? { codes.first { $0.value == (code, shifted) }?.key }
    static func arabic(_ code: UInt16, _ shifted: Bool) -> String? { latin(code, shifted).flatMap { arabic[$0] } }

    func typed(_ keys: String, inArabic: Bool) -> TypedKeys {
        var typed = TypedKeys()
        for key in keys.map(String.init) { typed.type(inArabic ? Self.arabic[key]! : key, code: Self.codes[key]!.0, isShifted: Self.codes[key]!.1) }
        return typed
    }

    @Test func aCommandTypedInArabicBecomesLatinWordByWord() {
        var keys = typed("ls -la", inArabic: true)
        #expect(keys.isRightToLeft == true)
        #expect(keys.retype(on: Self.latin) == .init(deletes: 3, text: "-la"))
        // Again: the word before it, and what follows stays.
        #expect(keys.isRightToLeft == true)
        #expect(keys.retype(on: Self.latin) == .init(deletes: 6, text: "ls -la"))
        #expect(keys.retype(on: Self.latin) == nil)
    }

    @Test func anArabicWordInQuotesKeepsThem() {
        var keys = typed("git \"hgsghl\"", inArabic: false)
        #expect(keys.isRightToLeft == false)
        #expect(keys.retype(on: Self.arabic) == .init(deletes: 8, text: "\"السلام\""))
        // The word before is Latin and can go too, if asked.
        #expect(keys.retype(on: Self.arabic) == .init(deletes: 12, text: "لهف \"السلام\""))
    }

    @Test func oneKeyMayTypeTwoLetters() {
        var keys = TypedKeys()
        keys.type("ل", code: 5, isShifted: false)
        keys.type("لا", code: 11, isShifted: false)
        #expect(keys.retype { code, _ in code == 5 ? "g" : "b" } == .init(deletes: 3, text: "gb"))
        keys.type("لا", code: 11, isShifted: false)
        keys.deleteLast()
        #expect(keys.retype(on: Self.latin) == nil)
    }

    /// The capital is a fatha on the space before it, which goes with it.
    @Test func aMarkAtTheStartOfAWord() {
        var keys = typed("ls Quit", inArabic: true)
        #expect(keys.retype(on: Self.latin) == .init(deletes: 4, text: " Quit"))
    }

    @Test func nothingTypedNothingDone() {
        var keys = typed("ls", inArabic: true)
        keys.clear()
        #expect(keys.isRightToLeft == nil && keys.retype(on: Self.latin) == nil)
        keys = typed("ls", inArabic: false)
        keys.deleteLast()
        #expect(keys.retype(on: Self.arabic) == .init(deletes: 1, text: "م"))
    }
}
