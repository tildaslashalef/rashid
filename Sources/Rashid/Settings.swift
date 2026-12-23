import AppKit
import Observation
import RashidCore

enum Appearance: String, CaseIterable {
    case system, light, dark
    var title: String { switch self { case .system: "Match System"; case .light: "Light"; case .dark: "Dark" } }
}

enum SplitFolder: String, CaseIterable {
    case same, home
    var title: String { switch self { case .same: "Same folder"; case .home: "Home folder" } }
}

/// Where a line of Arabic starts in the automatic direction.
enum ArabicStart: String, CaseIterable {
    case left, right
    var title: String { switch self { case .left: "Left edge"; case .right: "Right edge" } }
}

/// Everything the user can change. Each change is saved, and applies, at
/// once.
@Observable
final class Settings {
    static let shared = Settings()

    @ObservationIgnored private let defaults = AppData.defaults

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance.theme") } }
    /// From 0, tinted, to 1, clear.
    var transparency: Double { didSet { defaults.set(transparency, forKey: "appearance.transparency") } }
    /// How strong the text of the panes not in use is.
    var inactiveStrength: Double { didSet { defaults.set(inactiveStrength, forKey: "appearance.inactiveStrength") } }

    /// The system's own when empty.
    var fontFamily: String { didSet { defaults.set(fontFamily, forKey: "terminal.fontFamily") } }
    var fontStyle: String { didSet { defaults.set(fontStyle, forKey: "terminal.fontStyle") } }
    var fontSize: Double { didSet { defaults.set(fontSize, forKey: "terminal.fontSize") } }
    var lineHeight: Double { didSet { defaults.set(lineHeight, forKey: "terminal.lineHeight") } }
    var hasThickStrokes: Bool { didSet { defaults.set(hasThickStrokes, forKey: "terminal.hasThickStrokes") } }
    var isDisplayP3: Bool { didSet { defaults.set(isDisplayP3, forKey: "terminal.isDisplayP3") } }
    var usesOnlyThemeColors: Bool { didSet { defaults.set(usesOnlyThemeColors, forKey: "terminal.usesOnlyThemeColors") } }
    var boldIsBright: Bool { didSet { defaults.set(boldIsBright, forKey: "terminal.boldIsBright") } }
    var cursor: CursorStyle {
        didSet {
            defaults.set(cursor.shape.rawValue, forKey: "terminal.cursor")
            defaults.set(cursor.blink.rawValue, forKey: "terminal.cursorBlink")
            defaults.set(Double(cursor.thickness), forKey: "terminal.cursorThickness")
            defaults.set(cursor.isRounded, forKey: "terminal.cursorIsRounded")
            defaults.set(cursor.isForced, forKey: "terminal.cursorIsForced")
        }
    }
    var optionKey: OptionKey { didSet { defaults.set(optionKey.rawValue, forKey: "terminal.optionKey") } }
    var keepsTextReadable: Bool { didSet { defaults.set(keepsTextReadable, forKey: "terminal.keepsTextReadable") } }
    var scrollback: Int { didSet { defaults.set(scrollback, forKey: "terminal.scrollback") } }
    var splitFolder: SplitFolder { didSet { defaults.set(splitFolder.rawValue, forKey: "terminal.splitFolder") } }
    var asksBeforeClosing: Bool { didSet { defaults.set(asksBeforeClosing, forKey: "general.asksBeforeClosing") } }

    var direction: TextDirection { didSet { defaults.set(direction.rawValue, forKey: "arabic.direction") } }
    var arabicStart: ArabicStart { didSet { defaults.set(arabicStart.rawValue, forKey: "arabic.start") } }
    var arabicFamily: String { didSet { defaults.set(arabicFamily, forKey: "arabic.fontFamily") } }
    var arabicStyle: String { didSet { defaults.set(arabicStyle, forKey: "arabic.fontStyle") } }
    var arabicScale: Double { didSet { defaults.set(arabicScale, forKey: "arabic.scale") } }
    var arrowsFollowScreen: Bool { didSet { defaults.set(arrowsFollowScreen, forKey: "arabic.arrowsFollowScreen") } }

