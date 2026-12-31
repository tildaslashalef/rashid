import AppKit
import RashidCore

/// A key with Command, written "shift+cmd+d".
struct Shortcut: Hashable {
    var modifiers: KeyModifiers
    var key: String

    init(modifiers: KeyModifiers, key: String) { (self.modifiers, self.key) = (modifiers, key) }

    private static let names: [(KeyModifiers, String, String)] = [(.control, "ctrl", "⌃"), (.option, "alt", "⌥"), (.shift, "shift", "⇧"), (.command, "cmd", "⌘")]
    private static let labels = ["left": "←", "right": "→", "up": "↑", "down": "↓", "enter": "↩", "space": "Space", "tab": "⇥", "escape": "esc", "backspace": "⌫"]

    /// Other words for the same keys, as a person may write them.
    private static let synonyms = ["control": "ctrl", "option": "alt", "opt": "alt", "command": "cmd", "return": "enter", "esc": "escape", "delete": "backspace"]

    /// Nil when it is no key, or has a word in it that is none.
    init?(_ text: String) {
        var text = text.lowercased()
        // The plus itself is Shift and the key of the equals sign.
        if text == "+" || text.hasSuffix("++") { text = text.dropLast() + "shift+=" }
        let parts = text.split(separator: "+", omittingEmptySubsequences: false).map { Self.synonyms[String($0)] ?? String($0) }
        modifiers = []
        for part in parts.dropLast() {
            guard let flag = Self.names.first(where: { $0.1 == part })?.0 else { return nil }
            modifiers.insert(flag)
        }
        key = parts.last ?? ""
        guard code != nil else { return nil }
    }

    /// The shortcut a key press is, on any keyboard layout: when the key
    /// does not type a Latin letter, the one at its place counts.
    init?(event: NSEvent) {
        let named: [UInt16: String] = [KeyCode.left: "left", KeyCode.right: "right", KeyCode.up: "up", KeyCode.down: "down", KeyCode.enter: "enter",
                                       76: "enter", 49: "space", KeyCode.tab: "tab", KeyCode.escape: "escape", KeyCode.backspace: "backspace"]
        modifiers = KeyModifiers(event.modifierFlags).subtracting(.capsLock)
        if let name = named[event.keyCode] { key = name; return }
        let typed = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if typed.count == 1, let letter = typed.first, letter.isASCII, letter.isLetter { key = typed; return }
        guard let latin = KeyCode.latin(event.keyCode) else { return nil }
        key = String(latin)
    }

    /// The key's place on the keyboard.
    var code: UInt16? {
        let named: [String: UInt16] = ["left": KeyCode.left, "right": KeyCode.right, "up": KeyCode.up, "down": KeyCode.down, "enter": KeyCode.enter,
                                       "space": 49, "tab": KeyCode.tab, "escape": KeyCode.escape, "backspace": KeyCode.backspace]
        return named[key] ?? (0...127).first { KeyCode.latin($0).map(String.init) == key }
    }

    var text: String {
        Self.names.filter { modifiers.contains($0.0) }.map { $0.1 + "+" }.joined() + key
    }

    /// As menus write it: ⇧⌘D.
    var label: String {
        Self.names.filter { modifiers.contains($0.0) }.map(\.2).joined() + (Self.labels[key] ?? key.uppercased())
    }
}

extension KeyModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.capsLock) { insert(.capsLock) }
    }
}

/// Everything Rashid can do. Menus, buttons, tooltips, the command panel and
/// Settings all read this list.
enum Action: String, CaseIterable, Identifiable {
    case splitRight, splitDown, zoomPane, movePane, closePane, undoClose
    case focusLeft, focusRight, focusUp, focusDown, focusNext, focusPrevious
    case moveDividerLeft, moveDividerRight, moveDividerUp, moveDividerDown, balanceSplits, typeInAll
    case newTab, nextTab, previousTab, goToTab, moveTabLeft, moveTabRight, renameTab, closeTab, goToActivity
    case newWindow, quickTerminal
    case copy, copyWithColors, paste, selectAll, selectWithKeys, find, findNext, findPrevious
    case previousPrompt, nextPrompt, lastFailure, copyLastOutput, saveLastOutput, typeAgain, clear, clearHistory
    case markLine, previousMark, nextMark
    case biggerText, smallerText, actualSize
    case retypeWord, readingView, textDirection, inspector
    case theme, settings, commands, whatsNew, about

