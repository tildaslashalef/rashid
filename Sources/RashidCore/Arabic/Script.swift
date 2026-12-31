import CSheenBidi
import Foundation

/// Facts about characters that the layout needs.
enum Script {
    /// A quick test for a character that may be right to left, so that rows
    /// without any skip the rest of the work.
    @inline(__always)
    static func mayBeRightToLeft(_ scalar: UInt32) -> Bool {
        guard scalar >= 0x0590 else { return false }
        return scalar <= 0x08FF || (0xFB1D...0xFDFF).contains(scalar) || (0xFE70...0xFEFF).contains(scalar)
            || (0x10800...0x10FFF).contains(scalar) || (0x1E800...0x1EFFF).contains(scalar)
    }

    @inline(__always)
    static func isArabic(_ scalar: UInt32) -> Bool {
        (0x0600...0x06FF).contains(scalar) || (0x0750...0x077F).contains(scalar) || (0x0870...0x08FF).contains(scalar)
            || (0xFB50...0xFDFF).contains(scalar) || (0xFE70...0xFEFC).contains(scalar)
    }

    /// The digits of Arabic, and of Persian and Urdu.
    static func isArabicDigit(_ scalar: UInt32) -> Bool { (0x0660...0x0669).contains(scalar) || (0x06F0...0x06F9).contains(scalar) }

    /// The marks inside a number in those digits, for fractions and thousands.
    static func isArabicSeparator(_ scalar: UInt32) -> Bool { scalar == 0x066B || scalar == 0x066C }

    /// Tashkeel, hamza above and below, dagger alef and Quranic signs.
    static func isMark(_ scalar: UInt32) -> Bool { Int(SBCodepointGetBidiType(scalar)) == SBBidiTypeNSM }

    /// The letters behind an Arabic letter in a fixed form (initial, final,
    /// ligature), or nil for any other character.
    ///
    /// Some programs, vim among them, choose the forms themselves, for
    /// terminals that can't join letters. Here they join on their own, so
    /// the plain letters are what is wanted, on screen and when copied.
    static func letters(ofForm scalar: UInt32) -> [UInt32]? {
        guard (0xFE80...0xFEFC).contains(scalar) || (0xFB50...0xFBB1).contains(scalar) || (0xFBD3...0xFBE9).contains(scalar)
                || (0xFBFC...0xFBFF).contains(scalar), let form = Unicode.Scalar(scalar) else { return nil }
        let letters = String(form).precomposedStringWithCompatibilityMapping.unicodeScalars.map(\.value)
        return letters == [scalar] ? nil : letters
    }

    static func withoutForms(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { letters(ofForm: $0.value) != nil }) else { return text }
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if let letters = letters(ofForm: scalar.value) { out.append(contentsOf: letters.compactMap(Unicode.Scalar.init)) } else { out.append(scalar) }
        }
        return String(out)
    }

    enum Strength { case left, right, none }

    static func strength(_ scalar: UInt32) -> Strength {
        switch Int(SBCodepointGetBidiType(scalar)) {
        case SBBidiTypeL: .left
        case SBBidiTypeR, SBBidiTypeAL: .right
        default: .none
        }
    }

    /// Digits, and nothing else, have a direction without being strong.
    static func isNumber(_ scalar: UInt32) -> Bool {
        let type = Int(SBCodepointGetBidiType(scalar))
        return type == SBBidiTypeEN || type == SBBidiTypeAN
    }

    static func isMarkOfDirection(_ scalar: UInt32) -> Bool { scalar == 0x200E || scalar == 0x200F }

    /// Any character that changes the direction of the text around it.
    static func controlsDirection(_ scalar: UInt32) -> Bool {
        isMarkOfDirection(scalar) || scalar == 0x061C || (0x202A...0x202E).contains(scalar) || (0x2066...0x2069).contains(scalar)
    }

    /// A vertical line that separates columns: the box-drawing ones.
    static func isColumnRule(_ scalar: UInt32) -> Bool {
        switch scalar {
        case 0x2502, 0x2503, 0x2506, 0x2507, 0x250A, 0x250B, 0x2551, 0x254E, 0x254F: true
        // Where a rule crosses another line.
        case 0x251C...0x254B, 0x255E...0x256C: true
        default: false
        }
    }
}
