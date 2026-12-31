import RashidCore
import Testing
@testable import Rashid

@Suite(.serialized) struct ShortcutTests {
    @Test(arguments: [
        ("shift+cmd+d", "shift+cmd+d"), ("Command+Shift+D", "shift+cmd+d"), ("option+cmd+return", "alt+cmd+enter"), ("control+cmd+esc", "ctrl+cmd+escape"),
        ("cmd++", "shift+cmd+="), ("cmd+-", "cmd+-"), ("ctrl+`", "ctrl+`"),
    ])
    func aShortcutIsReadAsWritten(text: String, expected: String) { #expect(Shortcut(text)?.text == expected) }

    @Test(arguments: ["", "cmd", "cmd+", "+d", "cmd+dd", "hyper+d", "cmd+f13", "cmd d"]) func otherTextIsNone(text: String) { #expect(Shortcut(text) == nil) }

    @Test func everyActionsOwnShortcutWorks() {
        for action in Action.allCases {
            if let shortcut = action.standard { #expect(action.refusal(of: shortcut) == nil && Shortcut(shortcut.text) == shortcut, "\(action)") }
        }
    }

    /// What can't be used is told, and the action keeps its own.
    @Test func mistakesInTheFileAreTold() {
        let old = Settings.shared.shortcuts
        defer { Settings.shared.shortcuts = old }
        Settings.shared.shortcuts = ["newTab": "ctrl+t", "splitRight": "command+e", "find": "cmd+wat", "fly": "cmd+y", "closePane": "", "zoomPane": "cmd+c"]
        #expect(Action.newTab.shortcut?.text == "cmd+t" && Action.splitRight.shortcut?.text == "cmd+e" && Action.find.shortcut?.text == "cmd+f" && Action.closePane.shortcut == nil)
        let problems = Action.shortcutProblems
        #expect(problems.count == 4, "\(problems)")
        #expect(problems.contains { $0.hasPrefix("New Tab: Shortcuts need ⌘") } && problems.contains { $0.contains("“fly”") } && problems.contains { $0.hasPrefix("Find: “cmd+wat” is not") })
        #expect(problems.contains { $0.hasPrefix("Zoom Pane: ⌘C is used by Copy") })
    }
}