    enum Group: String, CaseIterable { case panes = "Panes", tabs = "Tabs", window = "Window", text = "Text", arabic = "Arabic text", app = "App" }

    var id: String { rawValue }

    private var facts: (group: Group, title: String, shortcut: String) {
        switch self {
        case .splitRight: (.panes, "Split Right", "cmd+d")
        case .splitDown: (.panes, "Split Down", "shift+cmd+d")
        case .zoomPane: (.panes, "Zoom Pane", "shift+cmd+enter")
        case .movePane: (.panes, "Move Pane to…", "")
        case .closePane: (.panes, "Close Pane", "cmd+w")
        case .undoClose: (.panes, "Undo Close", "shift+cmd+t")
        case .focusLeft: (.panes, "Focus Pane Left", "alt+cmd+left")
        case .focusRight: (.panes, "Focus Pane Right", "alt+cmd+right")
        case .focusUp: (.panes, "Focus Pane Up", "alt+cmd+up")
        case .focusDown: (.panes, "Focus Pane Down", "alt+cmd+down")
        case .focusNext: (.panes, "Focus Next Pane", "cmd+]")
        case .focusPrevious: (.panes, "Focus Previous Pane", "cmd+[")
        case .moveDividerLeft: (.panes, "Move Divider Left", "ctrl+cmd+left")
        case .moveDividerRight: (.panes, "Move Divider Right", "ctrl+cmd+right")
        case .moveDividerUp: (.panes, "Move Divider Up", "ctrl+cmd+up")
        case .moveDividerDown: (.panes, "Move Divider Down", "ctrl+cmd+down")
        case .balanceSplits: (.panes, "Balance Splits", "ctrl+cmd+=")
        case .typeInAll: (.panes, "Type in All Panes", "shift+cmd+i")
        case .newTab: (.tabs, "New Tab", "cmd+t")
        case .nextTab: (.tabs, "Next Tab", "shift+cmd+]")
        case .previousTab: (.tabs, "Previous Tab", "shift+cmd+[")
        case .goToTab: (.tabs, "Go to Tab…", "")
        case .moveTabLeft: (.tabs, "Move Tab Left", "ctrl+cmd+[")
        case .moveTabRight: (.tabs, "Move Tab Right", "ctrl+cmd+]")
        case .renameTab: (.tabs, "Rename Tab…", "")
        case .closeTab: (.tabs, "Close Tab", "alt+cmd+w")
        case .goToActivity: (.tabs, "Go to Activity", "shift+cmd+a")
        case .newWindow: (.window, "New Window", "cmd+n")
        case .quickTerminal: (.window, "Quick Terminal", "")
        case .copy: (.text, "Copy", "cmd+c")
        case .copyWithColors: (.text, "Copy with Colors", "alt+cmd+c")
        case .paste: (.text, "Paste", "cmd+v")
        case .selectAll: (.text, "Select All", "cmd+a")
        case .selectWithKeys: (.text, "Select with the Keyboard", "shift+cmd+x")
        case .find: (.text, "Find", "cmd+f")
        case .findNext: (.text, "Find Next", "cmd+g")
        case .findPrevious: (.text, "Find Previous", "shift+cmd+g")
        case .previousPrompt: (.text, "Previous Command", "cmd+up")
        case .nextPrompt: (.text, "Next Command", "cmd+down")
        case .lastFailure: (.text, "Go to Last Failed Command", "shift+cmd+e")
        case .typeAgain: (.text, "Type Last Command Again", "shift+cmd+r")
        case .copyLastOutput: (.text, "Copy Last Output", "shift+cmd+c")
        case .saveLastOutput: (.text, "Save Last Output…", "shift+cmd+s")
        case .clear: (.text, "Clear Screen", "cmd+k")
        case .clearHistory: (.text, "Clear History", "alt+cmd+k")
        case .markLine: (.text, "Mark Line", "shift+cmd+m")
        case .previousMark: (.text, "Previous Mark", "shift+cmd+up")
        case .nextMark: (.text, "Next Mark", "shift+cmd+down")
        case .biggerText: (.text, "Bigger Text", "cmd+=")
        case .smallerText: (.text, "Smaller Text", "cmd+-")
        case .actualSize: (.text, "Default Text Size", "cmd+0")
        case .retypeWord: (.arabic, "Retype Word on Other Keyboard", "shift+cmd+k")
        case .readingView: (.text, "Reading View", "shift+cmd+o")
        case .textDirection: (.arabic, "Text Direction", "alt+cmd+r")
        case .inspector: (.arabic, "BiDi Inspector", "alt+cmd+i")
        case .theme: (.app, "Theme…", "")
        case .settings: (.app, "Settings", "cmd+,")
        case .commands: (.app, "Commands", "shift+cmd+p")
        case .whatsNew: (.app, "What's New", "")
        case .about: (.app, "About Rashid", "")
        }
    }

