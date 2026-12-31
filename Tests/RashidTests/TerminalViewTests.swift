import AppKit
import RashidCore
import Testing
@testable import Rashid

/// Keys and clicks in a window that never opens.
@Suite struct TerminalViewTests {
    init() { _ = NSApplication.shared }

    private func pane(_ script: String) throws -> (view: TerminalView, window: NSWindow, workspace: Workspace) {
        let workspace = Workspace()
        workspace.launch = { _ in .init(program: "/bin/sh", arguments: ["sh", "-c", script], environment: ["TERM": "xterm-256color", "PATH": "/usr/bin:/bin"], directory: "/private/tmp") }
        let view = try #require(workspace.newTab()).active.view
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        window.contentView = view
        return (view, window, workspace)
    }

    private func wait(_ view: TerminalView, for text: String) async throws {
        for _ in 0..<200 {
            if view.session.allText.contains(text) { view.refresh(); return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("timed out waiting for \(text): \(view.session.allText)")
    }

    /// The middle of a cell, as the window counts.
    private func point(_ view: TerminalView, row: Int, column: Int) -> NSPoint {
        let edge = view.shape(row + view.screen.above).edges[column]
        return view.convert(NSPoint(x: TerminalView.inset.left + (edge.lowerBound + edge.upperBound) / 2, y: view.rect(ofRow: row + view.screen.above).midY), to: nil)
    }

    private func mouse(_ kind: NSEvent.EventType, _ point: NSPoint, _ flags: NSEvent.ModifierFlags = [], clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: kind, location: point, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    private func key(_ kind: NSEvent.EventType, _ text: String, code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
    }

    @Test func aProgramHearsOfKeysThatGoUp() async throws {
        let (view, _, workspace) = try pane("stty raw -echo; printf '\\033[>3u'; echo ready; cat -v")
        try await wait(view, for: "ready")
        view.keyDown(with: key(.keyDown, "a", code: 0))
        view.keyUp(with: key(.keyUp, "a", code: 0))
        try await wait(view, for: "a^[[97;1:3u")
        // Only for a key that the program got, and once.
        view.keyUp(with: key(.keyUp, "a", code: 0))
        view.keyDown(with: key(.keyDown, "k", code: 40, .command))
        view.keyDown(with: key(.keyDown, "\u{F702}", code: 123, .command))
        #expect(view.held.isEmpty)
        // One that is still down when the keyboard goes elsewhere.
        view.keyDown(with: key(.keyDown, "b", code: 11))
        #expect(view.held.count == 1)
        _ = view.resignFirstResponder()
        // Command and Left is Control-A.
        try await wait(view, for: "a^[[97;1:3u^[[97;5ub^[[98;1:3u")
        #expect(view.held.isEmpty)
        workspace.closeEverything()
    }

    /// The password has ended when its last key goes up. Neither the program
    /// that comes next nor another pane, which hear of every key and show it,
    /// must hear of that one.
    @Test func thePasswordsLastKeyStaysWhereItIs() async throws {
        let (view, _, workspace) = try pane("stty -echo; echo ready; read a; stty raw; printf '\\033[>3u'; echo done; cat -v")
        let (other, _, second) = try pane("stty raw -echo; printf '\\033[>3u'; echo ready; cat -v")
        try await wait(view, for: "ready")
        try await wait(other, for: "ready")
        view.companionSessions = { [other.session] }
        view.keyDown(with: key(.keyDown, "s", code: 1))
        #expect(view.held.isEmpty)
        view.session.type("\r")
        try await wait(view, for: "done")
        view.keyUp(with: key(.keyUp, "s", code: 1))
        // Now that nothing is hidden the other one gets keys, and their release.
        view.keyDown(with: key(.keyDown, "x", code: 7))
        view.keyUp(with: key(.keyUp, "x", code: 7))
        try await wait(other, for: "x^[[120;1:3u")
        try await wait(view, for: "x^[[120;1:3u")
        for pane in [view, other] { #expect(!pane.session.allText.contains("115"), "\(pane.session.allText)") }
        for workspace in [workspace, second] { workspace.closeEverything() }
    }

    @Test func shiftAndAClickGoOnWithTheSelection() async throws {
        let (view, _, workspace) = try pane("echo one two three four; echo last; read a")
        try await wait(view, for: "last")
        func click(_ column: Int, _ flags: NSEvent.ModifierFlags = [], clicks: Int = 1, row: Int = 0) {
            view.mouseDown(with: mouse(.leftMouseDown, point(view, row: row, column: column), flags, clicks: clicks))
            view.mouseUp(with: mouse(.leftMouseUp, point(view, row: row, column: column), flags, clicks: clicks))
        }
        click(4)
        #expect(view.selectedText == nil)
        click(12, .shift)
        #expect(view.selectedText == "two three")
        // Shorter again, and to the other side of where it began.
        click(6, .shift)
        #expect(view.selectedText == "two")
        click(0, .shift)
        #expect(view.selectedText == "one t")
        // By words, as it began.
        click(5, clicks: 2)
        click(10, .shift)
        #expect(view.selectedText == "two three")
        click(0)
        click(1, .shift, row: 1)
        #expect(view.selectedText == "one two three four\nla")
        workspace.closeEverything()
    }

    /// While the mouse is held past the edge, without it moving.
    @Test func aDragPastTheEdgeScrollsOn() async throws {
        let (view, _, workspace) = try pane("seq 1 200; read a")
        try await wait(view, for: "200")
        let last = view.session.scrollbar.offset
        #expect(last > 100)
        view.mouseDown(with: mouse(.leftMouseDown, point(view, row: 5, column: 0)))
        view.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: 20, y: 400 + 4)))
        #expect(view.dragTimer != nil)
        for _ in 0..<5 { view.scrollOn() }
        #expect(view.session.scrollbar.offset == last - 5)
        // Faster farther away.
        view.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: 20, y: 400 + 200)))
        view.scrollOn()
        #expect(view.session.scrollbar.offset == last - 15)
        #expect(try #require(view.selectedText).split(separator: "\n").count >= 20)
        view.mouseDragged(with: mouse(.leftMouseDragged, point(view, row: 3, column: 0)))
        #expect(view.dragTimer == nil)
        view.mouseUp(with: mouse(.leftMouseUp, point(view, row: 3, column: 0)))
        workspace.closeEverything()
    }

    @Test func everyButtonReachesAProgramThatWantsTheMouse() async throws {
        let (view, _, workspace) = try pane("stty raw -echo; printf '\\033[?1002h\\033[?1006h'; echo ready; cat -v")
        try await wait(view, for: "ready")
        func middle(_ kind: CGEventType) throws -> NSEvent {
            let made = try #require(CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: .zero, mouseButton: .center))
            // Not the keys that whoever is at this Mac holds just now.
            made.flags = []
            let event = try #require(NSEvent(cgEvent: made))
            #expect(event.buttonNumber == 2)
            return event
        }
        view.otherMouseDown(with: try middle(.otherMouseDown))
        view.otherMouseUp(with: try middle(.otherMouseUp))
        // SGR: 1 is the middle button, M a press and m a release.
        try await wait(view, for: "m")
        #expect(view.session.allText.contains(#/\^\[\[<1;\d+;\d+M\^\[\[<1;\d+;\d+m/#), "\(view.session.allText)")
        view.rightMouseDown(with: mouse(.rightMouseDown, point(view, row: 2, column: 2)))
        view.rightMouseDragged(with: mouse(.rightMouseDragged, point(view, row: 4, column: 6)))
        // Shift doesn't take it from the program half way.
        view.rightMouseUp(with: mouse(.rightMouseUp, point(view, row: 4, column: 6), .shift))
        try await wait(view, for: "7;5m")
        #expect(view.session.allText.contains("^[[<2;3;3M^[[<34;7;5M"), "\(view.session.allText)")
        #expect(view.reported.isEmpty)
        workspace.closeEverything()
    }
}
