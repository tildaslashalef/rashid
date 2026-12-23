import AppKit
import CoreText

public enum TerminalMetrics {
    /// How far stacked marks may reach above their row, in points.
    public static let reach: CGFloat = 5
}

/// The fonts of a terminal at one size, and the size of a cell.
public final class Fonts {
    /// How far a word may be widened to fill its cells. Beyond this it is
    /// centred in them instead, so that short words don't look stretched.
    static let widest: CGFloat = 1.34

    public let size: CGFloat
    /// How much larger Arabic letters are than Latin ones.
    public let arabicScale: CGFloat
    public let cell: CGSize
    /// From the top of a cell.
    public let baseline: CGFloat
    /// The size of a device pixel, in points.
    public let pixel: CGFloat

    private let faces: [CTFont]
    private let arabicFaces: [CTFont]
    private var glyphs: [UInt64: (font: CTFont, glyph: CGGlyph)?] = [:]

    public init(size: CGFloat, arabicScale: CGFloat, backingScale: CGFloat) {
        self.size = size
        self.arabicScale = arabicScale
        pixel = 1 / max(1, backingScale)
        func italic(_ font: NSFont) -> CTFont {
            NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) as CTFont
        }
        let regular = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let bold = NSFont.monospacedSystemFont(ofSize: size, weight: .semibold)
        faces = [regular as CTFont, bold as CTFont, italic(regular), italic(bold)]
        // The system font reads Arabic with SF Arabic. It has no italic.
        let arabic = NSFont.systemFont(ofSize: size * arabicScale, weight: .regular) as CTFont
        let arabicBold = NSFont.systemFont(ofSize: size * arabicScale, weight: .semibold) as CTFont
        arabicFaces = [arabic, arabicBold]

        var character: UniChar = 0x4D
        var glyph = CGGlyph()
        CTFontGetGlyphsForCharacters(faces[0], &character, &glyph, 1)
        let advance = CTFontGetAdvancesForGlyphs(faces[0], .horizontal, &glyph, nil, 1)
        let width = (advance / pixel).rounded() * pixel
        let height = (size * 1.62 / pixel).rounded() * pixel
        cell = CGSize(width: max(1, width), height: max(1, height))
        let ascent = CTFontGetAscent(faces[0]), descent = CTFontGetDescent(faces[0])
        baseline = (((height - ascent - descent) / 2 + ascent) / pixel).rounded() * pixel
    }

    func face(_ style: Cell.Style) -> CTFont {
        faces[(style.contains(.bold) ? 1 : 0) + (style.contains(.italic) ? 2 : 0)]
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
