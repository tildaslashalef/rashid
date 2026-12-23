import Foundation

/// Text from a program, for showing outside its pane: one line, without
/// anything that could make it read as something else.
public enum PlainText {
    public static func line(_ text: String, limit: Int = 300) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars.prefix(limit) {
            if Script.controlsDirection(scalar.value) { continue }
            out.append(scalar.properties.generalCategory == .control ? " " : scalar)
        }
        return String(out).trimmingCharacters(in: .whitespaces)
    }
}
