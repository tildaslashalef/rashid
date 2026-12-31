import AppKit
import RashidCore

extension TerminalView {
    // MARK: Mouse

    func report(_ action: TerminalSession.MouseAction, _ button: TerminalSession.MouseButton, _ event: NSEvent, pressed: Bool) {
        let at = cell(at: convert(event.locationInWindow, from: nil))
        session.mouse(action, button: button, column: at.column, row: at.row, modifiers: KeyModifiers(event.modifierFlags).subtracting(.capsLock), anyPressed: pressed)
    }

    /// The program gets the mouse, unless Shift is held.
    func goesToProgram(_ event: NSEvent) -> Bool {
        !event.modifierFlags.contains(.shift) && session.wantsMouse
    }

    /// Reports a press if it is the program's. What follows it then is too,
    /// until the button is up.
    private func reportPress(_ button: TerminalSession.MouseButton, _ event: NSEvent) -> Bool {
        guard goesToProgram(event) else { return false }
        reported.insert(button)
        report(.press, button, event, pressed: true)
        return true
    }

    private func reportDrag(_ button: TerminalSession.MouseButton, _ event: NSEvent) -> Bool {
        guard reported.contains(button) else { return false }
        report(.move, button, event, pressed: true)
        return true
    }

    private func reportRelease(_ button: TerminalSession.MouseButton, _ event: NSEvent) -> Bool {
        guard reported.remove(button) != nil else { return false }
        report(.release, button, event, pressed: !reported.isEmpty)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        typedKeys.clear()
        let at = cell(at: convert(event.locationInWindow, from: nil))
        if isInspecting { delegate?.terminalView(self, didPickRow: at.row + screen.above); return }
        if event.modifierFlags.contains(.command), let found = findLink(at: convert(event.locationInWindow, from: nil)) {
            link = found
            pressedLink = found.target
            return
        }
        if reportPress(.left, event) { return }
        block = nil
        stopKeySelection()
        // A block, or a place for the cursor: the drag or the release tells.
        if event.modifierFlags.contains(.option) { optionPress = convert(event.locationInWindow, from: nil); return }
        let position = session.position(row: at.row, column: at.column)
        // Shift goes on from where the last click was. For a program with the
        // mouse it says that this click is the user's own, and starts anew.
        if event.modifierFlags.contains(.shift), event.clickCount == 1, let start = lastAnchor, !session.wantsMouse {
            anchor = start
            session.select(from: start, to: position, by: granularity)
            return
        }
        granularity = event.clickCount >= 3 ? .line : event.clickCount == 2 ? .word : .cell
        anchor = position
        lastAnchor = position
        if granularity == .cell { session.clearSelection() } else { session.select(from: position, to: position, by: granularity) }
    }

    override func mouseDragged(with event: NSEvent) {
        if pressedLink != nil || reportDrag(.left, event) { return }
        guard anchor != nil || optionPress != nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        dragPoint = point
        select(to: point)
        guard linesPastEdge != 0 else { stopDrag(); return }
        guard dragTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.scrollOn() } }
        // Also while the mouse is down.
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    /// How far a drag is above the text or below it, in lines; more of them
    /// the farther it is.
    private var linesPastEdge: Int {
        guard let y = dragPoint?.y else { return 0 }
        let past = y < 0 ? -y : y - bounds.height
        guard past > 0 else { return 0 }
        return (y < 0 ? -1 : 1) * min(10, 1 + Int(past / fonts.cell.height))
    }

    func scrollOn() {
        guard let dragPoint, linesPastEdge != 0, anchor != nil || optionPress != nil else { stopDrag(); return }
        session.scroll(lines: linesPastEdge)
        refresh()
        select(to: dragPoint)
    }

    func stopDrag() {
        dragTimer?.invalidate()
        (dragTimer, dragPoint) = (nil, nil)
    }

    private func select(to point: CGPoint) {
        if let start = optionPress {
            if block == nil, hypot(point.x - start.x, point.y - start.y) > 3 { startBlock(at: start) }
            extendBlock(to: point)
            return
        }
        guard let anchor else { return }
        let at = cell(at: point)
        let position = session.position(row: at.row, column: at.column)
        if position != anchor || granularity != .cell || session.hasSelection { session.select(from: anchor, to: position, by: granularity) }
    }

    override func mouseUp(with event: NSEvent) {
        stopDrag()
        if let pressed = pressedLink {
            pressedLink = nil
            if findLink(at: convert(event.locationInWindow, from: nil))?.target == pressed { pressed.open(from: window) }
            return
        }
        if let press = optionPress {
            optionPress = nil
            if block == nil { moveCursor(to: press) }
            return
        }
        _ = reportRelease(.left, event)
        anchor = nil
    }

    override func rightMouseDown(with event: NSEvent) { if !reportPress(.right, event) { super.rightMouseDown(with: event) } }
    override func rightMouseDragged(with event: NSEvent) { if !reportDrag(.right, event) { super.rightMouseDragged(with: event) } }
    override func rightMouseUp(with event: NSEvent) { if !reportRelease(.right, event) { super.rightMouseUp(with: event) } }

    /// The middle one. Those after it have no name in the protocol.
    override func otherMouseDown(with event: NSEvent) { if event.buttonNumber != 2 || !reportPress(.middle, event) { super.otherMouseDown(with: event) } }
    override func otherMouseDragged(with event: NSEvent) { if event.buttonNumber != 2 || !reportDrag(.middle, event) { super.otherMouseDragged(with: event) } }
    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber != 2 || !reportRelease(.middle, event) { super.otherMouseUp(with: event) } }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        let at = cell(at: convert(event.locationInWindow, from: nil))
        clickedLine = session.position(row: at.row, column: 0)
        clickedCommand = session.command(at: clickedLine!.row)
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

    // MARK: Links

    func findLink(at point: CGPoint) -> Link? {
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

    func updateLink(_ flags: NSEvent.ModifierFlags) {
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

    func drawLink(_ row: Int, _ context: CGContext) {
        guard let columns = link?.cells[row] else { return }
        context.setFillColor(painter.color(palette.foreground))
        for span in shape(row).spans(columns) {
            context.fill(CGRect(x: span.lowerBound, y: (rect(ofRow: row).minY + fonts.baseline + fonts.size * 0.2).rounded(), width: span.upperBound - span.lowerBound, height: 1))
        }
    }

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
}
