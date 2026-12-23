import Foundation

/// Reads the theme files of other terminals.
public enum ThemeFile {
    public enum Problem: LocalizedError {
        case unreadable
        case incomplete([String])

        public var errorDescription: String? {
            switch self {
            case .unreadable: "This isn't a Ghostty or iTerm theme file."
            case .incomplete(let missing): "This theme file has no \(missing.formatted(.list(type: .and)))."
            }
        }
    }

    /// A Ghostty theme, or the colours iTerm exports.
    public static func read(_ data: Data, name: String) throws -> TerminalTheme {
        let found = iTerm(data) ?? ghostty(String(decoding: data, as: UTF8.self))
        guard !found.isEmpty else { throw Problem.unreadable }
        var missing = ["background", "foreground"].filter { found[$0] == nil }
        let ansi = (0..<16).map { found["\($0)"] }
        if ansi.prefix(8).contains(nil) { missing.append("palette") }
        guard missing.isEmpty else { throw Problem.incomplete(missing) }
        // The bright ones may be left out.
        let colors = (0..<16).map { ansi[$0] ?? ansi[$0 - 8]! }
        return TerminalTheme(id: "own-" + UUID().uuidString, name: name, background: found["background"]!, foreground: found["foreground"]!,
                             cursor: found["cursor"], ansi: colors)
    }

    private static func ghostty(_ text: String) -> [String: RGB] {
        var found: [String: RGB] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            switch parts[0] {
            case "background", "foreground": found[parts[0]] = RGB(hex: value)
            case "cursor-color": found["cursor"] = RGB(hex: value)
            case "palette":
                let entry = value.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if entry.count == 2, let index = Int(entry[0]), (0..<16).contains(index) { found["\(index)"] = RGB(hex: entry[1]) }
            default: break
            }
        }
        return found
    }

    private static func iTerm(_ data: Data) -> [String: RGB]? {
        guard let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        func color(_ key: String) -> RGB? {
            guard let parts = list[key] as? [String: Any] else { return nil }
            let values = ["Red", "Green", "Blue"].compactMap { (parts["\($0) Component"] as? NSNumber)?.doubleValue }
            guard values.count == 3, values.allSatisfy(\.isFinite) else { return nil }
            let bytes = values.map { UInt8((min(max($0, 0), 1) * 255).rounded()) }
            return RGB(bytes[0], bytes[1], bytes[2])
        }
        var found: [String: RGB] = [:]
        found["background"] = color("Background Color")
        found["foreground"] = color("Foreground Color")
        found["cursor"] = color("Cursor Color")
        for index in 0..<16 { found["\(index)"] = color("Ansi \(index) Color") }
        return found
    }
}
