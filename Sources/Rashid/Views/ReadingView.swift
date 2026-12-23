import AppKit
import RashidCore
import SwiftUI

/// The last output or the selected text as a page, over its pane: paragraphs
/// in a font for reading, broken at words, each in its own direction.
struct ReadingView: View {
    var pane: Pane
    var page: Page
    var close: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        ReadingText(pane: pane, content: PageText(page: page, theme: theme.terminal, size: Settings.shared.fontSize, font: Settings.shared.font), close: close)
            .overlay(alignment: .topTrailing) {
                IconButton(action: .readingView, title: "Close, esc", showsShortcut: false, perform: close) { _ in LineIcon.close }
                    .padding(4).floatingGlass(radius: 17).padding(8).padding(.trailing, NSScroller.preferredScrollerStyle == .legacy ? 14 : 0)
            }
            .overlay(alignment: .bottom) {
                if page.isCut {
                    Text("Only the beginning is shown").font(.system(size: 12)).foregroundStyle(theme.muted)
                        .padding(.horizontal, 12).frame(height: 28).floatingGlass(radius: 10).padding(10)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Reading view")
    }
}

/// What the page looks like. Compared, so that it is only set anew when
/// something of it changed.
private struct PageText: Equatable {
    var page: Page
    var theme: TerminalTheme
    var size: CGFloat
    var font: FontChoice

    private var textSize: CGFloat { (size * 1.2).rounded() }

    func make() -> NSAttributedString {
        let out = NSMutableAttributedString()
        for part in page.parts {
            if out.length > 0 { out.append(NSAttributedString(string: "\n", attributes: part.isApart ? [.original: "\n\n"] : [:])) }
            out.append(part.kind == .fixed ? fixed(part) : flowing(part))
        }
        return out
    }

    private func style(_ part: Page.Part, spacing: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = part.isRightToLeft ? .rightToLeft : .leftToRight
        style.paragraphSpacingBefore = part.isApart ? textSize * 0.8 : textSize * 0.25
        style.lineHeightMultiple = spacing
        return style
    }

    private func flowing(_ part: Page.Part) -> NSAttributedString {
        // Arabic letters are smaller than Latin ones of the same size.
        let size = part.isRightToLeft ? (textSize * 1.14).rounded() : textSize
        let style = style(part, spacing: part.isRightToLeft ? 1.2 : 1.25)
        let step = textSize * 1.6, inset = CGFloat(part.level) * step
        (style.firstLineHeadIndent, style.headIndent) = (inset, inset)
        var lead = ""
        if case .item(let marker) = part.kind {
            style.firstLineHeadIndent = max(0, inset - step)
            // From the left it counts from the edge, from the right from
            // where the line starts.
            style.tabStops = [NSTextTab(textAlignment: .natural, location: part.isRightToLeft ? step : inset)]
            lead = marker + "\t"
        }
        let out = NSMutableAttributedString(string: lead + part.text, attributes: [.font: reading(size), .foregroundColor: NSColor(Color(theme.foreground)), .paragraphStyle: style])
        let start = (lead as NSString).length
        if start > 0 { out.addAttribute(.original, value: " ", range: NSRange(location: start - 1, length: 1)) }
        for stretch in part.stretches {
            let direction: NSWritingDirection = stretch.isRightToLeft ? .rightToLeft : .leftToRight
            out.addAttribute(.writingDirection, value: [direction.rawValue | NSWritingDirectionFormatType.embedding.rawValue],
                             range: NSRange(location: start + stretch.range.location, length: stretch.range.length))
        }
        return out
    }

