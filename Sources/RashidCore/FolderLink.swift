import Foundation

/// A rashid:// link: rashid://open?path=/Users/me/project. It can name a
/// folder and nothing else, since any page can hold one. Whoever opens it is
/// asked first, and sees where it leads.
public struct FolderLink: Equatable, Sendable {
    public let path: String

    public init?(_ url: URL, home: String = NSHomeDirectory()) {
        guard url.scheme?.lowercased() == "rashid", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.host == "open", parts.path.isEmpty || parts.path == "/", parts.user == nil, parts.port == nil,
              let items = parts.queryItems, items.count == 1, items[0].name == "path", var path = items[0].value, path.utf8.count <= 1024 else { return nil }
        if path == "~" || path.hasPrefix("~/") { path = home + path.dropFirst() }
        // Nothing that could make the path look like another one.
        guard path.hasPrefix("/"), path.unicodeScalars.allSatisfy({ ![.control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned].contains($0.properties.generalCategory) }) else { return nil }
        self.path = (path as NSString).standardizingPath
    }

    /// The link to a folder.
    public static func url(to path: String) -> URL? {
        var parts = URLComponents()
        (parts.scheme, parts.host, parts.queryItems) = ("rashid", "open", [URLQueryItem(name: "path", value: path)])
        return parts.url
    }
}
