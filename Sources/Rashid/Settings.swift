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
    static let shared = Settings(store: SettingsStore(file: AppData.settingsFile, defaults: AppData.defaults))

    @ObservationIgnored private let store: SettingsStore?
    /// As Rashid comes.
    @ObservationIgnored private static let usual = Settings(store: nil)

    /// The text file with the settings, when the user made one.
    private(set) var hasFile = false
    private(set) var fileProblem: String?

    var appearance: Appearance = .system { didSet { store?.set(appearance.rawValue, forKey: "appearance.theme") } }
    /// The theme on a light screen, and on a dark one.
    var lightTheme: String = TerminalTheme.standardLight.id { didSet { store?.set(lightTheme, forKey: "themes.light") } }
    var darkTheme: String = TerminalTheme.standardDark.id { didSet { store?.set(darkTheme, forKey: "themes.dark") } }
    /// The window takes its colour from the theme too.
    var tintsWindow: Bool = true { didSet { store?.set(tintsWindow, forKey: "themes.tintsWindow") } }
    /// The themes the user brought in.
    var ownThemes: [TerminalTheme] = [] { didSet { store?.set(list: ownThemes, "themes.own") } }
    /// From 0, tinted, to 1, clear.
    var transparency: Double = 0.5 { didSet { store?.set(transparency, forKey: "appearance.transparency") } }
    /// How strong the text of the panes not in use is.
    var inactiveStrength: Double = 0.82 { didSet { store?.set(inactiveStrength, forKey: "appearance.inactiveStrength") } }

    var paneStyle: PaneStyle = .comfortable { didSet { store?.set(paneStyle.rawValue, forKey: "interface.paneStyle") } }
    var paneHeaders: PaneHeaders = .always { didSet { store?.set(paneHeaders.rawValue, forKey: "interface.paneHeaders") } }

    /// The system's own when empty.
    var fontFamily: String = "" { didSet { store?.set(fontFamily, forKey: "terminal.fontFamily") } }
    var fontStyle: String = "Regular" { didSet { store?.set(fontStyle, forKey: "terminal.fontStyle") } }
    var fontSize: Double = Settings.usualFontSize { didSet { store?.set(fontSize, forKey: "terminal.fontSize") } }
    var lineHeight: Double = 1.6 { didSet { store?.set(lineHeight, forKey: "terminal.lineHeight") } }
    var hasThickStrokes: Bool = false { didSet { store?.set(hasThickStrokes, forKey: "terminal.hasThickStrokes") } }
    var joinsSymbols: Bool = false { didSet { store?.set(joinsSymbols, forKey: "terminal.joinsSymbols") } }
    var isDisplayP3: Bool = false { didSet { store?.set(isDisplayP3, forKey: "terminal.isDisplayP3") } }
    var usesOnlyThemeColors: Bool = false { didSet { store?.set(usesOnlyThemeColors, forKey: "terminal.usesOnlyThemeColors") } }
    /// The other 240 colours come from the theme too.
    var mixesAllColors: Bool = false { didSet { store?.set(mixesAllColors, forKey: "terminal.mixesAllColors") } }
    var boldIsBright: Bool = false { didSet { store?.set(boldIsBright, forKey: "terminal.boldIsBright") } }
    var cursor: CursorStyle = CursorStyle(shape: .block, blink: .off, thickness: 2, isRounded: true, isForced: false) {
        didSet {
            store?.set(cursor.shape.rawValue, forKey: "terminal.cursor")
            store?.set(cursor.blink.rawValue, forKey: "terminal.cursorBlink")
            store?.set(Double(cursor.thickness), forKey: "terminal.cursorThickness")
            store?.set(cursor.isRounded, forKey: "terminal.cursorIsRounded")
            store?.set(cursor.isForced, forKey: "terminal.cursorIsForced")
        }
    }
    var optionKey: OptionKey = .automatic { didSet { store?.set(optionKey.rawValue, forKey: "terminal.optionKey") } }
    /// Each pane goes on with the keyboard it was left with.
    var remembersKeyboard: Bool = false { didSet { store?.set(remembersKeyboard, forKey: "terminal.remembersKeyboard") } }
    var keepsTextReadable: Bool = true { didSet { store?.set(keepsTextReadable, forKey: "terminal.keepsTextReadable") } }
    var scrollback: Int = 10_000 { didSet { store?.set(scrollback, forKey: "terminal.scrollback") } }
    /// zsh says where its commands start and end, as fish does by itself.
    var marksCommands: Bool = true { didSet { store?.set(marksCommands, forKey: "terminal.marksCommands") } }
    var splitFolder: SplitFolder = .same { didSet { store?.set(splitFolder.rawValue, forKey: "terminal.splitFolder") } }
    var marksTabs: Bool = true { didSet { store?.set(marksTabs, forKey: "notifications.marksTabs") } }
    var showsNotifications: Bool = true { didSet { store?.set(showsNotifications, forKey: "notifications.shows") } }
    var badgesDock: Bool = true { didSet { store?.set(badgesDock, forKey: "notifications.badgesDock") } }
    var playsSounds: Bool = true { didSet { store?.set(playsSounds, forKey: "notifications.playsSounds") } }
    var soundsBell: Bool = true { didSet { store?.set(soundsBell, forKey: "notifications.soundsBell") } }
    /// Seconds after which the end of a command is worth telling; 0 for never.
    var longCommand: Int = 30 { didSet { store?.set(longCommand, forKey: "notifications.longCommand") } }
    /// Other apps can't read the keys while a password is typed.
    var securesPasswords: Bool = true { didSet { store?.set(securesPasswords, forKey: "terminal.securesPasswords") } }
    /// Windows, tabs and splits open again where they were.
    var reopensWindows: Bool = true { didSet { store?.set(reopensWindows, forKey: "general.reopensWindows") } }
    /// With what was on screen in them.
    var keepsScreens: Bool = false {
        didSet {
            store?.set(keepsScreens, forKey: "general.keepsScreens")
            if !keepsScreens, oldValue { SavedScreens.clear() }
        }
    }
    var asksBeforeClosing: Bool = true { didSet { store?.set(asksBeforeClosing, forKey: "general.asksBeforeClosing") } }

    var direction: TextDirection = .automatic { didSet { store?.set(direction.rawValue, forKey: "arabic.direction") } }
    var arabicStart: ArabicStart = .right { didSet { store?.set(arabicStart.rawValue, forKey: "arabic.start") } }
    var arabicFamily: String = "" { didSet { store?.set(arabicFamily, forKey: "arabic.fontFamily") } }
    var arabicStyle: String = "Regular" { didSet { store?.set(arabicStyle, forKey: "arabic.fontStyle") } }
    var arabicScale: Double = 1.22 { didSet { store?.set(arabicScale, forKey: "arabic.scale") } }
    var arrowsFollowScreen: Bool = true { didSet { store?.set(arrowsFollowScreen, forKey: "arabic.arrowsFollowScreen") } }

    /// The shortcuts the user changed. An empty one was removed.
    var shortcuts: [String: String] = [:] { didSet { store?.set(table: shortcuts, "shortcuts") } }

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
        font.joinsSymbols = joinsSymbols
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

    private init(store: SettingsStore?) {
        self.store = store
        guard let store else { return }
        load()
        store.onChange = { [weak self] in self?.load() }
        store.watch()
    }

    /// Makes the text file, with everything the user has changed.
    func createFile() { store?.createFile(keys: Self.keys) }
    /// Before the app goes.
    func flush() { store?.flush() }

    private static let keys = [
        "appearance.theme", "themes.light", "themes.dark", "themes.tintsWindow", "themes.own", "appearance.transparency",
        "appearance.inactiveStrength", "interface.paneStyle", "interface.paneHeaders", "terminal.fontFamily", "terminal.fontStyle",
        "terminal.fontSize", "terminal.lineHeight", "terminal.hasThickStrokes", "terminal.joinsSymbols", "terminal.isDisplayP3", "terminal.usesOnlyThemeColors",
        "terminal.mixesAllColors", "terminal.boldIsBright", "terminal.cursor", "terminal.cursorBlink", "terminal.cursorThickness",
        "terminal.cursorIsRounded", "terminal.cursorIsForced", "terminal.optionKey", "terminal.remembersKeyboard", "terminal.keepsTextReadable",
        "terminal.scrollback", "terminal.marksCommands", "terminal.splitFolder", "notifications.marksTabs", "notifications.shows", "notifications.badgesDock",
        "notifications.playsSounds", "notifications.soundsBell", "notifications.longCommand", "terminal.securesPasswords", "general.reopensWindows",
        "general.keepsScreens", "general.asksBeforeClosing", "arabic.direction", "arabic.start", "arabic.fontFamily", "arabic.fontStyle",
        "arabic.scale", "arabic.arrowsFollowScreen", "shortcuts",
    ]

    /// Reads all of it, at the start and after the file changed.
    private func load() {
        guard let store else { return }
        store.isLoading = true
        defer { store.isLoading = false }
        (hasFile, fileProblem) = (store.hasFile, store.problem)
        let usual = Self.usual
        func number(_ key: String, _ fallback: Double) -> Double { store.object(key) as? Double ?? fallback }
        func whole(_ key: String, _ fallback: Int) -> Int { store.object(key) as? Int ?? fallback }
        func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String { (store.object(key) as? String).flatMap { T(rawValue: $0) } ?? fallback }
        func within(_ range: ClosedRange<Double>, _ value: Double) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        func text(_ key: String, _ fallback: String) -> String { store.object(key) as? String ?? fallback }
        func flag(_ key: String, _ fallback: Bool) -> Bool { store.object(key) as? Bool ?? fallback }
        appearance = choice("appearance.theme", usual.appearance)
        lightTheme = text("themes.light", usual.lightTheme)
        darkTheme = text("themes.dark", usual.darkTheme)
        tintsWindow = flag("themes.tintsWindow", usual.tintsWindow)
        ownThemes = store.list(TerminalTheme.self, "themes.own") ?? usual.ownThemes
        transparency = number("appearance.transparency", usual.transparency)
        inactiveStrength = number("appearance.inactiveStrength", usual.inactiveStrength)
        paneStyle = choice("interface.paneStyle", usual.paneStyle)
        paneHeaders = choice("interface.paneHeaders", usual.paneHeaders)
        fontFamily = text("terminal.fontFamily", usual.fontFamily)
        fontStyle = text("terminal.fontStyle", usual.fontStyle)
        fontSize = within(Self.fontSizes, number("terminal.fontSize", usual.fontSize))
        lineHeight = within(Self.lineHeights, number("terminal.lineHeight", usual.lineHeight))
        hasThickStrokes = flag("terminal.hasThickStrokes", usual.hasThickStrokes)
        joinsSymbols = flag("terminal.joinsSymbols", usual.joinsSymbols)
        isDisplayP3 = flag("terminal.isDisplayP3", usual.isDisplayP3)
        usesOnlyThemeColors = flag("terminal.usesOnlyThemeColors", usual.usesOnlyThemeColors)
        mixesAllColors = flag("terminal.mixesAllColors", usual.mixesAllColors)
        boldIsBright = flag("terminal.boldIsBright", usual.boldIsBright)
        cursor = CursorStyle(shape: choice("terminal.cursor", usual.cursor.shape), blink: choice("terminal.cursorBlink", usual.cursor.blink),
                             thickness: within(1...5, number("terminal.cursorThickness", usual.cursor.thickness)), isRounded: flag("terminal.cursorIsRounded", usual.cursor.isRounded),
                             isForced: flag("terminal.cursorIsForced", usual.cursor.isForced))
        optionKey = choice("terminal.optionKey", usual.optionKey)
        remembersKeyboard = flag("terminal.remembersKeyboard", usual.remembersKeyboard)
        keepsTextReadable = flag("terminal.keepsTextReadable", usual.keepsTextReadable)
        scrollback = max(0, whole("terminal.scrollback", usual.scrollback))
        marksCommands = flag("terminal.marksCommands", usual.marksCommands)
        splitFolder = choice("terminal.splitFolder", usual.splitFolder)
        marksTabs = flag("notifications.marksTabs", usual.marksTabs)
        showsNotifications = flag("notifications.shows", usual.showsNotifications)
        badgesDock = flag("notifications.badgesDock", usual.badgesDock)
        playsSounds = flag("notifications.playsSounds", usual.playsSounds)
        soundsBell = flag("notifications.soundsBell", usual.soundsBell)
        longCommand = max(0, whole("notifications.longCommand", usual.longCommand))
        securesPasswords = flag("terminal.securesPasswords", usual.securesPasswords)
        reopensWindows = flag("general.reopensWindows", usual.reopensWindows)
        keepsScreens = flag("general.keepsScreens", usual.keepsScreens)
        asksBeforeClosing = flag("general.asksBeforeClosing", usual.asksBeforeClosing)
        direction = choice("arabic.direction", usual.direction)
        arabicStart = choice("arabic.start", usual.arabicStart)
        arabicFamily = text("arabic.fontFamily", usual.arabicFamily)
        arabicStyle = text("arabic.fontStyle", usual.arabicStyle)
        arabicScale = within(Self.arabicScales, number("arabic.scale", usual.arabicScale))
        arrowsFollowScreen = flag("arabic.arrowsFollowScreen", usual.arrowsFollowScreen)
        shortcuts = store.table("shortcuts") ?? usual.shortcuts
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
