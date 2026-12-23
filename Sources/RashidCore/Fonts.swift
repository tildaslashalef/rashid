import AppKit
import CoreText

/// The fonts the user chose. An empty family is the system's own.
public struct FontChoice: Equatable, Sendable {
    public var family = ""
    public var style = "Regular"
    public var size: CGFloat = 13
    /// The height of a row, by the size of the font.
    public var lineHeight: CGFloat = 1.6
    public var arabicFamily = ""
    public var arabicStyle = "Regular"
    /// How much larger Arabic letters are than Latin ones.
    public var arabicScale: CGFloat = 1.22
    /// Symbols such as => are drawn as the one sign a font has for them.
    public var joinsSymbols = false

    public init() {}
}

/// The fonts of a terminal at one size, and the size of a cell.
public final class Fonts {
    /// The space between two Arabic words, in cells. A whole cell is too
    /// wide for letters that are narrower than Latin ones.
    static let wordGap: CGFloat = 0.66

    public let choice: FontChoice
    public let size: CGFloat
    public let cell: CGSize
    /// From the top of a cell.
    public let baseline: CGFloat
    /// The size of a device pixel, in points.
    public let pixel: CGFloat
    /// How far stacked marks may reach above their row.
    public var reach: CGFloat { (size * 0.5).rounded(.up) }
    /// The space between two Arabic words.
    let gap: CGFloat

    private let faces: [CTFont]
    /// The same, always one sign for a character.
    private let plainFaces: [CTFont]
    private let arabicFaces: [CTFont]
    private var glyphs: [UInt64: (font: CTFont, glyph: CGGlyph)?] = [:]
    /// The words set lately. Setting one takes a hundred times longer than
    /// finding it here, and scrolling shows the same ones again and again.
    var words = BoundedCache<[UInt32], RowShape.Word>(limit: 4096)

    /// What the font makes of symbols beside each other, or nil when it
    /// draws them as they are.
    private var signs = BoundedCache<[UInt32], Sign>(limit: 1024)

    /// One place for a sign, or for the lack of one.
    final class Sign {
        let runs: [(font: CTFont, glyphs: [CGGlyph], positions: [CGPoint])]?
        init(_ runs: [(font: CTFont, glyphs: [CGGlyph], positions: [CGPoint])]?) { self.runs = runs }
    }

