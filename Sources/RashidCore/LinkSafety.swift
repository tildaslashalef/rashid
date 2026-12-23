import UniformTypeIdentifiers

/// Which files a click in a terminal may hand to the app they belong to.
public enum LinkSafety {
    /// Text that stays text in any app: notes, code, data. Not scripts, web
    /// pages, SVG, profiles and other XML, which an app may act on.
    public static func isInert(_ type: UTType) -> Bool {
        let active: [UTType] = [.script, .html, .xml, .svg, .propertyList]
        guard !active.contains(where: type.conforms) else { return false }
        return [.plainText, .sourceCode, .json, .yaml, .commaSeparatedText, .tabSeparatedText, .log].contains(where: type.conforms)
    }
}
