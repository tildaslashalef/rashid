import Foundation
import Testing
@testable import RashidCore

@Suite struct ThemeTests {
    /// Arabic needs more contrast than Latin does: its dots go first.
    @Test(arguments: TerminalTheme.builtIn) func textIsEasyToRead(_ theme: TerminalTheme) {
        #expect(theme.foreground.contrast(with: theme.background) >= 7)
        #expect(theme.ansi.count == 16)
        for color in theme.ansi[1...6] {
            #expect(color.readable(on: theme.background, atLeast: 3, towards: theme.foreground).contrast(with: theme.background) >= 3)
        }
    }

    @Test func themesAreToldApart() {
        let themes = TerminalTheme.builtIn
        #expect(Set(themes.map(\.id)).count == themes.count)
        #expect(Set(themes.map(\.name)).count == themes.count)
        #expect(TerminalTheme.standardDark.isDark && !TerminalTheme.standardLight.isDark)
    }

    @Test func aGhosttyThemeIsRead() throws {
        let palette = (0..<16).map { "palette = \($0)=#0000\(String(format: "%02x", $0))" }.joined(separator: "\n")
        let theme = try ThemeFile.read(Data("# a comment\nbackground = #101010\nforeground = f0f0f0\ncursor-color = #ff0000\n\(palette)\n".utf8), name: "Mine")
        #expect(theme.name == "Mine" && theme.isDark)
        #expect(theme.background == RGB(16, 16, 16) && theme.foreground == RGB(240, 240, 240) && theme.cursor == RGB(255, 0, 0))
        #expect(theme.ansi[15] == RGB(0, 0, 15))
    }

    @Test func anITermThemeIsRead() throws {
        func color(_ value: Double) -> [String: Double] { ["Red Component": value, "Green Component": value, "Blue Component": value] }
        var list: [String: Any] = ["Background Color": color(1), "Foreground Color": color(0)]
        for index in 0..<8 { list["Ansi \(index) Color"] = color(0.2) }
        let theme = try ThemeFile.read(PropertyListSerialization.data(fromPropertyList: list, format: .xml, options: 0), name: "Mine")
        #expect(!theme.isDark && theme.foreground == RGB(0, 0, 0))
        // The bright colours are the usual ones when it has none.
        #expect(theme.ansi[12] == RGB(51, 51, 51))
    }

    @Test func otherFilesAreRefused() {
        #expect(throws: ThemeFile.Problem.self) { try ThemeFile.read(Data("hello".utf8), name: "x") }
        #expect(throws: ThemeFile.Problem.self) { try ThemeFile.read(Data("background = #000000".utf8), name: "x") }
    }

    @Test func aThemeIsKeptAsItIs() throws {
        let theme = TerminalTheme.builtIn[3]
        #expect(try JSONDecoder().decode(TerminalTheme.self, from: JSONEncoder().encode(theme)) == theme)
    }
}
