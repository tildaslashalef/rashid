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

    var fontSize: Double { didSet { defaults.set(fontSize, forKey: "terminal.fontSize") } }
    var cursorShape: CursorShape { didSet { defaults.set(cursorShape.rawValue, forKey: "terminal.cursor") } }
    var keepsTextReadable: Bool { didSet { defaults.set(keepsTextReadable, forKey: "terminal.keepsTextReadable") } }
    var scrollback: Int { didSet { defaults.set(scrollback, forKey: "terminal.scrollback") } }
    var splitFolder: SplitFolder { didSet { defaults.set(splitFolder.rawValue, forKey: "terminal.splitFolder") } }
    var asksBeforeClosing: Bool { didSet { defaults.set(asksBeforeClosing, forKey: "general.asksBeforeClosing") } }

    var direction: TextDirection { didSet { defaults.set(direction.rawValue, forKey: "arabic.direction") } }
    var arabicScale: Double { didSet { defaults.set(arabicScale, forKey: "arabic.scale") } }
    var arrowsFollowScreen: Bool { didSet { defaults.set(arrowsFollowScreen, forKey: "arabic.arrowsFollowScreen") } }

    /// The shortcuts the user changed. An empty one was removed.
    var shortcuts: [String: String] { didSet { defaults.set(shortcuts, forKey: "shortcuts") } }

    static let fontSizes = 9.0...28.0
    static let arabicScales = 1.0...1.45

    private init() {
        func number(_ key: String, _ fallback: Double) -> Double { AppData.defaults.object(forKey: key) as? Double ?? fallback }
        func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            guard let saved = AppData.defaults.string(forKey: key), let value = T(rawValue: saved) else { return fallback }
            return value
        }
        func flag(_ key: String, _ fallback: Bool) -> Bool { AppData.defaults.object(forKey: key) as? Bool ?? fallback }
        appearance = choice("appearance.theme", .system)
        transparency = number("appearance.transparency", 0.5)
        inactiveStrength = number("appearance.inactiveStrength", 0.82)
        fontSize = min(max(number("terminal.fontSize", 13), Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
        cursorShape = choice("terminal.cursor", .block)
        keepsTextReadable = flag("terminal.keepsTextReadable", true)
        scrollback = AppData.defaults.object(forKey: "terminal.scrollback") as? Int ?? 10_000
        splitFolder = choice("terminal.splitFolder", .same)
        asksBeforeClosing = flag("general.asksBeforeClosing", true)
        direction = choice("arabic.direction", .automatic)
        arabicScale = min(max(number("arabic.scale", 1.22), Self.arabicScales.lowerBound), Self.arabicScales.upperBound)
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
