import Foundation
import Testing
@testable import RashidCore

let testPalette = Palette(foreground: RGB(230, 230, 230), background: RGB(10, 12, 16), cursor: RGB(100, 210, 230),
                          selection: RGB(100, 210, 230), selectionOpacity: 0.3, ansi: (0..<16).map { RGB(UInt8($0 * 16), 0, 0) })

/// Runs a real program in a real terminal.
@MainActor
final class Harness: TerminalSessionDelegate {
    let session: TerminalSession
    var ended = false
    var copied = ""

    init(_ program: String, _ arguments: [String] = [], columns: Int = 40, rows: Int = 10) throws {
        let environment = ["TERM": "xterm-256color", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin", "HOME": NSTemporaryDirectory(), "PS1": "$ "]
        session = try TerminalSession(launch: .init(program: program, arguments: [program] + arguments, environment: environment, directory: "/private/tmp"),
                                      columns: columns, rows: rows, palette: testPalette, isDark: true, scrollback: 1000)
        session.delegate = self
    }

    func sessionDidUpdate(_ session: TerminalSession) {}
    func sessionDidChangeTitle(_ session: TerminalSession) {}
    func sessionDidRing(_ session: TerminalSession) {}
    func session(_ session: TerminalSession, didCopy text: String) { copied = text }
    func sessionDidEnd(_ session: TerminalSession) { ended = true }

    func wait(_ what: String = "", until done: () -> Bool) async throws {
        for _ in 0..<250 {
            if done() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("timed out waiting for \(what): \(session.allText)")
    }

    var lines: [String] { session.allText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) }
}

@MainActor
@Suite struct SessionTests {
    @Test func outputReachesTheScreen() async throws {
        let harness = try Harness("/bin/echo", ["مرحبا يا عالم"])
        try await harness.wait("the end") { harness.ended }
        let screen = try #require(harness.session.snapshot())
        let text = String(String.UnicodeScalarView(screen.rows[screen.above].cells.prefix(13).compactMap { Unicode.Scalar($0.scalar) }))
        #expect(text == "مرحبا يا عالم")
    }

    @Test func tashkeelStaysOnItsLetter() async throws {
        let harness = try Harness("/bin/echo", ["ريالًا"])
        try await harness.wait("the end") { harness.ended }
        let row = try #require(harness.session.snapshot()).rows.last { $0.textEnd > 0 }!
        #expect(row.textEnd == 5)
        #expect(row.cells[3].marks == [0x064B] || row.cells[4].marks == [0x064B])
    }

    @Test func typedArabicReachesTheProgramInOrder() async throws {
        let harness = try Harness("/bin/cat")
        for letter in "مرحبا" { harness.session.press(KeyPress(code: 0, text: String(letter), plain: letter.unicodeScalars.first!.value)) }
        harness.session.press(KeyPress(code: KeyCode.enter, text: "\r", plain: 13))
        try await harness.wait("the echo") { harness.lines.prefix(2) == ["مرحبا", "مرحبا"] }
    }

    @Test func optionCanBeAlt() async throws {
        let harness = try Harness("/bin/cat")
        // The terminal echoes Escape as ^[. On an Arabic layout, too.
        var key = KeyPress(code: 11, modifiers: .option, text: "b", plain: 0x62)
        key.optionIsAlt = true
        harness.session.press(key)
        key.text = "لا"
        key.plain = 0x0644
        harness.session.press(key)
        try await harness.wait("the echo") { harness.lines.first == "^[b^[b" }
    }

    @Test func controlWorksOnAnArabicLayout() async throws {
        let harness = try Harness("/bin/cat")
        try await Task.sleep(for: .milliseconds(100))
        // The C key types ؤ on the Arabic layout.
        harness.session.press(KeyPress(code: 8, modifiers: .control, text: "", plain: 0x0624))
        try await harness.wait("the interrupt") { harness.ended }
    }

    @Test func pastedLinesNeedAYes() async throws {
        let harness = try Harness("/bin/cat")
        #expect(harness.session.paste("one\ntwo") == .needsConfirmation)
        #expect(harness.session.paste("سطر واحد") == .pasted)
        #expect(harness.session.paste("") == .empty)
        try await harness.wait("the echo") { harness.lines.first == "سطر واحد" }
    }

    @Test func aSelectionCopiesTextInTheOrderItWasWritten() async throws {
        let harness = try Harness("/bin/echo", ["cat ملاحظات.md now"])
        try await harness.wait("the end") { harness.ended }
        harness.session.select(from: .init(row: 0, column: 4), to: .init(row: 0, column: 13), by: .cell)
        #expect(harness.session.selectedText == "ملاحظات.md")
        harness.session.select(from: .init(row: 0, column: 16), to: .init(row: 0, column: 16), by: .word)
        #expect(harness.session.selectedText == "now")
        let selection = try #require(harness.session.snapshot()?.selections.compactMap { $0 }.first)
        #expect(selection == 15...17)
    }

    @Test func aWrappedLineIsCopiedAsOne() async throws {
        let text = "هذا سطر عربي طويل يلتف على أكثر من صف واحد في الشاشة"
        let harness = try Harness("/bin/echo", [text], columns: 20)
        try await harness.wait("the end") { harness.ended }
        harness.session.selectAll()
        #expect(harness.session.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines) == text)
        let screen = try #require(harness.session.snapshot())
        #expect(screen.rows[screen.above].wraps && screen.rows[screen.above + 1].continues)
    }

    @Test func aProgramCanCopy() async throws {
        let harness = try Harness("/usr/bin/printf", ["\u{1B}]52;c;2YXYsdit2KjYpw==\u{07}"])
        try await harness.wait("the copy") { !harness.copied.isEmpty }
        #expect(harness.copied == String(decoding: Data(base64Encoded: "2YXYsdit2KjYpw==")!, as: UTF8.self))
    }

    @Test func inputIsMarkedForAShellThatDoesNot() async throws {
        let harness = try Harness("/bin/sh")
        try await harness.wait("the prompt") { harness.lines.first?.hasPrefix("$") == true }
        for letter in "ab" { harness.session.press(KeyPress(code: 0, text: String(letter), plain: letter.unicodeScalars.first!.value)) }
        try await harness.wait("the echo") { harness.lines.first == "$ ab" }
        let screen = try #require(harness.session.snapshot())
        #expect(screen.rows[screen.above].cells.prefix(4).map(\.role) == [.output, .output, .input, .input])
        harness.session.press(KeyPress(code: KeyCode.enter, plain: 13))
        try await harness.wait("the answer") { harness.lines.count > 2 }
        let after = try #require(harness.session.snapshot())
        #expect(after.rows[after.above + 1].cells[0].role == .output)
        harness.session.terminate()
    }

    @Test func itKnowsTheFolderAndTheProgram() async throws {
        let harness = try Harness("/bin/sh")
        try await harness.wait("the prompt") { harness.lines.first?.hasPrefix("$") == true }
        #expect(harness.session.directory == "/private/tmp")
        #expect(!harness.session.isBusy)
        harness.session.type("cd /usr/lib; sleep 5\r")
        try await harness.wait("sleep") { harness.session.isBusy && harness.session.programName == "sleep" }
        #expect(harness.session.directory == "/usr/lib")
        harness.session.terminate()
        try await harness.wait("the end") { harness.ended }
    }
}
