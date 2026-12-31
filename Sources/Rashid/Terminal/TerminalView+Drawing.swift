import AppKit
import RashidCore

extension TerminalView {
    // MARK: Drawing

    var isActive: Bool { (window?.isKeyWindow == true || Development.actsActive) && window?.firstResponder === self }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, !screen.rows.isEmpty else { return }
        Development.clock?.draw(self)
        context.setShouldSmoothFonts(false)
        let height = fonts.cell.height
        let first = max(screen.above, screen.above + Int((dirtyRect.minY - Self.inset.top) / height) - 1)
        let last = min(screen.rows.count - 1, screen.above + Int((dirtyRect.maxY - Self.inset.top) / height) + 1)
        guard first <= last else { return }
        let rows = first...last
        if let inspectedRow, rows.contains(inspectedRow) {
            context.setFillColor(painter.color(palette.cursor, opacity: 0.14))
            context.fill(rect(ofRow: inspectedRow))
        }
        // A command that failed, beside the line it was typed in.
        context.setFillColor(painter.color(palette.ansi.count > 1 ? palette.ansi[1] : palette.foreground))
        for (row, command) in screen.commands where command.hasFailed && rows.contains(row) {
            context.addPath(CGPath(roundedRect: rect(ofRow: row).insetBy(dx: 0, dy: 3).divided(atDistance: 3, from: .minXEdge).slice.offsetBy(dx: 5, dy: 0),
                                   cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
            context.fillPath()
        }
        context.setFillColor(painter.color(palette.cursor))
        for row in screen.bookmarks where rows.contains(row) {
            context.fillEllipse(in: CGRect(x: 9, y: rect(ofRow: row).midY - 2.5, width: 5, height: 5))
        }
        // From the bottom up. Each pass goes over all the rows, because
        // pictures and tall letters reach into others.
        context.saveGState()
        context.translateBy(x: Self.inset.left, y: 0)
        drawPictures(.belowBackground, in: rows, context)
        for row in rows {
            painter.drawBackground(screen.rows[row], shape: shape(row), top: rect(ofRow: row).minY, selection: screen.selections[row], in: context)
            drawBlock(row, context)
        }
        drawPictures(.belowText, in: rows, context)
        for row in rows {
            drawHighlights(row, context)
            if row == screen.cursor?.row { drawCursor(context, origin: Self.inset.left) }
            painter.drawText(screen.rows[row], shape: shape(row), top: rect(ofRow: row).minY, in: context)
            drawLink(row, context)
            drawKeySelection(row, context)
        }
        drawPictures(.aboveText, in: rows, context)
        context.restoreGState()
        drawMarkedText(context)
        drawScrollbar(context)
    }

    private func drawPictures(_ layer: ScreenPicture.Layer, in rows: ClosedRange<Int>, _ context: CGContext) {
        for picture in screen.pictures where picture.layer == layer && picture.row <= rows.upperBound && picture.row + picture.rows > rows.lowerBound {
            painter.draw(picture, at: CGPoint(x: CGFloat(picture.column) * fonts.cell.width, y: rect(ofRow: picture.row).minY), in: context)
        }
    }

    func drawCursor(_ context: CGContext, origin: CGFloat) {
        guard let cursor = screen.cursor, cursor.visible, marked.length == 0, let place = cursorRect else { return }
        if isActive, isBlinkedOff { return }
        cursorStyle.draw(isActive ? cursor.shape : .hollow, in: place.offsetBy(dx: -origin, dy: 0), isRightToLeft: orders[cursor.row].isRightToLeft(cursor.column),
                         isEmpty: screen.rows[cursor.row].cells[cursor.column].isBlank, painter: painter, context: context)
    }

    func restartBlink() {
        blinkTimer?.invalidate()
        blinkTimer = nil
        isBlinkedOff = false
        guard let interval = cursorStyle.blink.interval, isActive else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.blink() }
        }
        RunLoop.main.add(timer, forMode: .common)
        blinkTimer = timer
    }

    func blink() {
        guard isActive, window != nil else { restartBlink(); return }
        isBlinkedOff.toggle()
        if let rect = cursorRect { setNeedsDisplay(rect.insetBy(dx: -2, dy: 0)) }
    }

    /// Text an input method is still working on, over the cursor.
    func drawMarkedText(_ context: CGContext) {
        guard marked.length > 0, let cursor = cursorRect else { return }
        let text = NSMutableAttributedString(attributedString: marked)
        text.setAttributes([
            .font: fonts.plain,
            .foregroundColor: NSColor(cgColor: painter.color(palette.foreground)) ?? .labelColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ], range: NSRange(location: 0, length: text.length))
        let size = text.size()
        let x = min(cursor.minX, max(Self.inset.left, bounds.width - Self.inset.right - size.width))
        let box = CGRect(x: x, y: cursor.minY, width: size.width, height: cursor.height)
        context.setFillColor(painter.color(palette.background))
        context.fill(box)
        text.draw(at: CGPoint(x: x, y: cursor.minY + (cursor.height - size.height) / 2))
    }

    func drawScrollbar(_ context: CGContext) {
        let bar = session.scrollbar
        guard bar.total > bar.length, bar.offset + bar.length < bar.total else { return }
        let track = bounds.insetBy(dx: 0, dy: 8)
        let height = max(28, track.height * CGFloat(bar.length) / CGFloat(bar.total))
        let y = track.minY + (track.height - height) * CGFloat(bar.offset) / CGFloat(max(1, bar.total - bar.length))
        context.setFillColor(painter.color(palette.foreground, opacity: 0.32))
        context.addPath(CGPath(roundedRect: CGRect(x: bounds.maxX - 9, y: y, width: 5, height: height), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        context.fillPath()
    }

    // MARK: Finding text

    func highlight(_ search: TextSearch?, current: TextSearch.Match?) {
        guard search != nil || self.search != nil else { return }
        (self.search, currentMatch) = (search, current)
        findHighlights()
    }

    func findHighlights() {
        needsDisplay = true
        guard let search else { highlights = []; return }
        highlights = Array(repeating: [], count: screen.rows.count)
        var row = 0
        while row < screen.rows.count {
            let line = screen.line(around: row)
            for (index, parts) in search.columns(in: screen.rows[line]).enumerated() {
                let isCurrent = currentMatch.map { $0.line == screen.firstRow + line.lowerBound && $0.occurrence == index } ?? false
                for part in parts { highlights[part.row].append((part.columns, isCurrent)) }
            }
            row = line.upperBound + 1
        }
    }

    func drawHighlights(_ row: Int, _ context: CGContext) {
        guard highlights.indices.contains(row) else { return }
        let color = palette.ansi.count > 3 ? palette.ansi[3] : palette.cursor
        for highlight in highlights[row] {
            for span in shape(row).spans(highlight.columns) {
                let box = CGRect(x: span.lowerBound, y: rect(ofRow: row).minY, width: span.upperBound - span.lowerBound, height: fonts.cell.height).insetBy(dx: -1, dy: 1)
                let path = CGPath(roundedRect: box, cornerWidth: min(4, box.width / 2), cornerHeight: 4, transform: nil)
                context.setFillColor(painter.color(color, opacity: highlight.isCurrent ? 0.5 : 0.22))
                context.addPath(path)
                context.fillPath()
                guard highlight.isCurrent else { continue }
                context.setStrokeColor(painter.color(color))
                context.setLineWidth(1.5)
                context.addPath(path)
                context.strokePath()
            }
        }
    }
}