    var group: Group { facts.group }
    var title: String { facts.title }
    var standard: Shortcut? { Shortcut(facts.shortcut) }

    /// Held keys repeat only where one step more is what the user means.
    var repeats: Bool {
        switch self {
        case .focusLeft, .focusRight, .focusUp, .focusDown, .focusNext, .focusPrevious, .moveDividerLeft, .moveDividerRight,
             .moveDividerUp, .moveDividerDown, .nextTab, .previousTab, .biggerText, .smallerText, .findNext, .findPrevious, .previousPrompt, .nextPrompt, .previousMark, .nextMark, .retypeWord: true
        default: false
        }
    }

    /// It asks for something more in the command panel.
    var hasSecondStep: Bool { [.goToTab, .renameTab, .movePane, .theme, .textDirection].contains(self) }

    /// The one the user chose, or none if they took it away. One that can't
    /// be used, from the text file, changes nothing.
    var shortcut: Shortcut? {
        guard let changed = Settings.shared.shortcuts[rawValue] else { return standard }
        guard !changed.isEmpty else { return nil }
        return Shortcut(changed).flatMap { misuse(of: $0) == nil ? $0 : nil } ?? standard
    }

    var isChanged: Bool { Settings.shared.shortcuts[rawValue] != nil }

    static func with(_ shortcut: Shortcut) -> Action? { allCases.first { $0.shortcut == shortcut } }

    /// What is wrong with the shortcuts in the text file.
    static var shortcutProblems: [String] {
        Settings.shared.shortcuts.sorted { $0.key < $1.key }.compactMap { name, text in
            guard let action = Action(rawValue: name) else { return "There is no action “\(PlainText.line(name, limit: 40))”." }
            guard !text.isEmpty else { return nil }
            guard let shortcut = Shortcut(text) else { return "\(action.title): “\(PlainText.line(text, limit: 40))” is not a shortcut. Write it like shift+cmd+d." }
            return action.refusal(of: shortcut).map { "\(action.title): \($0)" }
        }
    }

    /// Why a shortcut can't be used for this action, or nil when it can.
    func refusal(of shortcut: Shortcut) -> String? {
        if let misuse = misuse(of: shortcut) { return misuse }
        if let other = Action.allCases.first(where: { $0 != self && $0.shortcut == shortcut }) { return "\(shortcut.label) is used by \(other.title). Try another." }
        return nil
    }

    /// The same, whatever the other actions have.
    private func misuse(of shortcut: Shortcut) -> String? {
        if self == .quickTerminal, !shortcut.modifiers.contains(.command) {
            // Taken from every app while Rashid runs.
            if shortcut.modifiers.isDisjoint(with: [.control, .option]) { return "This shortcut works in every app, so it needs ⌃, ⌥ or ⌘." }
            if shortcut.modifiers == .control || shortcut.modifiers == .option, shortcut.key.count == 1, shortcut.key.first?.isLetter == true { return "Programs need \(shortcut.label). Try another." }
        } else if !shortcut.modifiers.contains(.command) { return "Shortcuts need ⌘, so that programs get every other key." }
        if shortcut.modifiers == .command, shortcut.key.count == 1, "123456789".contains(shortcut.key) { return "\(shortcut.label) goes to a tab. Try another." }
        if ["cmd+q", "cmd+h", "cmd+m", "alt+cmd+h"].contains(shortcut.text) { return "\(shortcut.label) belongs to macOS. Try another." }
        return nil
    }

    func setShortcut(_ shortcut: Shortcut?) {
        Settings.shared.shortcuts[rawValue] = shortcut == standard ? nil : shortcut?.text ?? ""
    }
}
