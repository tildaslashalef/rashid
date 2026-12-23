import AppKit
import RashidCore

/// The terminal as a text area that VoiceOver reads by line, word and
/// letter: the rows in view, each in the order it is read, with a cursor and
/// with places on screen that follow the letters, also in Arabic.
extension TerminalView {
    private var spoken: ScreenText {
        if let kept = spokenText { return kept }
        let made = ScreenText(screen)
        spokenText = made
        return made
    }

    /// Tells VoiceOver what changed. Without it nothing asks, and nothing is
    /// worked out.
    func tellAssistants(old: Screen) {
        spokenText = nil
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        if old.rows != screen.rows { NSAccessibility.post(element: self, notification: .valueChanged) }
        if old.cursor != screen.cursor || old.selections != screen.selections { NSAccessibility.post(element: self, notification: .selectedTextChanged) }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityRoleDescription() -> String? { "terminal" }
    override func accessibilityLabel() -> String? { "Terminal" }
    override func isAccessibilityFocused() -> Bool { window?.firstResponder === self }
    override func setAccessibilityFocused(_ focused: Bool) { if focused { window?.makeFirstResponder(self) } }

    override func accessibilityValue() -> Any? { spoken.text }
    override func accessibilityNumberOfCharacters() -> Int { spoken.text.length }
    override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: spoken.text.length) }

    override func accessibilitySelectedText() -> String? { selectedText ?? "" }

    override func accessibilitySelectedTextRange() -> NSRange {
        let parts = screen.selections.enumerated().compactMap { row, columns in columns.flatMap { spoken.range(row: row, columns: $0) } }
        if let first = parts.first { return parts.dropFirst().reduce(first) { $0.union($1) } }
        return NSRange(location: spoken.cursor ?? 0, length: 0)
    }

    override func accessibilityInsertionPointLineNumber() -> Int { spoken.cursor.map(spoken.line(at:)) ?? 0 }
    override func accessibilityLine(for index: Int) -> Int { spoken.line(at: index) }
    override func accessibilityRange(forLine line: Int) -> NSRange {
        guard spoken.lines.indices.contains(line) else { return NSRange(location: NSNotFound, length: 0) }
        // With its line break, as text areas do.
        return NSRange(location: spoken.lines[line].location, length: spoken.lines[line].length + 1)
    }

    override func accessibilityString(for range: NSRange) -> String? { spoken.inside(range).map(spoken.text.substring(with:)) }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? { accessibilityString(for: range).map { NSAttributedString(string: $0) } }
    override func accessibilityRange(for index: Int) -> NSRange {
        (0..<spoken.text.length).contains(index) ? spoken.text.rangeOfComposedCharacterSequence(at: index) : NSRange(location: NSNotFound, length: 0)
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        guard let window, let range = spoken.inside(range) else { return .zero }
        var frame = NSRect.null
        for (row, columns) in spoken.cells(of: range) {
            let all = shape(row).edges
            let edges = all[columns.clamped(to: 0...all.count - 1)]
            guard let left = edges.map(\.lowerBound).min(), let right = edges.map(\.upperBound).max() else { continue }
            frame = frame.union(NSRect(x: Self.inset.left + left, y: Self.inset.top + CGFloat(row - screen.above) * fonts.cell.height, width: right - left, height: fonts.cell.height))
        }
        if frame.isNull { frame = cursorRect ?? .zero }
        return window.convertToScreen(convert(frame, to: nil))
    }

    override func accessibilityRange(for point: NSPoint) -> NSRange {
        guard let window else { return NSRange(location: NSNotFound, length: 0) }
        let place = convert(window.convertPoint(fromScreen: point), from: nil)
        let line = (place.y - Self.inset.top) / fonts.cell.height
        guard line >= 0, line < CGFloat(screen.rows.count) else { return NSRange(location: NSNotFound, length: 0) }
        let row = Int(line) + screen.above
        guard screen.rows.indices.contains(row), let column = shape(row).edges.firstIndex(where: { $0.contains(place.x - Self.inset.left) }) else { return NSRange(location: NSNotFound, length: 0) }
        return spoken.range(row: row, columns: column...column) ?? NSRange(location: NSNotFound, length: 0)
    }
}
