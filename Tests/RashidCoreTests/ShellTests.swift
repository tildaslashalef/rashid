import Foundation
import Testing
@testable import RashidCore

/// The Mac's own zsh with Support/shell, in a home of its own.
@MainActor
@Suite struct ShellTests {
    private static let marks = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Support/shell/zsh").standardizedFileURL.path

    private func zsh(_ files: [String: String], dotFolder: String? = nil, ask: (TerminalSession) async throws -> Void) async throws {
        let home = URL.temporaryDirectory.appending(path: "rashid-shell-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        for (name, text) in files {
            let file = home.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        var environment = ["TERM": "xterm-256color", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin", "HOME": home.path]
        if let dotFolder { environment["ZDOTDIR"] = home.appending(path: dotFolder).path }
        var launch = TerminalSession.Launch(program: "/bin/zsh", arguments: ["-zsh"], environment: environment, directory: "/private/tmp")
        launch.markCommands(with: Self.marks)
        let session = try TerminalSession(launch: launch, columns: 80, rows: 24, palette: testPalette, isDark: true, scrollback: 1000)
        defer { session.terminate() }
        try await wait(session, "the prompt") { $0.allText.contains("%") || $0.allText.contains(">") }
        try await ask(session)
    }

    private func wait(_ session: TerminalSession, _ what: String, until done: (TerminalSession) -> Bool) async throws {
        for _ in 0..<250 {
            if done(session) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("timed out waiting for \(what): \(session.allText)")
    }

    private func run(_ text: String, in session: TerminalSession) async throws -> Command {
        let before = session.lastCommand?.id ?? 0
        session.type(text + "\r")
        try await wait(session, text) { ($0.lastCommand?.id ?? 0) > before && $0.lastCommand?.isRunning == false }
        return try #require(session.lastCommand)
    }

    private func output(_ text: String, in session: TerminalSession) async throws -> String? { session.output(of: try await run(text, in: session)) }

    @Test func zshMarksItsCommands() async throws {
        try await zsh([".zshrc": "PS1='%% '"]) { session in
            let first = try await run("print 'مرحبا يا عالم'", in: session)
            #expect(first.text == "print 'مرحبا يا عالم'" && first.exitCode == 0 && first.length != nil)
            #expect(session.output(of: first) == "مرحبا يا عالم")
            let second = try await run("(exit 3)", in: session)
            #expect(second.exitCode == 3 && second.hasFailed)
            // Output that ends without a new line, and an empty line.
            let half = try await output("printf half", in: session)
            #expect(half?.hasPrefix("half") == true)
            session.type("\r")
            let last = try await run("print -r -- $'a;b\\nc'; print $?", in: session)
            #expect(session.output(of: last) == "a;b\nc\n0")
            #expect(last.text == "print -r -- $'a;b\\nc'; print $?")
        }
    }

    /// What is typed again must be what ran, to the letter.
    @Test func zshKeepsACommandAsItIs() async throws {
        try await zsh([".zshrc": "PS1='%% '; setopt interactivecomments"]) { session in
            let lines = try await run("for word in واحد 'a;b' 100%25\rdo print -r -- \"$word\"\rdone", in: session)
            #expect(lines.text == "for word in واحد 'a;b' 100%25\ndo print -r -- \"$word\"\ndone")
            #expect(session.output(of: lines) == "واحد\na;b\n100%25")
        }
    }

    /// The library drops a mark of more than 2 KB; in Arabic that is some
    /// 340 letters.
    @Test(arguments: [1, 40, 400]) func zshMarksALongCommand(words: Int) async throws {
        let text = "print -r -- 'x" + String(repeating: " رسالة طويلة", count: words) + "' | wc -c"
        try await zsh([".zshrc": "PS1='%% '"]) { session in
            let command = try await run(text, in: session)
            #expect(command.text == text && command.exitCode == 0)
            #expect(session.output(of: command)?.trimmingCharacters(in: .whitespaces) == "\(2 + words * 22)")
            let next = try await run("true", in: session)
            #expect(next.text == "true")
        }
    }

    /// The user's own files are read, each once, from where they are.
    @Test func theUsersFilesAreRead() async throws {
        let files = [".zshenv": "seen=env", ".zprofile": "seen+=-profile", ".zshrc": "seen+=-rc; PS1='%% '", ".zlogin": "seen+=-login"]
        try await zsh(files) { session in
            let seen = try await output("print $seen ${ZDOTDIR-none} ${RASHID_ZDOTDIR-none}", in: session)
            #expect(seen == "env-profile-rc-login none none")
        }
        try await zsh(Dictionary(uniqueKeysWithValues: files.map { ("dots/" + $0, $1) }), dotFolder: "dots") { session in
            let seen = try await output("print $seen ${ZDOTDIR:t}", in: session)
            #expect(seen == "env-profile-rc-login dots")
        }
    }

    /// A theme that makes its prompt anew each time, and reads the exit code.
    @Test func aThemeKeepsWorking() async throws {
        try await zsh([".zshrc": "theme() { PS1=\"[$?]> \" }; precmd_functions+=(theme)"]) { session in
            let failed = try await run("(exit 4)", in: session)
            #expect(failed.exitCode == 4)
            try await wait(session, "the theme") { $0.allText.contains("[4]>") }
            let done = try await run("true", in: session)
            #expect(done.exitCode == 0)
        }
    }

    /// Marks of the user's own, such as the ones the README had, are enough.
    @Test func marksAreNotMadeTwice() async throws {
        let own = #"""
        command-marks-precmd()  { print -Pn '\e]133;D;%?\a\e]133;A\a' }
        command-marks-preexec() { print -n '\e]133;C\a' }
        precmd_functions=(command-marks-precmd $precmd_functions)
        preexec_functions+=(command-marks-preexec)
        PS1=$'%% %{\e]133;B\a%}'
        """#
        try await zsh([".zshrc": own]) { session in
            let failed = try await run("(exit 5)", in: session)
            #expect(failed.exitCode == 5)
            let functions = try await output("print ${+functions[_rashid_end]} ${+functions[_rashid_start]}", in: session)
            #expect(functions == "0 0")
        }
    }

    // MARK: fish

    nonisolated private static let fish = ["/opt/homebrew/bin/fish", "/usr/local/bin/fish"].first { FileManager.default.isExecutableFile(atPath: $0) }

    /// A new fish, set up only by what is given here.
    private func fish(_ config: String = "", ask: (TerminalSession) async throws -> Void) async throws {
        let home = URL.temporaryDirectory.appending(path: "rashid-shell-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appending(path: ".config/fish"), withIntermediateDirectories: true)
        try Data("set -g fish_greeting\nfunction fish_prompt; echo -n '> '; end\n\(config)\n".utf8).write(to: home.appending(path: ".config/fish/config.fish"))
        let environment = ["TERM": "xterm-256color", "COLORTERM": "truecolor", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin", "HOME": home.path]
        let session = try TerminalSession(launch: .init(program: Self.fish!, arguments: ["-fish"], environment: environment, directory: "/private/tmp"),
                                          columns: 80, rows: 24, palette: testPalette, isDark: true, scrollback: 1000)
        defer { session.terminate() }
        try await wait(session, "the prompt") { $0.allText.hasPrefix(">") }
        // It has an answer to all it asked, and nothing to complain about.
        #expect(session.allText.trimmingCharacters(in: .whitespacesAndNewlines) == ">")
        try await ask(session)
    }

    @Test(.enabled(if: fish != nil)) func fishMarksItsCommands() async throws {
        try await fish { session in
            let first = try await run("echo 'مرحبا يا عالم'", in: session)
            #expect(first.text == "echo 'مرحبا يا عالم'" && first.exitCode == 0 && first.length != nil)
            #expect(session.output(of: first) == "مرحبا يا عالم")
            let second = try await run("sh -c 'exit 3'", in: session)
            #expect(second.exitCode == 3 && second.hasFailed)
            // A command over several lines is one.
            let loop = try await run("for word in واحد اثنان\recho $word\rend", in: session)
            #expect(loop.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) } == ["for word in واحد اثنان", "echo $word", "end"])
            #expect(session.output(of: loop) == "واحد\nاثنان")
            _ = try await run("cd /usr/bin", in: session)
            #expect(session.directory == "/usr/bin")
        }
    }

    @Test(.enabled(if: fish != nil), arguments: [1, 40, 400]) func fishMarksALongCommand(words: Int) async throws {
        let text = "echo 'x" + String(repeating: " رسالة طويلة", count: words) + "' | wc -c"
        try await fish { session in
            let command = try await run(text, in: session)
            #expect(command.exitCode == 0)
            #expect(command.text == text, "\(command.text.count) of \(text.count): \(command.text.prefix(60)) … \(command.text.suffix(60))")
            #expect(session.output(of: command)?.trimmingCharacters(in: .whitespaces) == "\(2 + words * 22)")
            let next = try await run("true", in: session)
            #expect(next.text == "true")
        }
    }

    /// The prompt stays out of the direction of what is typed after it.
    @Test(.enabled(if: fish != nil)) func fishSaysWhereTheInputStarts() async throws {
        try await fish { session in
            for letter in "echo مرحبا" { session.press(KeyPress(code: 200, text: String(letter), plain: letter.unicodeScalars.first!.value)) }
            try await wait(session, "the echo") { $0.allText.contains("مرحبا") }
            #expect(session.marks == .shell)
            let screen = try #require(session.snapshot())
            let cells = screen.rows[screen.above].cells
            #expect(cells[0].role != .input && cells[2..<12].allSatisfy { $0.role == .input }, "\(cells.prefix(12).map(\.role))")
        }
    }

    /// Control-C and Control-E on an Arabic keyboard, by their places.
    @Test(.enabled(if: fish != nil)) func fishTakesControlKeysFromAnArabicKeyboard() async throws {
        try await fish { session in
            session.type("echo لا")
            try await wait(session, "the echo") { $0.allText.contains("لا") }
            session.press(KeyPress(code: 8, modifiers: .control, plain: 0x624))
            try await Task.sleep(for: .milliseconds(100))
            let command = try await run("echo نعم", in: session)
            #expect(command.text == "echo نعم" && session.output(of: command) == "نعم")
            session.type("two")
            session.press(KeyPress(code: 0, modifiers: .control, plain: 0x634))
            session.type("echo one ")
            #expect(try #require(try await lastText(session)) == "echo one two")
        }
    }

    private func lastText(_ session: TerminalSession) async throws -> String? { try await run("", in: session).text }

    /// Its colours follow when the theme changes from dark to light.
    @Test(.enabled(if: fish != nil)) func fishHearsOfTheTheme() async throws {
        try await fish { session in
            let dark = try await output("echo $fish_terminal_color_theme", in: session)
            #expect(dark == "dark")
            var light = testPalette
            (light.background, light.foreground) = (testPalette.foreground, testPalette.background)
            session.setPalette(light, isDark: false)
            try await Task.sleep(for: .milliseconds(200))
            let now = try await output("echo $fish_terminal_color_theme", in: session)
            #expect(now == "light")
        }
    }

    /// Clear Screen is Control-L, which fish makes scroll; Clear History
    /// takes the rest.
    @Test(.enabled(if: fish != nil)) func fishCanBeCleared() async throws {
        try await fish { session in
            _ = try await run("seq 100 160", in: session)
            session.press(KeyPress(code: 37, modifiers: .control, plain: 0x6C))
            try await wait(session, "an empty screen") { ($0.snapshot().map { screen in screen.rows.dropFirst(screen.above + 1).allSatisfy { $0.textEnd == 0 } }) == true }
            #expect(session.allText.contains("150"))
            session.clearHistory()
            #expect(!session.allText.contains("150"))
            let after = try await output("echo after", in: session)
            #expect(after == "after")
        }
    }

    @Test func onlyZshIsStartedThisWay() {
        var launch = TerminalSession.Launch(program: "/opt/homebrew/bin/fish", arguments: [], environment: ["ZDOTDIR": "/a"], directory: "/")
        launch.markCommands(with: "/marks")
        #expect(launch.environment == ["ZDOTDIR": "/a"])
        launch.program = "/bin/zsh"
        launch.markCommands(with: "/marks")
        #expect(launch.environment == ["ZDOTDIR": "/marks", "RASHID_ZDOTDIR": "/a"])
    }
}
