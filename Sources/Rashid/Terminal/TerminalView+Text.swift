import AppKit
import RashidCore

extension TerminalView {
    // MARK: Clipboard

    @objc func copy(_ sender: Any?) {
        guard let text = selectedText, !text.isEmpty else { return }
        NSPasteboard.copy(text)
    }

    /// For mail and documents. Where only text goes, it is the same text.
    @objc func copyWithColors(_ sender: Any?) {
        guard let text = selectedText, !text.isEmpty else { return }
        NSPasteboard.copy(text)
        if block == nil, let html = session.selectedHTML(foreground: palette.foreground, background: palette.background) { NSPasteboard.current.setString(html, forType: .html) }
    }

    @objc func paste(_ sender: Any?) {
        if let text = NSPasteboard.current.string(forType: .string) { insert(pasted: text) }
    }

    override func selectAll(_ sender: Any?) { session.selectAll() }

    func insert(pasted text: String) {
        typedKeys.clear()
        let waiting = send(pasted: text)
        guard !waiting.isEmpty else { return }
        let alert = NSAlert()
        let lines = text.split(whereSeparator: \.isNewline).count
        alert.messageText = lines > 1 ? "Paste \(lines) lines?" : "Paste text that ends a line?"
        alert.informativeText = "The program will run each line as it arrives."
        alert.addButton(withTitle: "Paste")
        alert.addButton(withTitle: "Cancel")
        guard let window else { return }
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { for session in waiting { _ = session.paste(text, confirmed: true) } }
        }
    }

    // MARK: Inspecting

    struct Inspection {
        struct Run: Identifiable {
            var id: Int
            var text: String
            var level: UInt8
            /// In the text, and on screen, counted from 1.
            var columns: ClosedRange<Int>
            var places: ClosedRange<Int>
            var isRightToLeft: Bool { level & 1 == 1 }
        }
        var runs: [Run]
        var isReordered: Bool
    }

    /// The runs of a row, in the order they are read.
    func inspect(row: Int) -> Inspection? {
        guard screen.rows.indices.contains(row) else { return nil }
        let cells = screen.rows[row].cells, order = orders[row]
        let end = screen.rows[row].textEnd
        var runs: [Inspection.Run] = []
        var start = 0
        while start < end {
            var stop = start + 1
            while stop < end, order.levels[stop] == order.levels[start], abs(order.visual[stop] - order.visual[stop - 1]) == 1 { stop += 1 }
            let places = order.visual[start..<stop]
            var text = String.UnicodeScalarView()
            for cell in cells[start..<stop] where cell.width != .tail {
                text.append(Unicode.Scalar(cell.scalar == 0 ? 0x20 : cell.scalar) ?? " ")
                text.append(contentsOf: cell.marks.compactMap(Unicode.Scalar.init))
            }
            runs.append(.init(id: start, text: String(text), level: order.levels[start], columns: start + 1...stop, places: places.min()! + 1...places.max()! + 1))
            start = stop
        }
        return Inspection(runs: runs, isReordered: order.isReordered)
    }

    override func accessibilityValue() -> Any? { session.allText }
}
