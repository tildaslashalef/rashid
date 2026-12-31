import AppKit
import RashidCore

/// Takes the next keys pressed as the shortcut of an action.
@Observable
final class ShortcutRecorder {
    static let shared = ShortcutRecorder()

    struct Note { var text: String; var isBad = false }

    private(set) var action: Action?
    private(set) var note: Note?

    func begin(_ action: Action) {
        self.action = action
        note = Note(text: "Press the new keys for \(action.title). Esc cancels.")
    }

    func cancel() { action = nil }
    func clear() { note = nil }

    func take(_ event: NSEvent) {
        guard let action, !event.isARepeat, let shortcut = Shortcut(event: event) else { return }
        if event.keyCode == KeyCode.escape { finish("No change."); return }
        if event.keyCode == KeyCode.backspace, !shortcut.modifiers.contains(.command) {
            action.setShortcut(nil)
            finish("\(action.title) has no shortcut now.")
            return
        }
        if let refusal = action.refusal(of: shortcut) { note = Note(text: refusal, isBad: true); return }
        action.setShortcut(shortcut)
        finish("\(action.title) is now \(shortcut.label).")
    }

    /// Back to the shortcut the action came with, if nothing else uses it.
    func reset(_ action: Action) {
        if let standard = action.standard, let other = Action.with(standard), other != action {
            note = Note(text: "\(standard.label) is used by \(other.title). Change that one first.", isBad: true)
            return
        }
        action.setShortcut(action.standard)
        finish("\(action.title) is back to \(action.standard?.label ?? "no shortcut").")
    }

    private func finish(_ text: String) {
        action = nil
        note = Note(text: text)
    }
}
