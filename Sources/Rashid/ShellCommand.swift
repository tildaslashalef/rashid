import Foundation

/// The `rashid` command, for opening folders from any shell. It is a link
/// into the app, so that it goes on fitting the app that is installed.
enum ShellCommand {
    private static let source = Bundle.main.resourceURL?.appending(path: "bin/rashid", directoryHint: .notDirectory)
    private static let link = URL.homeDirectory.appending(path: ".local/bin/rashid", directoryHint: .notDirectory)

    static let place = "~/.local/bin/rashid"

    static var isInstalled: Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == source?.path }

    static func install() throws {
        guard let source else { return }
        let files = FileManager.default
        try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Only a link that led to a Rashid before is replaced.
        if let old = try? files.destinationOfSymbolicLink(atPath: link.path), old.hasSuffix(".app/Contents/Resources/bin/rashid") { try files.removeItem(at: link) }
        try files.createSymbolicLink(at: link, withDestinationURL: source)
    }

    static func remove() throws { if isInstalled { try FileManager.default.removeItem(at: link) } }
}
