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

/// How much room there is between and around panes.
enum PaneStyle: String, CaseIterable {
    case comfortable, compact
    var title: String { switch self { case .comfortable: "Comfortable"; case .compact: "Compact" } }
    var gap: CGFloat { self == .compact ? 2 : 6 }
    /// Between the panes and the window's edge.
    var margin: CGFloat { self == .compact ? 4 : 6 }
    var radius: CGFloat { self == .compact ? 11 : 14 }
    var headerHeight: CGFloat { self == .compact ? 28 : 36 }
}

enum PaneHeaders: String, CaseIterable {
    case always, whenSplit
    var title: String { switch self { case .always: "Always"; case .whenSplit: "Only when split" } }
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
    /// The theme on a light screen, and on a dark one.
    var lightTheme: String { didSet { defaults.set(lightTheme, forKey: "themes.light") } }
    var darkTheme: String { didSet { defaults.set(darkTheme, forKey: "themes.dark") } }
    /// The window takes its colour from the theme too.
    var tintsWindow: Bool { didSet { defaults.set(tintsWindow, forKey: "themes.tintsWindow") } }
    /// The themes the user brought in.
    var ownThemes: [TerminalTheme] { didSet { defaults.set(try? JSONEncoder().encode(ownThemes), forKey: "themes.own") } }
    /// From 0, tinted, to 1, clear.
    var transparency: Double { didSet { defaults.set(transparency, forKey: "appearance.transparency") } }
    /// How strong the text of the panes not in use is.
    var inactiveStrength: Double { didSet { defaults.set(inactiveStrength, forKey: "appearance.inactiveStrength") } }

    var paneStyle: PaneStyle { didSet { defaults.set(paneStyle.rawValue, forKey: "interface.paneStyle") } }
    var paneHeaders: PaneHeaders { didSet { defaults.set(paneHeaders.rawValue, forKey: "interface.paneHeaders") } }

    /// The system's own when empty.
    var fontFamily: String { didSet { defaults.set(fontFamily, forKey: "terminal.fontFamily") } }
    var fontStyle: String { didSet { defaults.set(fontStyle, forKey: "terminal.fontStyle") } }
    var fontSize: Double { didSet { defaults.set(fontSize, forKey: "terminal.fontSize") } }
    var lineHeight: Double { didSet { defaults.set(lineHeight, forKey: "terminal.lineHeight") } }
    var hasThickStrokes: Bool { didSet { defaults.set(hasThickStrokes, forKey: "terminal.hasThickStrokes") } }
    var isDisplayP3: Bool { didSet { defaults.set(isDisplayP3, forKey: "terminal.isDisplayP3") } }
    var usesOnlyThemeColors: Bool { didSet { defaults.set(usesOnlyThemeColors, forKey: "terminal.usesOnlyThemeColors") } }
    /// The other 240 colours come from the theme too.
    var mixesAllColors: Bool { didSet { defaults.set(mixesAllColors, forKey: "terminal.mixesAllColors") } }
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
    /// Each pane goes on with the keyboard it was left with.
    var remembersKeyboard: Bool { didSet { defaults.set(remembersKeyboard, forKey: "terminal.remembersKeyboard") } }
    var keepsTextReadable: Bool { didSet { defaults.set(keepsTextReadable, forKey: "terminal.keepsTextReadable") } }
    var scrollback: Int { didSet { defaults.set(scrollback, forKey: "terminal.scrollback") } }
    var splitFolder: SplitFolder { didSet { defaults.set(splitFolder.rawValue, forKey: "terminal.splitFolder") } }
    var marksTabs: Bool { didSet { defaults.set(marksTabs, forKey: "notifications.marksTabs") } }
    var showsNotifications: Bool { didSet { defaults.set(showsNotifications, forKey: "notifications.shows") } }
    var badgesDock: Bool { didSet { defaults.set(badgesDock, forKey: "notifications.badgesDock") } }
    var playsSounds: Bool { didSet { defaults.set(playsSounds, forKey: "notifications.playsSounds") } }
    var soundsBell: Bool { didSet { defaults.set(soundsBell, forKey: "notifications.soundsBell") } }
    /// Seconds after which the end of a command is worth telling; 0 for never.
    var longCommand: Int { didSet { defaults.set(longCommand, forKey: "notifications.longCommand") } }
    /// Other apps can't read the keys while a password is typed.
    var securesPasswords: Bool { didSet { defaults.set(securesPasswords, forKey: "terminal.securesPasswords") } }
    /// Windows, tabs and splits open again where they were.
    var reopensWindows: Bool { didSet { defaults.set(reopensWindows, forKey: "general.reopensWindows") } }
    /// With what was on screen in them.
    var keepsScreens: Bool {
        didSet {
            defaults.set(keepsScreens, forKey: "general.keepsScreens")
            if !keepsScreens { SavedScreens.clear() }
        }
    }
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

