import AppKit
import RashidCore

/// What a terminal's view tells the pane it is in.
protocol TerminalViewDelegate: AnyObject {
    func terminalViewDidFocus(_ view: TerminalView)
    /// It is on screen now and can take the keyboard.
    func terminalViewDidAppear(_ view: TerminalView)
    func terminalViewNeedsMenu(_ view: TerminalView) -> NSMenu?
    func terminalViewDidRefresh(_ view: TerminalView)
    /// A line was clicked while the inspector is open.
    func terminalView(_ view: TerminalView, didPickRow row: Int)
    /// The pointer is over a link, with Command held; nil when it left.
    func terminalView(_ view: TerminalView, isOver link: LinkTarget?)
}

/// Draws a session's screen and passes the keyboard and mouse to it.
///
/// Everything here is in the order on screen; the session and the program
/// only ever see the order of the text. RowShape translates.
final class TerminalView: NSView {
    let session: TerminalSession
    weak var delegate: TerminalViewDelegate?

    static let inset = NSEdgeInsets(top: 6, left: 16, bottom: 12, right: 16)

    private(set) var fonts: Fonts
    private(set) var screen = Screen()
    private var orders: [RowOrder] = []
    private var shapes: [RowShape?] = []
    private var painter: RowPainter
    private var refreshScheduled = false
    private var lastRefresh = ContinuousClock.now

    var direction: TextDirection { didSet { if direction != oldValue { relayout() } } }
    /// Lines of Arabic start at the right edge.
    var arabicAtRight = false { didSet { if arabicAtRight != oldValue { relayout() } } }
    var arrowsFollowScreen = true
    var optionKey = OptionKey.automatic
    var cursorStyle = CursorStyle() { didSet { if cursorStyle != oldValue { needsDisplay = true; restartBlink() } } }
    private var blinkTimer: Timer?
    private var isBlinkedOff = false
    /// Clicks choose a line for the inspector.
    var isInspecting = false
    var inspectedRow: Int? { didSet { if inspectedRow != oldValue { needsDisplay = true } } }

    // Finding text.
    private var search: TextSearch?
    private var currentMatch: TextSearch.Match?
    private var highlights: [[(columns: ClosedRange<Int>, isCurrent: Bool)]] = []

    // The link under the pointer.
    private struct Link { var target: LinkTarget; var cells: [Int: ClosedRange<Int>] }
    private var link: Link? {
        didSet {
            guard link?.target != oldValue?.target || link?.cells != oldValue?.cells else { return }
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
            delegate?.terminalView(self, isOver: link?.target)
        }
    }

    // Typing.
    private var typed: String?
    private var marked = NSMutableAttributedString()

    // The mouse.
    private var anchor: TerminalSession.Position?
    private var granularity = TerminalSession.Granularity.cell
    private var scrollRemainder: CGFloat = 0
    private var reportsDrag = false
    private var pressedLink: LinkTarget?

