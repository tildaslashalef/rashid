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

    init(_ program: String, _ arguments: [String] = [], columns: Int = 40, rows: Int = 10, scrollback: Int = 1000) throws {
        let environment = ["TERM": "xterm-256color", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin", "HOME": NSTemporaryDirectory(), "PS1": "$ "]
        session = try TerminalSession(launch: .init(program: program, arguments: [program] + arguments, environment: environment, directory: "/private/tmp"),
                                      columns: columns, rows: rows, palette: testPalette, isDark: true, scrollback: scrollback, quietTime: 0.2)
        session.delegate = self
    }

    var updates = 0
    func sessionDidUpdate(_ session: TerminalSession) { updates += 1 }
    func sessionDidChangeTitle(_ session: TerminalSession) {}
    func sessionDidRing(_ session: TerminalSession) {}
    func session(_ session: TerminalSession, didCopy text: String) { copied = text }
    var events: [SessionEvent] = []
    func session(_ session: TerminalSession, didReport event: SessionEvent) { events.append(event) }
    var asksForClipboard = false
    func sessionWantsClipboard(_ session: TerminalSession) { asksForClipboard = true }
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

    @Test func whatProgramsReportIsHeard() async throws {
        let message = Data("نفّذ؟".utf8).base64EncodedString()
        let text = "\u{1B}]7501;state=blocked:kind=permission:msg=\(message)\u{7}\u{1B}]9;4;1;25\u{7}\u{1B}]777;notify;البناء;اكتمل\u{7}\u{1B}]133;C\u{7}\u{1B}]133;D;3\u{7}"
        let harness = try Harness("/usr/bin/printf", ["%s", text])
        try await harness.wait("the end") { harness.ended }
        #expect(harness.events == [.report(.init(.blocked, message: "نفّذ؟")), .progress(.percent(25)), .notification(title: "البناء", body: "اكتمل"),
                                   .commandStarted, .commandEnded(exitCode: 3)])
    }

    /// A program asks before it sends a picture, and one that it would have
    /// Rashid read from a file is refused.
    @Test(arguments: [("t=d,f=24;AAAA", "OK"), ("t=f,f=24;L2V0Yy9wYXNzd2Q=", "")]) func picturesArePromised(ask: String, answer: String) async throws {
        let script = #"stty raw -echo; printf '\033_Gi=31,s=1,v=1,a=q,\#(ask)\033\\\033[c'; answer=$(dd bs=1 count=12 2>/dev/null | tr -d '\033'); stty sane; echo "answer:$answer""#
        let harness = try Harness("/bin/sh", ["-c", script])
        try await harness.wait("the end") { harness.ended }
        #expect(harness.session.allText.contains("answer:_Gi=31;"))
        #expect(harness.session.allText.contains("answer:_Gi=31;OK") == !answer.isEmpty)
    }

    @Test func aPictureHasAPlaceAndItsPixels() async throws {
        let pixels = Data([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 128]).base64EncodedString()
        let harness = try Harness("/usr/bin/printf", ["%s", "one\r\n\u{1B}_Ga=T,f=32,s=2,v=2,c=4,r=2,z=-1;\(pixels)\u{1B}\\"])
        try await harness.wait("the end") { harness.ended }
        let screen = try #require(harness.session.snapshot())
        let picture = try #require(screen.pictures.first)
        #expect(picture.row == screen.above + 1 && picture.column == 0 && picture.rows == 2 && picture.columns == 4)
        #expect(picture.layer == .belowText && picture.image.image.width == 2)
        let copy = picture.image.image.dataProvider?.data as Data?
        #expect(copy?.prefix(4) == Data([255, 0, 0, 255]))
        // The same pixels are not copied again.
        #expect(harness.session.snapshot()?.pictures.first == picture)
    }

    @Test func aPNGIsReadAndOtherFilesAreNot() throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==")!
        let pixels = try #require(PictureDecoder.pixels(ofPNG: png))
        #expect(pixels.width == 1 && pixels.height == 1 && pixels.data.count == 4)
        #expect(PictureDecoder.pixels(ofPNG: Data("GIF89a".utf8)) == nil)
        #expect(!PictureDecoder.isReasonable(width: 100_000, height: 1) && !PictureDecoder.isReasonable(width: 9000, height: 9000))
    }

    @Test func allTheLinesAskedForAreKept() async throws {
        let harness = try Harness("/usr/bin/seq", ["-f", "%0100g", "20000"], columns: 120, scrollback: 10_000)
        try await harness.wait("the end") { harness.ended }
        let lines = harness.lines.filter { !$0.isEmpty }
        #expect(lines.last.flatMap { Int($0) } == 20000)
        // The oldest go a page at a time, so it can be a little less.
        #expect(lines.count > 9_000)
    }

    @Test func everyLineIsSearchedInItsRow() async throws {
        let harness = try Harness("/bin/sh", ["-c", "for i in $(seq 1 30); do echo line $i; done; echo; echo 'السلام عليكم ورحمة الله وبركاته يا أصدقاء من كل مكان'; echo end"], columns: 20, rows: 6)
        try await harness.wait("the end") { harness.ended }
        let lines = harness.session.lines(from: 0, rows: 7).lines + harness.session.lines(from: 7, rows: 1000).lines
        #expect(lines[4].text == "line 5" && lines[4].row == 4)
        let arabic = try #require(lines.first { $0.text.hasPrefix("السلام") })
        #expect(arabic.row == 31 && arabic.rows == 3)
        #expect(lines.first { $0.text == "end" }?.row == 34)
        // A match in the scrollback can be scrolled to, and is there.
        harness.session.scroll(to: .row(4))
        let screen = try #require(harness.session.snapshot())
        #expect(TextSearch("LINE 5")!.columns(in: screen.rows[screen.above...screen.above]).first?.first?.columns == 0...5)
    }

    @Test func theLastOutputAndLinksAreKnown() async throws {
        let mark = "\u{1B}]133;", end = "\u{7}"
        let text = "\(mark)A\(end)$ \(mark)B\(end)ls\r\n\(mark)C\(end)one\r\ntwo\r\n\(mark)D;0\(end)\(mark)A\(end)$ \(mark)B\(end)\u{1B}]8;;https://example.com/x\(end)here\u{1B}]8;;\(end)"
        let harness = try Harness("/usr/bin/printf", ["%s", text])
        try await harness.wait("the end") { harness.ended }
        #expect(harness.session.lastOutput == "one\ntwo")
        #expect(harness.session.link(at: .init(row: 3, column: 3)) == "https://example.com/x")
        #expect(harness.session.link(at: .init(row: 1, column: 1)) == nil)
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

    /// Closing a pane closes its terminal, whatever its program makes of it.
    @Test func aProgramThatIgnoresTheEndLosesItsTerminal() async throws {
        let harness = try Harness("/bin/sh", ["-c", "trap '' HUP; echo ready; sleep 20"])
        try await harness.wait("the start") { harness.lines.first == "ready" }
        harness.session.terminate()
        try await harness.wait("the end") { harness.ended }
        #expect(!harness.session.isRunning)
    }

    @Test func aProgramThatCannotStartSaysWhy() {
        #expect(throws: POSIXError(.ENOENT)) { try Harness("/nowhere/at-all") }
        #expect(throws: POSIXError(.EACCES)) { try Harness("/etc/hosts") }
    }

    /// Without a shell there would be no way to mend the user's own.
    @Test func anotherShellTakesThePlaceOfABrokenOne() async throws {
        var launch = TerminalSession.Launch(program: "/nowhere/fish", arguments: ["-fish"], environment: ["PATH": "/usr/bin:/bin", "PS1": "$ "], directory: "/private/tmp")
        launch.fallback = "/bin/sh"
        let session = try TerminalSession(launch: launch, columns: 90, rows: 10, palette: testPalette, isDark: true, scrollback: 100)
        #expect(session.allText.hasPrefix("/nowhere/fish could not start: No such file or directory. This is /bin/sh."))
        session.type("echo $0 $SHELL\r")
        for _ in 0..<100 where !session.allText.contains("-sh /bin/sh") { try await Task.sleep(for: .milliseconds(20)) }
        #expect(session.allText.contains("-sh /bin/sh"))
        session.terminate()
    }

    /// The kitty keyboard protocol: a program that asks for it is told when
    /// a key is up again, and any other one gets nothing for that.
    @Test(arguments: [("3", "a^[[97;1:3u"), ("1", "a")]) func aReleaseReachesWhoAskedForIt(flags: String, expected: String) async throws {
        let harness = try Harness("/bin/sh", ["-c", "stty raw -echo; printf '\\033[>\(flags)u'; echo ready; cat -v"])
        try await harness.wait("the program") { harness.lines.first?.hasPrefix("ready") == true }
        let key = KeyPress(code: 0, text: "a", plain: 0x61)
        harness.session.press(key)
        harness.session.release(key)
        harness.session.press(KeyPress(code: 6, text: "z", plain: 0x7A))
        try await harness.wait("the keys") { harness.session.allText.contains("z") }
        #expect(harness.session.allText.replacing("\n", with: "").replacing("ready", with: "").trimmingCharacters(in: .whitespaces) == expected + "z")
        harness.session.terminate()
    }

    /// What is on the screen stays, rows keep their numbers, and more
    /// history comes after.
    @Test func theHistoryCanBeCleared() async throws {
        let harness = try Harness("/bin/sh", ["-c", "seq 1 100; read x; seq 101 150; read x"], columns: 20, rows: 6)
        try await harness.wait("the first part") { harness.lines.contains("100") }
        let session = harness.session
        let row = try #require(session.matches(of: TextSearch("98")!).matches.last?.row)
        session.toggleBookmark(at: .init(row: 10, column: 0))
        session.clearHistory()
        #expect(session.scrollbar.total == 6)
        #expect(harness.lines.contains("98") && !harness.lines.contains("50"))
        #expect(session.matches(of: TextSearch("98")!).matches.map(\.row) == [row])
        #expect(!session.scrollToBookmark(forward: true))
        session.type("\r")
        try await harness.wait("the second part") { harness.lines.contains("150") }
        #expect(harness.lines.contains("98") && harness.lines.contains("101"))
        #expect(session.matches(of: TextSearch("98")!).matches.map(\.row) == [row])
        session.terminate()
    }

    /// A long mark comes in pieces, and nothing around it is lost.
    @Test func aLongMarkComesInPieces() async throws {
        let harness = try Harness("/bin/sh", ["-c", "stty raw -echo; echo ready; exec cat"], columns: 60)
        try await harness.wait("the program") { harness.lines.first?.hasPrefix("ready") == true }
        let command = "echo " + String(repeating: "م", count: 900), encoded = command.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        for piece in ["\u{1B}]133;A\u{7}$ \u{1B}]133;B\u{7}typed", "\u{1B}]13", "3;C;cmdline_url=" + encoded.prefix(3001), encoded.dropFirst(3001) + "\u{1B}", "\\\r\nout\r\n\u{1B}]133;D;7\u{1B}", "\\after"] {
            harness.session.type(String(piece))
            try await Task.sleep(for: .milliseconds(60))
        }
        try await harness.wait("the end") { harness.session.allText.contains("after") }
        let last = try #require(harness.session.lastCommand)
        #expect(last.text == command && last.exitCode == 7, "\(last.text.prefix(80)) \(last.text.count) \(last.exitCode ?? -1)")
        #expect(harness.session.allText.contains("$ typed\nout\nafter"), "\(harness.session.allText)")
        harness.session.terminate()
    }

    /// A pane out of sight takes no snapshots, and still hears of changes.
    @Test func anUpdateCanBeSkipped() async throws {
        let harness = try Harness("/bin/cat")
        harness.session.type("one\r")
        try await harness.wait("the first change") { harness.updates > 0 && harness.lines.contains("one") }
        try await Task.sleep(for: .milliseconds(100))
        let before = harness.updates
        harness.session.type("two\r")
        try await Task.sleep(for: .milliseconds(100))
        #expect(harness.updates == before)
        harness.session.skipUpdate()
        harness.session.type("three\r")
        try await harness.wait("another change") { harness.updates > before }
        harness.session.terminate()
    }

    @Test func aLongPasteArrivesWhole() async throws {
        let harness = try Harness("/bin/sh", ["-c", "stty raw -echo; echo go; head -c 200000 | wc -c"])
        try await harness.wait("the start") { harness.lines.first?.hasPrefix("go") == true }
        harness.session.type(String(repeating: "x", count: 200_000))
        try await harness.wait("the count") { harness.session.allText.contains("200000") }
    }

    /// The terminal takes some 1000 bytes at a time, and fish drops a letter
    /// that comes in two parts.
    @Test(arguments: ["", "x", "xx"], ["م", "€", "😀"]) func aLongPasteIsCutBetweenLetters(start: String, letter: String) async throws {
        let harness = try Harness("/bin/sh", ["-c", "stty raw -echo; echo go; sleep 0.4; echo got:$(dd bs=4096 count=1 2>/dev/null | wc -c):"])
        try await harness.wait("the start") { harness.lines.first?.hasPrefix("go") == true }
        harness.session.type(start + String(repeating: letter, count: 3000))
        try await harness.wait("the count") { harness.session.allText.contains(/got: *\d+:/) }
        let count = try #require(harness.session.allText.firstMatch(of: /got: *(\d+):/).flatMap { Int($0.1) })
        #expect(count > 900 && (count - start.utf8.count).isMultiple(of: letter.utf8.count), "\(count)")
        harness.session.terminate()
    }

    @Test func itSaysWhatItIs() async throws {
        let ask = #"stty raw -echo; printf '\033[>q'; answer=$(dd bs=1 count=12 2>/dev/null | tr -d '\033'); stty sane; echo "answer:$answer""#
        let harness = try Harness("/bin/sh", ["-c", ask])
        try await harness.wait("the end") { harness.ended }
        #expect(harness.session.allText.contains("answer:P>|rashid"))
    }

    /// After a full reset the input is marked again, and the title is gone.
    @Test func aResetStartsOver() async throws {
        let harness = try Harness("/bin/sh")
        try await harness.wait("the prompt") { harness.lines.first?.hasPrefix("$") == true }
        harness.session.type("printf '\\033]0;old\\007'\r")
        try await harness.wait("the title") { harness.session.title == "old" }
        harness.session.press(KeyPress(code: 0, text: "x", plain: 0x78))
        #expect(harness.session.marks == .own)
        harness.session.press(KeyPress(code: KeyCode.backspace, plain: 0x7F))
        harness.session.type("printf '\\033c'\r")
        try await harness.wait("the reset") { harness.session.title == "" && harness.session.marks == .none }
        harness.session.terminate()
    }

    @Test func aProgramChoosesThePointer() async throws {
        let harness = try Harness("/usr/bin/printf", ["\u{1B}]22;pointer\u{07}"])
        try await harness.wait("the end") { harness.ended }
        #expect(harness.session.snapshot()?.pointer == .link)
    }

    /// The 240 colours after the first 16 come from the theme, or are the
    /// usual ones. Color 21 is the cube's strongest blue.
    @Test func allColorsCanComeFromTheTheme() async throws {
        let harness = try Harness("/usr/bin/printf", ["\u{1B}[38;5;21mx\u{1B}[38;5;1my"])
        try await harness.wait("the end") { harness.ended }
        #expect(harness.session.snapshot()?.rows.last { $0.textEnd > 0 }?.cells[0].foreground == RGB(0, 0, 255))
        var palette = testPalette
        palette.mixesAllColors = true
        harness.session.setPalette(palette, isDark: true)
        let row = try #require(harness.session.snapshot()?.rows.last { $0.textEnd > 0 })
        #expect(row.cells[0].foreground != RGB(0, 0, 255))
        #expect(row.cells[1].foreground == testPalette.ansi[1])
    }

    @Test func aQuietHistoryIsPacked() async throws {
        let harness = try Harness("/usr/bin/seq", ["-f", "%0100g", "20000"], columns: 120, scrollback: 50_000)
        try await harness.wait("the end") { harness.ended }
        // 20,000 rows of 120 cells are some 19 MB before.
        try await harness.wait("the packing") { harness.session.historyMemory.packed > 0 && harness.session.historyMemory.loose < 5_000_000 }
        // It reads the same.
        #expect(harness.session.lines(from: 0, rows: .max / 2).lines.filter { !$0.text.isEmpty }.count == 20000)
    }

    /// Old rows go once the history is full; the others keep their numbers.
    @Test func aRowKeepsItsNumber() async throws {
        let harness = try Harness("/bin/sh", ["-c", "seq 1 1500; read x; seq 1501 4000; read x; seq 4001 8000; read x; printf '\\033[3J'; echo last"], columns: 20, rows: 6, scrollback: 6000)
        try await harness.wait("the first part") { harness.lines.contains("1500") }
        let search = TextSearch("1490")!, first = harness.session.matches(of: search)
        let row = try #require(first.matches.first?.row)
        #expect(row == 1489 && first.settled > 1489)
        harness.session.type("\r")
        try await harness.wait("the second part") { harness.lines.contains("4000") }
        #expect(harness.session.matches(of: TextSearch("3990")!, from: first.settled).matches.map(\.row) == [3990])
        #expect(harness.session.matches(of: search).matches.map(\.row) == [1489])
        harness.session.type("\r")
        try await harness.wait("the third part") { harness.lines.contains("8000") }
        let third = harness.session.matches(of: TextSearch("7990")!, from: 3000)
        #expect(third.matches.map(\.row) == [7991] && third.dropped > 1490)
        #expect(harness.session.matches(of: search).matches.isEmpty)
        harness.session.scroll(to: .row(7900))
        let screen = try #require(harness.session.snapshot())
        #expect(screen.firstRow + screen.above == 7900)
        harness.session.type("\r")
        try await harness.wait("the end") { harness.ended }
        #expect(harness.session.matches(of: TextSearch("last")!).matches.first?.row ?? 0 > 7990)
    }

    /// A shell that marks its commands: what ran, how it ended, its output.
    @Test func commandsAreKnown() async throws {
        let mark = "\u{1B}]133;", end = "\u{7}"
        func command(_ text: String, _ output: String, _ code: Int) -> String {
            "\(mark)A\(end)$ \(mark)B\(end)\(text)\r\n\(mark)C\(end)\(output)\(mark)D;\(code)\(end)"
        }
        let long = (1...20).map { "سطر \($0)\r\n" }.joined()
        let harness = try Harness("/usr/bin/printf", ["%s", command("ls", "one\r\n", 0) + command("make كل", long, 2) + "\(mark)A\(end)$ \(mark)B\(end)"])
        try await harness.wait("the end") { harness.ended }
        let session = harness.session
        #expect(session.lastCommand?.text == "make كل" && session.lastFailure?.exitCode == 2)
        #expect(session.lastCommand.flatMap { session.output(of: $0) }?.hasPrefix("سطر 1\nسطر 2") == true)
        #expect(session.command(at: 0)?.text == "ls" && session.command(at: 1)?.text == "ls" && session.command(at: 5)?.text == "make كل")
        #expect(session.command(at: 23) == nil)
        // Its output goes on from above, until it is in view itself.
        #expect(session.snapshot()?.commandAbove?.text == "make كل")
        session.scroll(to: try #require(session.lastFailure))
        let screen = try #require(session.snapshot())
        #expect(screen.commandAbove?.text == "ls" || screen.commandAbove == nil)
        #expect(screen.commands[screen.above + 1]?.hasFailed == true)
    }

    @Test func aCommandOfAPlainShellIsKnownToo() async throws {
        let harness = try Harness("/bin/sh")
        try await harness.wait("the prompt") { harness.lines.first?.hasPrefix("$") == true }
        for letter in "pwd" { harness.session.press(KeyPress(code: 0, text: String(letter), plain: letter.unicodeScalars.first!.value)) }
        try await harness.wait("the echo") { harness.lines.first == "$ pwd" }
        harness.session.press(KeyPress(code: KeyCode.enter, plain: 13))
        try await harness.wait("the answer") { harness.lines.contains("/private/tmp") }
        let command = try #require(harness.session.lastCommand)
        #expect(command.text == "pwd" && command.exitCode == nil)
        // Back at the prompt, and no further: Return is the user's.
        #expect(harness.session.typeAgain("echo again"))
        try await harness.wait("the text at the prompt") { harness.lines.contains { $0.hasSuffix("$ echo again") } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!harness.lines.contains("again"))
        // This shell would run the first line by itself.
        #expect(!harness.session.typeAgain("echo one\necho two"))
        #expect(!harness.session.typeAgain("echo \u{1B}[201~"))
        harness.session.terminate()
    }

    /// The mark of a prompt can come from any program, and undoes no answer.
    @Test func aRefusalHoldsForTheProgram() async throws {
        let harness = try Harness("/bin/sh", ["-i"])
        try await harness.wait("the prompt") { harness.lines.first?.contains("$") == true }
        harness.session.type("/bin/sh -c 'echo ready; read a; printf \"\\033]133;A\\007\"; echo printed; read b'\r")
        try await harness.wait("the program") { harness.lines.contains("ready") }
        harness.session.allowClipboard(.refused, text: nil)
        harness.session.type("\r")
        try await harness.wait("its mark") { harness.lines.contains("printed") }
        #expect(harness.session.clipboardAccess == .refused)
        harness.session.terminate()
    }

    @Test func colorsAreCopiedLineByLine() async throws {
        let harness = try Harness("/usr/bin/printf", ["%s", "\u{1B}[31mred\u{1B}[0m <b>\r\n\u{1B}[1mمرحبا\r\nيا عالم\u{1B}[0m"])
        try await harness.wait("the end") { harness.ended }
        harness.session.selectAll()
        let html = try #require(harness.session.selectedHTML(foreground: RGB(1, 2, 3), background: RGB(255, 255, 255)), "\(harness.lines)")
        #expect(html.contains("<div dir=\"auto\"><span style=\"color: #") && html.contains(">red</span> &lt;b&gt;</div>"))
        #expect(html.contains("<div dir=\"auto\"><span style=\"font-weight: bold;\">مرحبا</span></div><div dir=\"auto\"><span style=\"font-weight: bold;\">يا عالم</span></div>"))
        #expect(html.contains("color: #010203") && !html.contains("var(") && !html.contains("<style"))
    }

    @Test func aScreenComesBack() async throws {
        let long = (1...30).map { "سطر \($0)\r\n" }.joined()
        let first = try Harness("/usr/bin/printf", ["%s", long + "\u{1B}[31mأحمر\u{1B}[0m\u{1B}[?1000h\u{1B}[?2004h$ half"])
        try await first.wait("the end") { first.ended }
        let kept = try #require(first.session.keep())
        let launch = TerminalSession.Launch(program: "/bin/echo", arguments: ["echo", "new"], environment: [:], directory: "/private/tmp")
        let second = try TerminalSession(launch: launch, columns: 40, rows: 10, palette: testPalette, isDark: true, scrollback: 1000, kept: kept)
        for _ in 0..<100 where !second.allText.contains("new") { try await Task.sleep(for: .milliseconds(20)) }
        let lines = second.allText.split(separator: "\n").map(String.init)
        #expect(lines.first == "سطر 1")
        #expect(Array(lines.suffix(2)) == ["أحمر$ half", "new"])
        #expect(!second.wantsMouse)
        let screen = try #require(second.snapshot())
        let red = screen.rows.last { $0.cells.first?.scalar == 0x623 }
        #expect(red?.cells.first?.foreground == testPalette.ansi[1])
        // What can't be read is left alone, and the shell starts as always.
        #expect(TerminalSession.terminal(from: Data("nonsense".utf8)) == nil)
        #expect(TerminalSession.terminal(from: kept.dropLast(100)) == nil)
    }

    /// The other screen, of an editor for example, is not what comes back.
    @Test func theUsualScreenComesBack() async throws {
        let first = try Harness("/usr/bin/printf", ["%s", "before\r\n\u{1B}[?1049heditor"])
        try await first.wait("the end") { first.ended }
        let launch = TerminalSession.Launch(program: "/bin/echo", arguments: ["echo", "after"], environment: [:], directory: "/private/tmp")
        let second = try TerminalSession(launch: launch, columns: 40, rows: 10, palette: testPalette, isDark: true, scrollback: 1000, kept: first.session.keep())
        for _ in 0..<100 where !second.allText.contains("after") { try await Task.sleep(for: .milliseconds(20)) }
        #expect(second.allText.contains("before") && !second.allText.contains("editor"))
    }

    /// The clipboard is the user's: nothing is told before they say yes.
    @Test func programsAskForTheClipboard() async throws {
        let ask = "printf '\\033]52;c;?\\007'; IFS= read -r -t 2 -d \"$(printf '\\007')\" a; printf '<%s>\\n' \"${a#*52;}\"; "
        let harness = try Harness("/bin/bash", ["-c", "stty -echo -icanon; " + ask + "read -r -n 1 k; " + ask + ask])
        try await harness.wait("the first answer") { harness.lines.contains { $0.hasPrefix("<") } }
        #expect(harness.lines.first { $0.hasPrefix("<") } == "<c;>")
        #expect(harness.asksForClipboard)
        harness.session.allowClipboard(.once, text: "سر")
        harness.session.type("x")
        try await harness.wait("the end") { harness.ended }
        #expect(harness.lines.filter { $0.hasPrefix("<") } == ["<c;>", "<c;\(Data("سر".utf8).base64EncodedString())>", "<c;>"])
    }

    @Test func markedLinesAreFoundAgain() async throws {
        let harness = try Harness("/usr/bin/seq", ["1", "100"])
        try await harness.wait("the end") { harness.ended }
        let session = harness.session
        for row in [10, 60] { session.toggleBookmark(at: .init(row: row, column: 0)) }
        #expect(session.scrollToBookmark(forward: false))
        var screen = try #require(session.snapshot())
        #expect(screen.bookmarks == [screen.above + 1] && screen.rows[screen.above + 1].cells[0].scalar == 0x36)
        #expect(session.scrollToBookmark(forward: false))
        screen = try #require(session.snapshot())
        #expect(screen.firstRow + screen.above == 9)
        session.toggleBookmark(at: .init(row: 10, column: 0))
        session.toggleBookmark(at: .init(row: 60, column: 0))
        #expect(!session.scrollToBookmark(forward: true))
    }

    @Test func clearingTakesTheMarksAway() async throws {
        let harness = try Harness("/bin/sh", ["-c", "echo one; read x; printf '\\033[H\\033[2J'; echo; echo two; sleep 5"])
        try await harness.wait("the line") { harness.lines.contains("one") }
        let session = harness.session
        session.toggleBookmark(at: .init(row: 0, column: 0))
        // Nothing is there to mark.
        session.toggleBookmark(at: .init(row: 5, column: 0))
        #expect(try #require(session.snapshot()).bookmarks.count == 1)
        session.type("\r")
        try await harness.wait("the new text") { harness.lines.contains("two") }
        #expect(try #require(session.snapshot()).bookmarks.isEmpty)
        #expect(!session.scrollToBookmark(forward: true))
        session.terminate()
    }

    /// With paste events (mode 5522) a program fetches the text itself, and
    /// isn't asked about: the user has just pasted it. Only once.
    @Test func aProgramFetchesWhatWasPasted() async throws {
        let script = """
        stty -echo -icanon; until_done() { a=; while IFS= read -r -t 3 -d '\\' b; do a="$a$b"; case "$b" in *status=DONE*|*status=E*) break;; esac; done; }
        fetch() { printf '\\033]5522;type=read:pw=%s:name=%s;%s\\033\\\\' "$1" "$(printf test | base64)" "$(printf text/plain | base64)"; until_done; printf '%s: ' "$2"; printf '%s' "$a" | tr -d '\\033'; echo; }
        printf '\\033[?5522h'; echo ready; until_done
        printf 'event: '; printf '%s' "$a" | tr -d '\\033'; echo
        pw=$(printf '%s' "$a" | sed -n 's/.*pw=\\([A-Za-z0-9+/=]*\\).*/\\1/p' | head -1)
        fetch "$pw" first; fetch "$pw" second; echo end
        """
        let harness = try Harness("/bin/bash", ["-c", script])
        try await harness.wait("the program") { harness.lines.contains("ready") }
        #expect(harness.session.paste("سر") == .pasted)
        try await harness.wait("the event") { harness.lines.contains("end") }
        let text = harness.session.allText.replacing("\n", with: ""), secret = Data("سر".utf8).base64EncodedString()
        let parts = text.split(separator: #/event: |first: |second: /#)
        try #require(parts.count == 4)
        #expect(!parts[1].contains(secret))
        #expect(parts[2].contains(secret))
        #expect(!parts[3].contains(secret))
    }
}