    func themes(isDark: Bool) -> [TerminalTheme] { (TerminalTheme.builtIn + ownThemes).filter { $0.isDark == isDark } }

    func theme(isDark: Bool) -> TerminalTheme {
        let id = isDark ? darkTheme : lightTheme
        return themes(isDark: isDark).first { $0.id == id } ?? (isDark ? .standardDark : .standardLight)
    }

    /// Uses a theme on the screens it is made for.
    func use(_ theme: TerminalTheme) {
        if theme.isDark { darkTheme = theme.id } else { lightTheme = theme.id }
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
        lightTheme = text("themes.light", TerminalTheme.standardLight.id)
        darkTheme = text("themes.dark", TerminalTheme.standardDark.id)
        tintsWindow = flag("themes.tintsWindow", true)
        ownThemes = AppData.defaults.data(forKey: "themes.own").flatMap { try? JSONDecoder().decode([TerminalTheme].self, from: $0) } ?? []
        transparency = number("appearance.transparency", 0.5)
        inactiveStrength = number("appearance.inactiveStrength", 0.82)
        paneStyle = choice("interface.paneStyle", .comfortable)
        paneHeaders = choice("interface.paneHeaders", .always)
        fontFamily = text("terminal.fontFamily", "")
        fontStyle = text("terminal.fontStyle", "Regular")
        fontSize = within(Self.fontSizes, number("terminal.fontSize", Self.usualFontSize))
        lineHeight = within(Self.lineHeights, number("terminal.lineHeight", 1.6))
        hasThickStrokes = flag("terminal.hasThickStrokes", false)
        isDisplayP3 = flag("terminal.isDisplayP3", false)
        usesOnlyThemeColors = flag("terminal.usesOnlyThemeColors", false)
        mixesAllColors = flag("terminal.mixesAllColors", false)
        boldIsBright = flag("terminal.boldIsBright", false)
        cursor = CursorStyle(shape: choice("terminal.cursor", .block), blink: choice("terminal.cursorBlink", .off),
                             thickness: within(1...5, number("terminal.cursorThickness", 2)), isRounded: flag("terminal.cursorIsRounded", true),
                             isForced: flag("terminal.cursorIsForced", false))
        optionKey = choice("terminal.optionKey", .automatic)
        remembersKeyboard = flag("terminal.remembersKeyboard", false)
        keepsTextReadable = flag("terminal.keepsTextReadable", true)
        scrollback = AppData.defaults.object(forKey: "terminal.scrollback") as? Int ?? 10_000
        splitFolder = choice("terminal.splitFolder", .same)
        marksTabs = flag("notifications.marksTabs", true)
        showsNotifications = flag("notifications.shows", true)
        badgesDock = flag("notifications.badgesDock", true)
        playsSounds = flag("notifications.playsSounds", true)
        soundsBell = flag("notifications.soundsBell", true)
        longCommand = AppData.defaults.object(forKey: "notifications.longCommand") as? Int ?? 30
        securesPasswords = flag("terminal.securesPasswords", true)
        reopensWindows = flag("general.reopensWindows", true)
        keepsScreens = flag("general.keepsScreens", false)
        asksBeforeClosing = flag("general.asksBeforeClosing", true)
        direction = choice("arabic.direction", .automatic)
        arabicStart = choice("arabic.start", .right)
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
