import Foundation

/// Turns the HTML the library writes into one that keeps its colours in mail
/// and documents, which drop style sheets, and in which each line has its own
/// direction, as in the terminal.
enum ColoredText {
    static func html(_ raw: String, foreground: RGB, background: RGB) -> String {
        let colors = Dictionary(raw.matches(of: /(--vt-palette-\d+): (#[0-9a-f]+);/).map { (String($0.1), String($0.2)) }, uniquingKeysWith: { first, _ in first })
        var body = Substring(raw)
        if let end = raw.range(of: "</style>") { body = raw[end.upperBound...] }
        // The library puts everything in one block, and each colour in one
        // of its own that can go on over several lines.
        if body.hasPrefix("<div"), let start = body.firstIndex(of: ">"), body.hasSuffix("</div>") { body = body[body.index(after: start)...].dropLast(6) }

        var lines: [String] = [""]
        var style: String?
        func put(_ text: String) { lines[lines.count - 1] += text }
        while let first = body.first {
            if first == "\n" || first == "\r\n" {
                body = body.dropFirst()
                if style != nil { put("</span>") }
                lines.append(style.map { "<span style=\"\($0)\">" } ?? "")
            } else if body.hasPrefix("<div style=\""), let end = body.range(of: "\">") {
                let own = body[body.index(body.startIndex, offsetBy: 12)..<end.lowerBound].replacing("display: inline;", with: "")
                    .replacing(/var\((--vt-palette-\d+)\)/) { colors[String($0.1)] ?? "inherit" }
                style = String(own)
                put("<span style=\"\(own)\">")
                body = body[end.upperBound...]
            } else if body.hasPrefix("</div>") {
                if style != nil { put("</span>") }
                style = nil
                body = body.dropFirst(6)
            } else {
                let end = body.dropFirst().firstIndex { $0 == "<" || $0.isNewline } ?? body.endIndex
                put(letters(body[..<end]))
                body = body[end...]
            }
        }
        return "<meta charset=\"utf-8\"><div style=\"font-family: ui-monospace, Menlo, monospace; white-space: pre-wrap; color: \(hex(foreground)); background-color: \(hex(background));\">"
            + lines.map { "<div dir=\"auto\">\($0.isEmpty ? "<br>" : $0)</div>" }.joined() + "</div>"
    }

    /// The library writes every letter outside ASCII as a number.
    private static func letters(_ text: Substring) -> String {
        Script.withoutForms(String(text).replacing(/&#(\d+);/) { match in
            guard let value = UInt32(match.1), value > 0x7F, let scalar = Unicode.Scalar(value) else { return String(match.0) }
            return String(Character(scalar))
        })
    }

    private static func hex(_ color: RGB) -> String { String(format: "#%02x%02x%02x", color.r, color.g, color.b) }
}
