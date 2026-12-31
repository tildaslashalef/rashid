import Darwin
import UniformTypeIdentifiers

/// Which files a click in a terminal may hand to the app they belong to.
public enum LinkSafety {
    /// A file link names the Mac that the file is on. This one, however its
    /// name is written: with capitals or without, with ".local" or without.
    public static func isThisMac(_ host: String, name: String = hostName) -> Bool {
        func plain(_ name: String) -> String {
            let name = name.lowercased()
            return name.hasSuffix(".local") ? String(name.dropLast(6)) : name
        }
        return host.isEmpty || host.lowercased() == "localhost" || !plain(name).isEmpty && plain(host) == plain(name)
    }

    /// What programs call this Mac.
    public static var hostName: String {
        var name = [CChar](repeating: 0, count: 256)
        guard gethostname(&name, name.count - 1) == 0 else { return "" }
        return String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Text that stays text in any app: notes, code, data. Not scripts, web
    /// pages, SVG, profiles and other XML, which an app may act on.
    public static func isInert(_ type: UTType) -> Bool {
        let active: [UTType] = [.script, .html, .xml, .svg, .propertyList]
        guard !active.contains(where: type.conforms) else { return false }
        return [.plainText, .sourceCode, .json, .yaml, .commaSeparatedText, .tabSeparatedText, .log].contains(where: type.conforms)
    }
}
