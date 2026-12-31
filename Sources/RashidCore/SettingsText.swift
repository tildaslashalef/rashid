import Foundation

/// The settings as the user reads and edits them: a JSON object, with the
/// keys in order so that a change shows as one line. What Rashid doesn't
/// know in it stays as it is.
public struct SettingsText {
    public private(set) var values: [String: Any] = [:]

    public init() {}

    /// Nil when the text isn't a JSON object. An empty one is a start.
    public init?(_ data: Data) {
        if String(decoding: data, as: UTF8.self).allSatisfy(\.isWhitespace) { return }
        guard let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        self.values = values
    }

    public mutating func set(_ value: Any, for key: String) {
        guard JSONSerialization.isValidJSONObject([value]) else { return }
        // Numbers are written as the user would, not as the machine has them.
        values[key] = (value as? Double).flatMap { type(of: value) == Double.self ? NSDecimalNumber(string: "\(($0 * 1000).rounded() / 1000)") : nil } ?? value
    }

    public var data: Data {
        guard let data = try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return Data() }
        return data + Data("\n".utf8)
    }
}