    /// The shortcuts the user changed. An empty one was removed.
    var shortcuts: [String: String] { didSet { defaults.set(shortcuts, forKey: "shortcuts") } }

    static let fontSizes = 9.0...28.0
    static let usualFontSize = 13.0
    static let lineHeights = 1.1...2.2
    static let arabicScales = 0.9...1.6

    /// All of the fonts, for a terminal.
    var font: FontChoice {
        var font = FontChoice()
        font.family = fontFamily
        font.style = fontStyle
        font.size = fontSize
        font.lineHeight = lineHeight
        font.arabicFamily = arabicFamily
        font.arabicStyle = arabicStyle
        font.arabicScale = arabicScale
        return font
    }

    private init() {
        func number(_ key: String, _ fallback: Double) -> Double { AppData.defaults.object(forKey: key) as? Double ?? fallback }
        func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            guard let saved = AppData.defaults.string(forKey: key), let value = T(rawValue: saved) else { return fallback }
            return value
        }
        func within(_ range: ClosedRange<Double>, _ value: Double) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        func text(_ key: String, _ fallback: String) -> String { AppData.defaults.string(forKey: key) ?? fallback }
        func flag(_ key: String, _ fallback: Bool) -> Bool { AppData.defaults.object(forKey: key) as? Bool ?? fallback }
        appearance = choice("appearance.theme", .system)
        transparency = number("appearance.transparency", 0.5)
        inactiveStrength = number("appearance.inactiveStrength", 0.82)
        fontFamily = text("terminal.fontFamily", "")
        fontStyle = text("terminal.fontStyle", "Regular")
        fontSize = within(Self.fontSizes, number("terminal.fontSize", Self.usualFontSize))
        lineHeight = within(Self.lineHeights, number("terminal.lineHeight", 1.6))
        hasThickStrokes = flag("terminal.hasThickStrokes", false)
        isDisplayP3 = flag("terminal.isDisplayP3", false)
        usesOnlyThemeColors = flag("terminal.usesOnlyThemeColors", false)
        boldIsBright = flag("terminal.boldIsBright", false)
        cursor = CursorStyle(shape: choice("terminal.cursor", .block), blink: choice("terminal.cursorBlink", .off),
                             thickness: within(1...5, number("terminal.cursorThickness", 2)), isRounded: flag("terminal.cursorIsRounded", true),
                             isForced: flag("terminal.cursorIsForced", false))
        optionKey = choice("terminal.optionKey", .automatic)
        keepsTextReadable = flag("terminal.keepsTextReadable", true)
        scrollback = AppData.defaults.object(forKey: "terminal.scrollback") as? Int ?? 10_000
        splitFolder = choice("terminal.splitFolder", .same)
        asksBeforeClosing = flag("general.asksBeforeClosing", true)
        direction = choice("arabic.direction", .automatic)
        arabicStart = choice("arabic.start", .left)
        arabicFamily = text("arabic.fontFamily", "")
        arabicStyle = text("arabic.fontStyle", "Regular")
        arabicScale = within(Self.arabicScales, number("arabic.scale", 1.22))
        arrowsFollowScreen = flag("arabic.arrowsFollowScreen", true)
        shortcuts = AppData.defaults.dictionary(forKey: "shortcuts") as? [String: String] ?? [:]
    }

    var nsAppearance: NSAppearance? {
        switch appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

extension TextDirection {
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .rightToLeft: "Right to left"
        case .leftToRight: "Left to right"
        }
    }
    /// For a pane's header.
    var short: String { switch self { case .automatic: "Auto"; case .rightToLeft: "RTL"; case .leftToRight: "LTR" } }
}