    public init(_ choice: FontChoice, backingScale: CGFloat) {
        self.choice = choice
        size = choice.size
        let pixel = 1 / max(1, backingScale)
        self.pixel = pixel
        let regular = FontLibrary.font(family: choice.family, style: choice.style, size: size, isFixed: true)
        let bold = FontLibrary.bold(regular, family: choice.family, style: choice.style, isFixed: true)
        func italic(_ font: NSFont) -> CTFont { NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) as CTFont }
        faces = [regular as CTFont, bold as CTFont, italic(regular), italic(bold)]
        let single = ["calt", "liga", "clig"].map { [kCTFontOpenTypeFeatureTag: $0 as CFString, kCTFontOpenTypeFeatureValue: 0 as CFNumber] as CFDictionary }
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFeatureSettingsAttribute: single] as CFDictionary)
        plainFaces = faces.map { CTFontCreateCopyWithAttributes($0, 0, nil, descriptor) }
        // Arabic has no italic. The system font reads it with SF Arabic.
        let arabic = FontLibrary.font(family: choice.arabicFamily, style: choice.arabicStyle, size: size * choice.arabicScale, isFixed: false)
        arabicFaces = [arabic as CTFont, FontLibrary.bold(arabic, family: choice.arabicFamily, style: choice.arabicStyle, isFixed: false) as CTFont]

        var character: UniChar = 0x4D
        var glyph = CGGlyph()
        CTFontGetGlyphsForCharacters(faces[0], &character, &glyph, 1)
        let advance = CTFontGetAdvancesForGlyphs(faces[0], .horizontal, &glyph, nil, 1)
        let width = max(1, (advance / pixel).rounded() * pixel)
        let height = max(1, (size * choice.lineHeight / pixel).rounded() * pixel)
        cell = CGSize(width: width, height: height)
        gap = (width * Self.wordGap / pixel).rounded() * pixel
        let ascent = CTFontGetAscent(faces[0]), descent = CTFontGetDescent(faces[0])
        baseline = (((height - ascent - descent) / 2 + ascent) / pixel).rounded() * pixel
    }

    /// The terminal's font, for text that isn't on the grid.
    public var plain: NSFont { faces[0] as NSFont }

    func face(_ style: Cell.Style) -> CTFont {
        faces[(style.contains(.bold) ? 1 : 0) + (style.contains(.italic) ? 2 : 0)]
    }

    /// For symbols in text read from right to left: what fonts join them to
    /// is made for the other way.
    func plainFace(_ style: Cell.Style) -> CTFont {
        plainFaces[(style.contains(.bold) ? 1 : 0) + (style.contains(.italic) ? 2 : 0)]
    }

    func arabicFace(_ style: Cell.Style) -> CTFont {
        arabicFaces[style.contains(.bold) ? 1 : 0]
    }

    /// The glyph for a character on its own, from a fallback font when the
    /// terminal's has none. Nil when it takes more than one glyph.
    func glyph(_ scalar: UInt32, style: Cell.Style) -> (font: CTFont, glyph: CGGlyph)? {
        let face = (style.contains(.bold) ? 1 : 0) + (style.contains(.italic) ? 2 : 0)
        let key = UInt64(scalar) << 2 | UInt64(face)
        if let known = glyphs[key] { return known }
        let found = lookUp(scalar, in: faces[face])
        glyphs[key] = .some(found)
        return found
    }

    func sign(_ scalars: [UInt32], style: Cell.Style) -> Sign {
        let face = (style.contains(.bold) ? 1 : 0) + (style.contains(.italic) ? 2 : 0)
        let key = scalars + [UInt32(face)]
        if let known = signs[key] { return known }
        let made = Sign(lookUp(sign: scalars, in: faces[face]))
        signs[key] = made
        return made
    }

    private func lookUp(sign scalars: [UInt32], in font: CTFont) -> [(font: CTFont, glyphs: [CGGlyph], positions: [CGPoint])]? {
        // All of them are ASCII: a unit is a character and a cell.
        let units = scalars.map { UniChar(truncatingIfNeeded: $0) }
        var single = [CGGlyph](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(font, units, &single, units.count) else { return nil }
        let text = NSAttributedString(string: String(decoding: units, as: UTF16.self), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let runs = RowShape.runs(of: CTLineCreateWithAttributedString(text))
        guard runs.flatMap(\.glyphs) != single else { return nil }
        // Each keeps its place in its own cell, which is a little wider or
        // narrower than the font has it.
        let spare = cell.width - CTFontGetAdvancesForGlyphs(font, .horizontal, single, nil, 1)
        return runs.map { run in (run.font, run.glyphs, zip(run.positions, run.indices).map { CGPoint(x: $0.x + CGFloat($1) * spare, y: $0.y) }) }
    }

    /// A font on this Mac with the icons that prompts and editors use. The
    /// system doesn't look for private characters in fonts by itself.
    private static let iconFont: String? = {
        let families = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
        return ["Symbols Nerd Font Mono", "JetBrainsMono Nerd Font Mono"].first(where: families.contains)
            ?? families.first { $0.hasSuffix("Nerd Font Mono") } ?? families.first { $0.contains("Nerd Font") }
    }()

    private func lookUp(_ value: UInt32, in font: CTFont) -> (font: CTFont, glyph: CGGlyph)? {
        guard let scalar = Unicode.Scalar(value) else { return nil }
        let text = String(Character(scalar))
        let units = Array(text.utf16)
        var found = [CGGlyph](repeating: 0, count: units.count)
        if CTFontGetGlyphsForCharacters(font, units, &found, units.count) { return (font, found[0]) }
        if scalar.properties.generalCategory == .privateUse, let name = Self.iconFont {
            let icons = CTFontCreateWithName(name as CFString, size, nil)
            if CTFontGetGlyphsForCharacters(icons, units, &found, units.count) { return (icons, found[0]) }
        }
        let fallback = CTFontCreateForString(font, text as CFString, CFRange(location: 0, length: units.count))
        if CTFontGetGlyphsForCharacters(fallback, units, &found, units.count) { return (fallback, found[0]) }
        return nil
    }
}