    private func fixed(_ part: Page.Part) -> NSAttributedString {
        let style = style(part, spacing: 1.15)
        let inset = CGFloat(part.level) * textSize * 1.6
        (style.firstLineHeadIndent, style.headIndent) = (inset, inset)
        // Its lines are lines of one thing.
        let text = part.text.replacing("\n", with: "\u{2028}")
        let out = NSMutableAttributedString(string: text, attributes: [.font: Fonts(font, backingScale: 2).plain, .foregroundColor: NSColor(Color(theme.foreground)), .paragraphStyle: style])
        let advance = ("0" as NSString).size(withAttributes: [.font: Fonts(font, backingScale: 2).plain]).width
        for column in part.columns {
            out.addAttribute(.writingDirection, value: [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.embedding.rawValue], range: column)
            // Joined letters are narrower than their cells: the space after
            // them makes up for it.
            let cell = out.attributedSubstring(from: column), letters = cell.string.unicodeScalars.count { !$0.properties.isDiacritic && $0.properties.canonicalCombiningClass == .notReordered }
            let missing = CGFloat(letters) * advance - cell.size().width
            if abs(missing) > 0.5, column.upperBound < out.length { out.addAttribute(.kern, value: missing, range: NSRange(location: column.upperBound, length: 1)) }
        }
        return out
    }

    /// The system's font for reading, with the Arabic one the user chose.
    private func reading(_ size: CGFloat) -> NSFont {
        let system = NSFont.systemFont(ofSize: size)
        guard !font.arabicFamily.isEmpty else { return system }
        let arabic = NSFontDescriptor(fontAttributes: [.family: font.arabicFamily])
        return NSFont(descriptor: system.fontDescriptor.addingAttributes([.cascadeList: [arabic]]), size: size) ?? system
    }
}

extension NSAttributedString.Key {
    /// What is copied in place of a character that only arranges the page.
    fileprivate static let original = NSAttributedString.Key("dev.nuclis.rashid.original")
}

private struct ReadingText: NSViewRepresentable {
    var pane: Pane
    var content: PageText
    var close: () -> Void

    final class Coordinator { var shown: PageText? }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let text = PageTextView(usingTextLayoutManager: true)
        text.isEditable = false
        text.isRichText = true
        text.drawsBackground = false
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.textContainer?.widthTracksTextView = true
        text.pane = pane
        text.close = close
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = text
        pane.readingText = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? PageTextView, context.coordinator.shown != content else { return }
        context.coordinator.shown = content
        text.textStorage?.setAttributedString(content.make())
        text.selectedTextAttributes = [.backgroundColor: NSColor(Color(content.theme.ansi[content.theme.accent])).withAlphaComponent(content.theme.isDark ? 0.30 : 0.24)]
        text.columnWidth = content.size * 1.2 * 42
    }
}

/// The page. It has the keyboard while it is open: Escape closes it, Space
/// goes on.
final class PageTextView: NSTextView {
    weak var pane: Pane?
    var close: () -> Void = {}
    /// Lines longer than this are hard to follow.
    var columnWidth: CGFloat = 640 { didSet { center() } }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        center()
    }

    private func center() {
        let side = ((bounds.width - columnWidth) / 2).rounded()
        // In a narrow pane the first line starts under the close button.
        let inset = NSSize(width: max(24, side), height: side < 64 ? 48 : 28)
        if textContainerInset != inset { textContainerInset = inset }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { pane?.workspace?.focusActive() }
    }

    override func becomeFirstResponder() -> Bool {
        if let pane { pane.workspace?.activate(pane) }
        return super.becomeFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = KeyModifiers(event.modifierFlags).subtracting(.capsLock)
        switch event.keyCode {
        case KeyCode.escape: close()
        case 49 where modifiers.isEmpty: scrollPageDown(nil)
        case 49 where modifiers == .shift: scrollPageUp(nil)
        case KeyCode.down where modifiers.isEmpty: scrollLines(3)
        case KeyCode.up where modifiers.isEmpty: scrollLines(-3)
        default: super.keyDown(with: event)
        }
    }

    private func scrollLines(_ count: CGFloat) {
        guard let clip = enclosingScrollView?.contentView else { return }
        let y = min(max(0, clip.bounds.minY + count * 24), max(0, frame.height - clip.bounds.height))
        clip.scroll(to: NSPoint(x: 0, y: y))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func copy(_ sender: Any?) {
        let range = selectedRange()
        guard range.length > 0 else { return }
        var text = ""
        textStorage?.enumerateAttribute(.original, in: range) { original, range, _ in text += original as? String ?? (string as NSString).substring(with: range) }
        NSPasteboard.copy(text.replacing("\u{2028}", with: "\n"))
    }
}
