import AppKit
import CoreText

/// The fonts on this Mac that a terminal can use.
public enum FontLibrary {
    private static let weights: [(name: String, weight: NSFont.Weight, bold: NSFont.Weight)] = [
        ("Light", .light, .medium), ("Regular", .regular, .semibold), ("Medium", .medium, .bold), ("Semibold", .semibold, .heavy),
    ]

    /// The fonts that come with Rashid, made to go together.
    public static let bundledPair = (terminal: "IBM Plex Mono", arabic: "IBM Plex Sans Arabic")
    public static func isBundled(_ family: String) -> Bool { family == bundledPair.terminal || family == bundledPair.arabic }

    /// Families whose characters all have one width.
    public static func fixedFamilies() -> [String] {
        let manager = NSFontManager.shared
        return bundledFirst(manager.availableFontFamilies.filter { family in
            manager.availableMembers(ofFontFamily: family)?.contains { traits($0).contains(.fixedPitchFontMask) } ?? false
        })
    }

    static func bundledFirst(_ families: [String]) -> [String] { families.filter(isBundled) + families.filter { !isBundled($0) } }

    /// Families with Arabic letters, whichever language they are made for.
    public static func arabicFamilies() -> [String] {
        bundledFirst(NSFontManager.shared.availableFontFamilies.filter { family in
            guard !family.hasPrefix("."), let font = member(of: family, style: "Regular", size: 12) else { return false }
            let letters = Array("مرحبايشقةئلا".utf16)
            var glyphs = [CGGlyph](repeating: 0, count: letters.count)
            return CTFontGetGlyphsForCharacters(font as CTFont, letters, &glyphs, letters.count)
        })
    }

    /// The upright styles of a family, from light to heavy.
    public static func styles(of family: String) -> [String] {
        guard !family.isEmpty else { return weights.map(\.name) }
        var names: [String] = []
        for member in upright(family) { if let name = member[1] as? String, !names.contains(name) { names.append(name) } }
        return names
    }

    public static func hasStyle(_ style: String, in family: String) -> Bool { styles(of: family).contains(style) }

    static func font(family: String, style: String, size: CGFloat, isFixed: Bool) -> NSFont {
        if !family.isEmpty, let font = member(of: family, style: style, size: size) { return font }
        let weight = weights.first { $0.name == style }?.weight ?? .regular
        return isFixed ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
    }

    static func bold(_ font: NSFont, family: String, style: String, isFixed: Bool) -> NSFont {
        guard family.isEmpty || member(of: family, style: style, size: font.pointSize) == nil else {
            return NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        }
        let weight = weights.first { $0.name == style }?.bold ?? .semibold
        return isFixed ? .monospacedSystemFont(ofSize: font.pointSize, weight: weight) : .systemFont(ofSize: font.pointSize, weight: weight)
    }

    private static func member(of family: String, style: String, size: CGFloat) -> NSFont? {
        let members = upright(family)
        let best = members.first { $0[1] as? String == style } ?? members.min { abs(weight($0) - 5) < abs(weight($1) - 5) }
        return (best?[0] as? String).flatMap { NSFont(name: $0, size: size) }
    }

    private static func upright(_ family: String) -> [[Any]] {
        let members = NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []
        let upright = members.filter { !traits($0).contains(.italicFontMask) }
        return (upright.isEmpty ? members : upright).sorted { weight($0) < weight($1) }
    }

    private static func traits(_ member: [Any]) -> NSFontTraitMask { NSFontTraitMask(rawValue: (member[3] as? NSNumber)?.uintValue ?? 0) }
    private static func weight(_ member: [Any]) -> Int { (member[2] as? NSNumber)?.intValue ?? 5 }
}
