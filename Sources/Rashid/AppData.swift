import Foundation

/// Where Rashid keeps its settings.
///
/// An installed Rashid uses its own defaults domain. A development bundle,
/// which scripts/bundle.sh marks RashidDevelopment in its Info.plist, keeps
/// them in data/ beside the app (build/data), so running it leaves nothing
/// in ~/Library. Without a bundle, as in the tests, they go into a temporary
/// folder.
enum AppData {
    static let isBundled = Bundle.main.bundleIdentifier == "dev.nuclis.rashid"

    static let developmentRoot: URL? = {
        guard isBundled else { return URL.temporaryDirectory.appending(path: "rashid-\(getpid())", directoryHint: .isDirectory) }
        guard Bundle.main.infoDictionary?["RashidDevelopment"] as? Bool == true else { return nil }
        return Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "data", directoryHint: .isDirectory)
    }()

    static var isDevelopment: Bool { developmentRoot != nil }

    /// For what is too big for settings.
    static var folder: URL { developmentRoot ?? URL.applicationSupportDirectory.appending(path: "Rashid", directoryHint: .isDirectory) }

    /// The settings as text, when the user made that file.
    static var settingsFile: URL {
        developmentRoot?.appending(path: "settings.json") ?? URL.homeDirectory.appending(path: ".config/rashid/settings.json", directoryHint: .notDirectory)
    }

    static let defaults: UserDefaults = {
        guard let root = developmentRoot else { return .standard }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return UserDefaults(suiteName: root.appending(path: "dev.nuclis.rashid").path) ?? .standard
    }()

    /// What makes zsh mark its commands (Support/shell). Looked for each time:
    /// without it, as when Rashid was moved meanwhile, zsh would read nothing
    /// of the user's either.
    static var zshMarks: String? {
        let folder = Bundle.main.resourceURL?.appending(path: "shell/zsh", directoryHint: .isDirectory).path
        return folder.flatMap { FileManager.default.isReadableFile(atPath: $0 + "/.zshenv") ? $0 : nil }
    }

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
}
