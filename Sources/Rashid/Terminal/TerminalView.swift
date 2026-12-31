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
    /// Selecting with the keys began, ended, or took hold of text.
    func terminalViewDidChangeSelecting(_ view: TerminalView)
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
    var orders: [RowOrder] = []
    var shapes: [RowShape?] = []
    /// The rows as VoiceOver reads them, once it asked.
    var spokenText: ScreenText?
    var painter: RowPainter
    var refreshScheduled = false
    private var playing: Task<Void, Never>?
    var lastRefresh = ContinuousClock.now

    var direction: TextDirection { didSet { if direction != oldValue { relayout() } } }
    /// Lines of Arabic start at the right edge.
    var arabicAtRight = false { didSet { if arabicAtRight != oldValue { relayout() } } }
    var arrowsFollowScreen = true
    var optionKey = OptionKey.automatic
    var cursorStyle = CursorStyle() { didSet { if cursorStyle != oldValue { needsDisplay = true; restartBlink() } } }
    var blinkTimer: Timer?
    var isBlinkedOff = false
    /// Clicks choose a line for the inspector.
    var isInspecting = false
    var inspectedRow: Int? { didSet { if inspectedRow != oldValue { needsDisplay = true } } }

    // Finding text.
    var search: TextSearch?
    var currentMatch: TextSearch.Match?
    var highlights: [[(columns: ClosedRange<Int>, isCurrent: Bool)]] = []

    // The link under the pointer.
    struct Link { var target: LinkTarget; var cells: [Int: ClosedRange<Int>] }
    var link: Link? {
        didSet {
            guard link?.target != oldValue?.target || link?.cells != oldValue?.cells else { return }
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
            delegate?.terminalView(self, isOver: link?.target)
        }
    }

    /// The command that the menu is about.
    var clickedCommand: Command?
    var clickedLine: TerminalSession.Position?

    /// The line at the top while scrolled up, else the one with the cursor.
    var lineToMark: TerminalSession.Position {
        let bar = session.scrollbar
        let isScrolled = bar.offset + bar.length < bar.total
        return .init(row: isScrolled ? bar.firstRow : screen.firstRow + (screen.cursor?.row ?? screen.above), column: 0)
    }

    // Selecting (TerminalView+Selecting).
    var block: BlockSelection? { didSet { if (block == nil) != (oldValue == nil) { needsDisplay = true } } }
    var optionPress: CGPoint?
    var keySelection: KeySelection? {
        didSet {
            needsDisplay = true
            if (keySelection == nil) != (oldValue == nil) || (keySelection?.anchor == nil) != (oldValue?.anchor == nil) { delegate?.terminalViewDidChangeSelecting(self) }
        }
    }

    // Typing.
    var typed: String?
    var marked = NSMutableAttributedString()
    var typedKeys = TypedKeys()
    /// Typing here goes on with the keyboard it was left with.
    var remembersKeyboard = false
    /// Those that get what is typed here too.
    var companionSessions: () -> [TerminalSession] = { [] }
    private var keyboard: String?
    /// The key of the event being handled, and the ones that are down.
    var pressing: UInt16?
    var held: [UInt16: HeldKey] = [:]

    // The mouse.
    var anchor: TerminalSession.Position?
    /// Where the last selection, or a click, began: Shift and a click go on
    /// from there.
    var lastAnchor: TerminalSession.Position?
    /// Scrolls on while a drag is held above or below the text.
    var dragPoint: CGPoint?
    var dragTimer: Timer?
    /// The buttons whose press the program got.
    var reported: Set<TerminalSession.MouseButton> = []
    var granularity = TerminalSession.Granularity.cell
    var scrollRemainder: CGFloat = 0
    var pressedLink: LinkTarget?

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
        block = nil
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

    func fitGrid() {
        let width = bounds.width - Self.inset.left - Self.inset.right, height = bounds.height - Self.inset.top - Self.inset.bottom
        guard width > fonts.cell.width * 2, height > fonts.cell.height else { return }
        session.resize(columns: Int(width / fonts.cell.width), rows: Int(height / fonts.cell.height),
                       cellWidth: Int(fonts.cell.width / fonts.pixel), cellHeight: Int(fonts.cell.height / fonts.pixel))
    }

    // MARK: Following the session

    /// Takes a new snapshot soon: at once after a pause, so that typing
    /// shows without delay, and at most every 8 ms while output pours in.
    func scheduleRefresh() {
        guard isShown, !refreshScheduled else { return }
        let since = lastRefresh.duration(to: .now)
        if since > .milliseconds(8) { refresh(); return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.008) { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    /// Its tab is the one in front, and no other pane covers it. Out of
    /// sight nothing is read or drawn; the text is there when it is back.
    var isShown: Bool { window != nil }

    func refresh() {
        lastRefresh = .now
        Development.clock?.begin()
        guard let new = session.snapshot() else { return }
        show(new)
        delegate?.terminalViewDidRefresh(self)
        playOn()
    }

    /// Goes on with pictures that play, as long as somebody can see them.
    private func playOn() {
        guard let next = screen.nextFrame, window?.occlusionState.contains(.visible) == true else { return }
        playing?.cancel()
        playing = Task { [weak self] in
            try? await Task.sleep(for: next)
            if !Task.isCancelled { self?.scheduleRefresh() }
        }
    }

    func relayout() {
        shapes = []
        orders = []
        show(screen)
        needsDisplay = true
    }

    func show(_ new: Screen) {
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
        if old.columns != new.columns, old.columns > 0 {
            // The rows are other ones now.
            block = nil
            lastAnchor = nil
            stopKeySelection()
        }
        seeBlock()
        tellAssistants(old: old)
        if search != nil { findHighlights() }
        guard same, old.pictures == new.pictures, old.commands == new.commands, old.bookmarks == new.bookmarks else { needsDisplay = true; return }
        for row in changed where row >= new.above {
            // Marks reach into the row above.
            setNeedsDisplay(rect(ofRow: row).insetBy(dx: 0, dy: -fonts.reach))
        }
    }

    // MARK: Geometry

    /// A row of the snapshot, counted with the ones above the screen.
    func rect(ofRow row: Int) -> CGRect {
        CGRect(x: 0, y: Self.inset.top + CGFloat(row - screen.above) * fonts.cell.height, width: bounds.width, height: fonts.cell.height)
    }

    func shape(_ row: Int) -> RowShape {
        if let known = shapes[row] { return known }
        let made = RowShape(row: screen.rows[row], order: orders[row], fonts: fonts,
                            joinsPrevious: joins(row - 1, row), joinsNext: joins(row, row + 1))
        shapes[row] = made
        return made
    }

    /// A word goes on from one row to the next.
    func joins(_ upper: Int, _ lower: Int) -> Bool {
        guard screen.rows.indices.contains(upper), screen.rows.indices.contains(lower), screen.rows[upper].wraps,
              let last = screen.rows[upper].cells.last, let first = screen.rows[lower].cells.first else { return false }
        return !last.isBlank && !first.isBlank
    }

    /// The cell under a point, in the order of the text.
    func cell(at point: CGPoint) -> (row: Int, column: Int) {
        let rows = screen.rows.count - screen.above
        let row = min(max(0, Int((point.y - Self.inset.top) / fonts.cell.height)), max(0, rows - 1))
        guard screen.rows.indices.contains(row + screen.above) else { return (0, 0) }
        return (row, shape(row + screen.above).column(at: point.x - Self.inset.left, fonts: fonts))
    }

    /// Where the cursor is on screen, for its drawing and for input methods.
    var cursorRect: CGRect? {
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

    // MARK: Focus

    /// Takes back the keyboard this pane was left with, or notes it.
    private func keepKeyboard(isActive: Bool) {
        guard remembersKeyboard, !Development.isScripted else { return }
        if !isActive { keyboard = Keyboard.current.id; return }
        guard window?.isKeyWindow == true, let keyboard else { return }
        Keyboard.all.first { $0.id == keyboard }?.select()
    }

    override func becomeFirstResponder() -> Bool {
        session.focus(true)
        keepKeyboard(isActive: true)
        needsDisplay = true
        // Once it is the window's first responder.
        DispatchQueue.main.async { [weak self] in self?.restartBlink() }
        delegate?.terminalViewDidFocus(self)
        return true
    }

    override func resignFirstResponder() -> Bool {
        releaseAll()
        session.focus(false)
        keepKeyboard(isActive: false)
        unmarkText()
        needsDisplay = true
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { blinkTimer?.invalidate(); stopDrag(); return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowFocusChanged), name: name, object: window)
        }
        setFont(fonts.choice)
        refresh()
        delegate?.terminalViewDidAppear(self)
    }

    @objc private func windowFocusChanged() {
        if window?.isKeyWindow != true { releaseAll() }
        if window?.firstResponder === self {
            session.focus(window?.isKeyWindow == true)
            keepKeyboard(isActive: window?.isKeyWindow == true)
        }
        needsDisplay = true
        restartBlink()
    }
}