    init(session: TerminalSession, font: FontChoice, direction: TextDirection, palette: Palette) {
        self.session = session
        self.direction = direction
        fonts = Fonts(font, backingScale: NSScreen.main?.backingScaleFactor ?? 2)
        painter = RowPainter(fonts: fonts, palette: palette)
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        registerForDraggedTypes([.fileURL, .string])
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel("Terminal")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Appearance

    var palette: Palette {
        get { painter.palette }
        set {
            guard newValue != painter.palette else { return }
            painter = RowPainter(fonts: fonts, palette: newValue)
            needsDisplay = true
        }
    }

    func setFont(_ choice: FontChoice) {
        let scale = window?.backingScaleFactor ?? 1 / fonts.pixel
        guard choice != fonts.choice || abs(1 / scale - fonts.pixel) > 0.001 else { return }
        fonts = Fonts(choice, backingScale: scale)
        painter = RowPainter(fonts: fonts, palette: painter.palette)
        relayout()
        fitGrid()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        setFont(fonts.choice)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        fitGrid()
        needsDisplay = true
    }

    private func fitGrid() {
        let width = bounds.width - Self.inset.left - Self.inset.right, height = bounds.height - Self.inset.top - Self.inset.bottom
        guard width > fonts.cell.width * 2, height > fonts.cell.height else { return }
        session.resize(columns: Int(width / fonts.cell.width), rows: Int(height / fonts.cell.height),
                       cellWidth: Int(fonts.cell.width / fonts.pixel), cellHeight: Int(fonts.cell.height / fonts.pixel))
    }

    // MARK: Following the session

    /// Takes a new snapshot soon: at once after a pause, so that typing
    /// shows without delay, and at most every 8 ms while output pours in.
    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        let since = lastRefresh.duration(to: .now)
        if since > .milliseconds(8) { refresh(); return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    private func refresh() {
        lastRefresh = .now
        guard let new = session.snapshot() else { return }
        show(new)
        delegate?.terminalViewDidRefresh(self)
    }

    private func relayout() {
        shapes = []
        orders = []
        show(screen)
        needsDisplay = true
    }

    private func show(_ new: Screen) {
        let newOrders = LineOrder.order(new, direction: direction, arabicAtRight: arabicAtRight)
        let old = screen, oldOrders = orders
        let same = old.columns == new.columns && old.rows.count == new.rows.count && old.above == new.above && shapes.count == new.rows.count
            && oldOrders.count == newOrders.count
        var newShapes = [RowShape?](repeating: nil, count: new.rows.count)
        var changed: [Int] = []
        for row in new.rows.indices {
            if same, old.rows[row] == new.rows[row], oldOrders[row] == newOrders[row] {
                newShapes[row] = shapes[row]
                if old.selections[row] != new.selections[row] { changed.append(row) }
            } else {
                changed.append(row)
            }
        }
        if old.cursor != new.cursor {
            changed += [old.cursor?.row, new.cursor?.row].compactMap { $0 }
            // It shows while it moves.
            restartBlink()
        }
        screen = new
        if old.pointer != new.pointer { window?.invalidateCursorRects(for: self) }
        orders = newOrders
        shapes = newShapes
        if link != nil, !changed.isEmpty { link = nil }
        if search != nil { findHighlights() }
        guard same else { needsDisplay = true; return }
        for row in changed where row >= new.above {
            // Marks reach into the row above.
            setNeedsDisplay(rect(ofRow: row).insetBy(dx: 0, dy: -fonts.reach))
        }
    }

    // MARK: Finding text

    func highlight(_ search: TextSearch?, current: TextSearch.Match?) {
        guard search != nil || self.search != nil else { return }
        (self.search, currentMatch) = (search, current)
        findHighlights()
    }

    private func findHighlights() {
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

    private func drawHighlights(_ row: Int, _ context: CGContext) {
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

    // MARK: Links

    private func findLink(at point: CGPoint) -> Link? {
        guard bounds.contains(point) else { return nil }
        let at = cell(at: point)
        let row = at.row + screen.above
        guard screen.rows.indices.contains(row) else { return nil }
        // Past the end of the text there is nothing.
        let edge = shape(row).edges[at.column]
        guard edge.contains(point.x - Self.inset.left) else { return nil }
        if let address = session.link(at: session.position(row: at.row, column: at.column)) {
            guard let target = LinkTarget(address: address) else { return nil }
            var first = at.column, last = at.column
            while first > 0, session.link(at: session.position(row: at.row, column: first - 1)) == address { first -= 1 }
            while last + 1 < screen.columns, session.link(at: session.position(row: at.row, column: last + 1)) == address { last += 1 }
            return Link(target: target, cells: [row: first...last])
        }
        let (text, cells) = screen.characters(in: screen.line(around: row))
        guard let index = cells.firstIndex(where: { $0.row == row && $0.column >= at.column }) else { return nil }
        func link(_ target: LinkTarget, _ range: ClosedRange<Int>) -> Link {
            Link(target: target, cells: Dictionary(grouping: cells[range], by: \.row).mapValues { $0.first!.column...$0.last!.column })
        }
        if let found = Links.address(in: text, at: index) { return link(.address(found.url), found.range) }
        if let found = Links.path(in: text, at: index), let target = LinkTarget(path: found.path, folder: session.directory) { return link(target, found.range) }
        return nil
    }

    private func updateLink(_ flags: NSEvent.ModifierFlags) {
        guard flags.intersection(.deviceIndependentFlagsMask).contains(.command), let window else { link = nil; return }
        link = findLink(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updateLink(event.modifierFlags)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { link = findLink(at: convert(event.locationInWindow, from: nil)); return }
        link = nil
        if goesToProgram(event) { report(.move, .none, event, pressed: false) }
    }

    override func mouseExited(with event: NSEvent) { link = nil }

    private func drawLink(_ row: Int, _ context: CGContext) {
        guard let columns = link?.cells[row] else { return }
        context.setFillColor(painter.color(palette.foreground))
        for span in shape(row).spans(columns) {
            context.fill(CGRect(x: span.lowerBound, y: (rect(ofRow: row).minY + fonts.baseline + fonts.size * 0.2).rounded(), width: span.upperBound - span.lowerBound, height: 1))
        }
    }

    // MARK: Geometry

    /// A row of the snapshot, counted with the ones above the screen.
    private func rect(ofRow row: Int) -> CGRect {
        CGRect(x: 0, y: Self.inset.top + CGFloat(row - screen.above) * fonts.cell.height, width: bounds.width, height: fonts.cell.height)
    }

    private func shape(_ row: Int) -> RowShape {
        if let known = shapes[row] { return known }
        let made = RowShape(row: screen.rows[row], order: orders[row], fonts: fonts,
                            joinsPrevious: joins(row - 1, row), joinsNext: joins(row, row + 1))
        shapes[row] = made
        return made
    }

    /// A word goes on from one row to the next.
    private func joins(_ upper: Int, _ lower: Int) -> Bool {
        guard screen.rows.indices.contains(upper), screen.rows.indices.contains(lower), screen.rows[upper].wraps,
              let last = screen.rows[upper].cells.last, let first = screen.rows[lower].cells.first else { return false }
        return !last.isBlank && !first.isBlank
    }

    /// The cell under a point, in the order of the text.
    private func cell(at point: CGPoint) -> (row: Int, column: Int) {
        let rows = screen.rows.count - screen.above
        let row = min(max(0, Int((point.y - Self.inset.top) / fonts.cell.height)), max(0, rows - 1))
        guard screen.rows.indices.contains(row + screen.above) else { return (0, 0) }
        return (row, shape(row + screen.above).column(at: point.x - Self.inset.left, fonts: fonts))
    }

    /// Where the cursor is on screen, for its drawing and for input methods.
    private var cursorRect: CGRect? {
        guard let cursor = screen.cursor, cursor.row >= screen.above, screen.rows.indices.contains(cursor.row),
              cursor.column < screen.columns else { return nil }
        let shape = shape(cursor.row)
        var edge = shape.edges[cursor.column]
        if screen.rows[cursor.row].cells[cursor.column].width == .wide, cursor.column + 1 < shape.edges.count {
            let tail = shape.edges[cursor.column + 1]
            edge = min(edge.lowerBound, tail.lowerBound)...max(edge.upperBound, tail.upperBound)
        }
        // An empty cell beside running text can be wider than the others.
        if edge.upperBound - edge.lowerBound > fonts.cell.width * 1.1, screen.rows[cursor.row].cells[cursor.column].isBlank {
            let place = CGFloat(shape.order.visual[cursor.column]) * fonts.cell.width
            edge = max(edge.lowerBound, min(place, edge.upperBound - fonts.cell.width))...edge.upperBound
            edge = edge.lowerBound...min(edge.upperBound, edge.lowerBound + fonts.cell.width)
        }
        let row = rect(ofRow: cursor.row)
        return CGRect(x: Self.inset.left + edge.lowerBound, y: row.minY, width: edge.upperBound - edge.lowerBound, height: row.height)
    }

    // MARK: Drawing

    private var isActive: Bool { (window?.isKeyWindow == true || Development.actsActive) && window?.firstResponder === self }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, !screen.rows.isEmpty else { return }
        context.setShouldSmoothFonts(false)
        let height = fonts.cell.height
        let first = max(screen.above, screen.above + Int((dirtyRect.minY - Self.inset.top) / height) - 1)
        let last = min(screen.rows.count - 1, screen.above + Int((dirtyRect.maxY - Self.inset.top) / height) + 1)
        guard first <= last else { return }
        for row in first...last {
            if row == inspectedRow {
                context.setFillColor(painter.color(palette.cursor, opacity: 0.14))
                context.fill(rect(ofRow: row))
            }
            context.saveGState()
            context.translateBy(x: Self.inset.left, y: 0)
            painter.draw(screen.rows[row], shape: shape(row), top: rect(ofRow: row).minY, selection: screen.selections[row], in: context) {
                self.drawHighlights(row, context)
                if row == self.screen.cursor?.row { self.drawCursor(context, origin: Self.inset.left) }
            }
            drawLink(row, context)
            context.restoreGState()
        }
        drawMarkedText(context)
        drawScrollbar(context)
    }

    private func drawCursor(_ context: CGContext, origin: CGFloat) {
        guard let cursor = screen.cursor, cursor.visible, marked.length == 0, let place = cursorRect else { return }
        if isActive, isBlinkedOff { return }
        cursorStyle.draw(isActive ? cursor.shape : .hollow, in: place.offsetBy(dx: -origin, dy: 0), isRightToLeft: orders[cursor.row].isRightToLeft(cursor.column),
                         isEmpty: screen.rows[cursor.row].cells[cursor.column].isBlank, painter: painter, context: context)
    }

    private func restartBlink() {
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

    private func blink() {
        guard isActive, window != nil else { restartBlink(); return }
        isBlinkedOff.toggle()
        if let rect = cursorRect { setNeedsDisplay(rect.insetBy(dx: -2, dy: 0)) }
    }

    /// Text an input method is still working on, over the cursor.
    private func drawMarkedText(_ context: CGContext) {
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

    private func drawScrollbar(_ context: CGContext) {
        let bar = session.scrollbar
        guard bar.total > bar.length, bar.offset + bar.length < bar.total else { return }
        let track = bounds.insetBy(dx: 0, dy: 8)
        let height = max(28, track.height * CGFloat(bar.length) / CGFloat(bar.total))
        let y = track.minY + (track.height - height) * CGFloat(bar.offset) / CGFloat(max(1, bar.total - bar.length))
        context.setFillColor(painter.color(palette.foreground, opacity: 0.32))
        context.addPath(CGPath(roundedRect: CGRect(x: bounds.maxX - 9, y: y, width: 5, height: height), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        context.fillPath()
    }

    // MARK: Focus

    override func becomeFirstResponder() -> Bool {
        session.focus(true)
        needsDisplay = true
        // Once it is the window's first responder.
        DispatchQueue.main.async { [weak self] in self?.restartBlink() }
        delegate?.terminalViewDidFocus(self)
        return true
    }

    override func resignFirstResponder() -> Bool {
        session.focus(false)
        unmarkText()
        needsDisplay = true
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { blinkTimer?.invalidate(); return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowFocusChanged), name: name, object: window)
        }
        setFont(fonts.choice)
        delegate?.terminalViewDidAppear(self)
    }

    @objc private func windowFocusChanged() {
        if window?.firstResponder === self { session.focus(window?.isKeyWindow == true) }
        needsDisplay = true
        restartBlink()
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        NSCursor.setHiddenUntilMouseMoves(true)
        let modifiers = KeyModifiers(event.modifierFlags)
        let plain = event.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0
        var key = KeyPress(code: event.keyCode, modifiers: modifiers, isRepeat: event.isARepeat, plain: plain)

        if modifiers.contains(.command) { pressCommand(key); return }
        if marked.length == 0, move(key) { return }
        if modifiers.contains(.control), marked.length == 0 { session.press(key); return }

        if modifiers.contains(.option), marked.length == 0, sendsAlt {
            key.optionIsAlt = true
            key.text = plain >= 0x20 && plain < 0xF700 ? event.characters(byApplyingModifiers: event.modifierFlags.intersection([.shift, .capsLock])) ?? "" : ""
            session.press(key)
            return
        }

        // Input methods and dead keys get the key first. What they make of
        // it arrives in insertText and setMarkedText.
        let wasComposing = marked.length > 0
        typed = ""
        interpretKeyEvents([event])
        let text = typed ?? ""
        typed = nil
        if wasComposing || marked.length > 0 {
            if !text.isEmpty { session.type(text) }
            return
        }
        key.text = text
        session.press(key)
    }

    /// On a US keyboard Option only types symbols; on others it types
    /// characters that code needs, and marks in Arabic.
    private var sendsAlt: Bool {
        switch optionKey {
        case .alt: true
        case .characters: false
        case .automatic:
            ["com.apple.keylayout.US", "com.apple.keylayout.ABC", "com.apple.keylayout.USInternational-PC"].contains(NSTextInputContext.current?.selectedKeyboardInputSource ?? "")
        }
    }

    override func doCommand(by selector: Selector) {
        // Keys that type nothing go to the program from keyDown.
    }

    /// Left and Right follow the screen in a line with Arabic.
    private func move(_ key: KeyPress) -> Bool {
        guard arrowsFollowScreen, key.code == KeyCode.left || key.code == KeyCode.right,
              let cursor = screen.cursor, orders.indices.contains(cursor.row) else { return false }
        let side: CursorMotion.Side = key.code == KeyCode.left ? .left : .right
        var press = key
        if key.modifiers.isDisjoint(with: [.option, .control]) {
            guard let steps = CursorMotion.steps(side, row: screen.rows[cursor.row], order: orders[cursor.row], column: cursor.column) else { return false }
            press.code = steps < 0 ? KeyCode.left : KeyCode.right
            for _ in 0..<abs(steps) { session.press(press) }
            return true
        }
        // By words: the other way inside Arabic.
        guard orders[cursor.row].isRightToLeft(cursor.column) else { return false }
        press.code = side == .left ? KeyCode.right : KeyCode.left
        session.press(press)
        return true
    }

    /// The Mac's line editing keys, as the Control keys shells know.
    private func pressCommand(_ key: KeyPress) {
        let isRightToLeft = screen.cursor.flatMap { orders.indices.contains($0.row) ? orders[$0.row].editing?.isRightToLeft : nil } ?? false
        let toStart = arrowsFollowScreen && isRightToLeft ? KeyCode.right : KeyCode.left
        let code: UInt16
        switch key.code {
        case KeyCode.left, KeyCode.right: code = key.code == toStart ? 0 : 14
        case KeyCode.backspace: code = 32
        default: return
        }
        session.press(KeyPress(code: code, modifiers: .control, plain: KeyCode.latin(code)?.unicodeScalars.first?.value ?? 0))
    }

    // MARK: Mouse

    private func report(_ action: TerminalSession.MouseAction, _ button: TerminalSession.MouseButton, _ event: NSEvent, pressed: Bool) {
        let at = cell(at: convert(event.locationInWindow, from: nil))
        session.mouse(action, button: button, column: at.column, row: at.row, modifiers: KeyModifiers(event.modifierFlags).subtracting(.capsLock), anyPressed: pressed)
    }

    /// The program gets the mouse, unless Shift is held.
    private func goesToProgram(_ event: NSEvent) -> Bool {
        !event.modifierFlags.contains(.shift) && session.wantsMouse
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let at = cell(at: convert(event.locationInWindow, from: nil))
        if isInspecting { delegate?.terminalView(self, didPickRow: at.row + screen.above); return }
        if event.modifierFlags.contains(.command), let found = findLink(at: convert(event.locationInWindow, from: nil)) {
            link = found
            pressedLink = found.target
            return
        }
        if goesToProgram(event) {
            reportsDrag = true
            report(.press, .left, event, pressed: true)
            return
        }
        reportsDrag = false
        let position = session.position(row: at.row, column: at.column)
        granularity = event.clickCount >= 3 ? .line : event.clickCount == 2 ? .word : .cell
        anchor = position
        if granularity == .cell { session.clearSelection() } else { session.select(from: position, to: position, by: granularity) }
    }

    override func mouseDragged(with event: NSEvent) {
        if pressedLink != nil { return }
        if reportsDrag { report(.move, .left, event, pressed: true); return }
        guard let anchor else { return }
        let point = convert(event.locationInWindow, from: nil)
        if point.y < 0 { session.scroll(lines: -1) } else if point.y > bounds.height { session.scroll(lines: 1) }
        let at = cell(at: point)
        let position = session.position(row: at.row, column: at.column)
        if position != anchor || granularity != .cell || session.selectedText != nil { session.select(from: anchor, to: position, by: granularity) }
    }

    override func mouseUp(with event: NSEvent) {
        if let pressed = pressedLink {
            pressedLink = nil
            if findLink(at: convert(event.locationInWindow, from: nil))?.target == pressed { pressed.open(from: window) }
            return
        }
        if reportsDrag { report(.release, .left, event, pressed: false) }
        reportsDrag = false
        anchor = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        if goesToProgram(event) { report(.press, .right, event, pressed: true) } else { super.rightMouseDown(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if goesToProgram(event) { report(.release, .right, event, pressed: false) } else { super.rightMouseUp(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        return delegate?.terminalViewNeedsMenu(self)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / fonts.cell.height : event.scrollingDeltaY * 3
        scrollRemainder += delta
        let lines = Int(scrollRemainder)
        guard lines != 0 else { return }
        scrollRemainder -= CGFloat(lines)
        if goesToProgram(event) {
            for _ in 0..<min(abs(lines), 20) { report(.press, lines > 0 ? .scrollUp : .scrollDown, event, pressed: false) }
        } else if session.scrollsWithArrows {
            for _ in 0..<min(abs(lines), 20) { session.press(KeyPress(code: lines > 0 ? KeyCode.up : KeyCode.down)) }
        } else {
            session.scroll(lines: -lines)
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: link == nil ? screen.pointer.cursor : .pointingHand) }

    // MARK: Files and text dropped on it

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        window?.makeFirstResponder(self)
        if let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            insert(pasted: files.map { Self.quoted($0.path) }.joined(separator: " "))
            return true
        }
        guard let text = pasteboard.string(forType: .string) else { return false }
        insert(pasted: text)
        return true
    }

    /// A path as a shell reads it back. Arabic needs no quoting.
    static func quoted(_ path: String) -> String {
        let plain = path.unicodeScalars.allSatisfy { $0.properties.isAlphabetic || $0.properties.numericType != nil || "/._-+:@%,".unicodeScalars.contains($0) || !$0.isASCII && !$0.properties.isWhitespace }
        return plain ? path : "'" + path.replacing("'", with: "'\\''") + "'"
    }

    // MARK: Clipboard

    @objc func copy(_ sender: Any?) {
        guard let text = session.selectedText, !text.isEmpty else { return }
        NSPasteboard.current.clearContents()
        NSPasteboard.current.setString(text, forType: .string)
    }

    @objc func paste(_ sender: Any?) {
        if let text = NSPasteboard.current.string(forType: .string) { insert(pasted: text) }
    }

    override func selectAll(_ sender: Any?) { session.selectAll() }

    func insert(pasted text: String) {
        guard session.paste(text) == .needsConfirmation else { return }
        let alert = NSAlert()
        let lines = text.split(whereSeparator: \.isNewline).count
        alert.messageText = lines > 1 ? "Paste \(lines) lines?" : "Paste text that ends a line?"
        alert.informativeText = "The program will run each line as it arrives."
        alert.addButton(withTitle: "Paste")
        alert.addButton(withTitle: "Cancel")
        guard let window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { _ = self?.session.paste(text, confirmed: true) }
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

// MARK: Input methods

extension TerminalView: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        marked = NSMutableAttributedString()
        needsDisplay = true
        // Outside a key press: dictation, or the character viewer.
        if typed != nil { typed! += text } else if !text.isEmpty { session.type(text) }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = NSMutableAttributedString(string: (string as? NSAttributedString)?.string ?? string as? String ?? "")
        needsDisplay = true
    }

    func unmarkText() {
        guard marked.length > 0 else { return }
        marked = NSMutableAttributedString()
        needsDisplay = true
    }

    func hasMarkedText() -> Bool { marked.length > 0 }
    func markedRange() -> NSRange { marked.length > 0 ? NSRange(location: 0, length: marked.length) : NSRange(location: NSNotFound, length: 0) }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func characterIndex(for point: NSPoint) -> Int { 0 }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window, let cursor = cursorRect else { return .zero }
        return window.convertToScreen(convert(cursor, to: nil))
    }
}
