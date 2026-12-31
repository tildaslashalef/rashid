import AppKit
import RashidCore
import SwiftUI

extension Command {
    /// How long it took and how it ended; nil when neither is known.
    var summary: String? {
        let parts = [length.map(Self.time), hasFailed ? exitCode.map { "exit code \($0)" } : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    static func time(_ length: TimeInterval) -> String {
        if length < 0.1 { return "under 0.1 s" }
        if length < 10 { return length.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en"))) + " s" }
        return Duration.seconds(length.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow).locale(Locale(identifier: "en")))
    }
}

/// The command that the text in view belongs to, while its own line is out
/// of view. A click goes to it.
struct CommandLabel: View {
    var command: Command
    /// The title beside it says it already.
    var hidesText = false
    var show: () -> Void
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        Button(action: show) {
            HStack(spacing: 7) {
                Circle().fill(command.isRunning ? theme.accent : command.hasFailed ? theme.red : theme.muted).frame(width: 6, height: 6)
                if !hidesText { Text(PlainText.line(command.text, limit: 200)).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.tail) }
                if command.isRunning {
                    TimelineView(.periodic(from: command.start, by: 1)) { now in length(max(0, now.date.timeIntervalSince(command.start)).rounded(.down)) }
                } else if let taken = command.length, taken >= 1 {
                    length(taken)
                }
            }
            .foregroundStyle(isHovered ? theme.text : theme.muted)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(isHovered ? theme.hover : .clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Go to the command \(command.text)")
        .accessibilityValue(command.isRunning ? "Running" : command.summary ?? "")
    }

    private func length(_ time: TimeInterval) -> some View {
        Text(command.isRunning && time < 10 ? "\(Int(time)) s" : Command.time(time)).font(.system(size: 12)).monospacedDigit().foregroundStyle(theme.muted).fixedSize()
    }
}

/// What a menu item does, for items that are no action of the whole app.
private final class MenuWork: NSObject {
    private let work: () -> Void
    init(_ work: @escaping () -> Void) { self.work = work }
    @objc func run() { work() }
}

extension NSMenu {
    func add(_ title: String, isEnabled: Bool = true, work: @escaping () -> Void) {
        let item = NSMenuItem(title: title, action: isEnabled ? #selector(MenuWork.run) : nil, keyEquivalent: "")
        // The item holds what it does; its target is weak.
        let target = MenuWork(work)
        (item.target, item.representedObject) = (target, target)
        addItem(item)
    }
}

extension NSPasteboard {
    static func copy(_ text: String) {
        current.clearContents()
        current.setString(text, forType: .string)
        (NSApp.delegate as? AppDelegate)?.clipboardChanged()
    }
}
