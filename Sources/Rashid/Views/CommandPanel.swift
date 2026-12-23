import AppKit
import RashidCore
import SwiftUI

/// Finds and runs any action, goes to a tab, or changes a shortcut.
@Observable
final class CommandPanelModel {
    struct Item: Identifiable {
        var id: String
        var title: String
        var hint: String?
        var isOn = false
        var action: Action?
        var run: () -> Void
    }

    private(set) var isOpen = false
    /// The action whose choices are listed instead of the actions.
    private(set) var step: Action?
    var query = "" { didSet { if query != oldValue { index = 0; ShortcutRecorder.shared.clear() } } }
    var index = 0

    func open(at step: Action? = nil) {
        isOpen = true
        enter(step)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        ShortcutRecorder.shared.cancel()
        ShortcutRecorder.shared.clear()
    }

    private func enter(_ action: Action?) {
        step = action
        query = ""
        index = 0
    }

    var prompt: String {
        switch step {
        case .goToTab: "Go to tab"
        case .renameTab: "New name for this tab"
        case .movePane: "Move this pane to"
        case .theme: "Choose a theme"
        case .textDirection: "Direction for this pane"
        default: "Search commands and tabs"
        }
    }

    func items(_ workspace: Workspace) -> [Item] {
        let words = Folding.fold(query).split(separator: " ")
        func matches(_ text: String) -> Bool { let text = Folding.fold(text); return words.allSatisfy { text.contains($0) } }
        let tabs = workspace.tabs.map { tab in
            Item(id: tab.id.uuidString, title: tab.title, hint: step == nil ? "Tab" : nil, isOn: step != nil && tab.id == workspace.selectedID) { workspace.select(tab) }
        }
        switch step {
        case .goToTab: return tabs.filter { matches($0.title) }
        case .renameTab:
            let name = query.trimmingCharacters(in: .whitespaces)
            let tab = workspace.selected
            if name.isEmpty { return tab?.name == nil ? [] : [Item(id: "auto", title: "Follow the folder again") { tab?.name = nil }] }
            return [Item(id: "name", title: "Rename to \(name)") { tab?.name = name }]
        case .movePane:
            guard let pane = workspace.active, let app = NSApp.delegate as? AppDelegate else { return [] }
            let isAlone = workspace.selected?.panes.count == 1
            var places: [Item] = []
            if !isAlone { places.append(Item(id: "tab", title: "New Tab") { workspace.moveToNewTab(pane) }) }
            if !isAlone || workspace.tabs.count > 1 { places.append(Item(id: "window", title: "New Window") { workspace.release(pane); app.newWindow(adopting: pane) }) }
            for other in app.windows.map(\.workspace) {
                places += other.tabs.filter { $0.id != workspace.selectedID }.map { tab in
                    Item(id: tab.id.uuidString, title: tab.title, hint: other === workspace ? "Tab" : "Other window") { workspace.move(pane, to: tab, in: other) }
                }
            }
            return places.filter { matches($0.title) }
        case .theme:
            // The themes for the screen as it is now, then the other screens.
            let settings = Settings.shared, isDark = workspace.theme.isDark
            let themes = settings.themes(isDark: isDark).map { theme in
                Item(id: theme.id, title: theme.name, isOn: settings.theme(isDark: isDark).id == theme.id) { settings.use(theme) }
            }
            let screens = Appearance.allCases.map { appearance in
                Item(id: appearance.rawValue, title: appearance.title, hint: "Appearance", isOn: settings.appearance == appearance) { settings.appearance = appearance }
            }
            return (themes + screens).filter { matches($0.title) }
        case .textDirection:
            return TextDirection.allCases.map { direction in
                Item(id: direction.rawValue, title: direction.title, isOn: workspace.active?.direction == direction) { workspace.active?.choose(direction) }
            }.filter { matches($0.title) }
        default:
            let actions = Action.allCases.filter { $0 != .commands && matches($0.group.rawValue + " " + $0.title) }.map { action in
                Item(id: action.rawValue, title: action.title, hint: action.shortcut?.label, action: action) { (NSApp.delegate as? AppDelegate)?.perform(action) }
            }
            return words.isEmpty ? actions : actions + tabs.filter { matches($0.title) }
        }
    }

    func pick(_ item: Item, in workspace: Workspace) {
        if let action = item.action, action.hasSecondStep { enter(action); return }
        close()
        workspace.focusActive()
        item.run()
    }

    /// The keys that move through the list. Everything else types.
    func handle(_ event: NSEvent, in workspace: Workspace) -> Bool {
        // An input method that is composing gets every key.
        if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        let items = items(workspace)
        let modifiers = KeyModifiers(event.modifierFlags).subtracting(.capsLock)
        switch event.keyCode {
        case KeyCode.up, KeyCode.down:
            guard modifiers.isEmpty, !items.isEmpty else { return false }
            ShortcutRecorder.shared.clear()
            index = (index + (event.keyCode == KeyCode.down ? 1 : -1) + items.count) % items.count
            return true
        case KeyCode.enter, 76:
            guard items.indices.contains(index) else { return true }
            if modifiers == .command, let action = items[index].action { ShortcutRecorder.shared.begin(action) } else if modifiers.isEmpty { pick(items[index], in: workspace) }
            return true
        case KeyCode.escape:
            if step != nil { enter(nil) } else { close(); workspace.focusActive() }
            return true
        case KeyCode.backspace where step != nil && query.isEmpty:
            enter(nil)
            return true
        default: return false
        }
    }
}

struct CommandPanel: View {
    var workspace: Workspace
    @Bindable var model: CommandPanelModel
    @Environment(\.theme) private var theme
    @FocusState private var isFocused: Bool

    var body: some View {
        let items = model.items(workspace)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.muted)
                TextField(model.prompt, text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.text)
                    .focused($isFocused)
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(theme.hover, in: .rect(cornerRadius: 10))
            .padding(6)

            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            row(item, isSelected: index == model.index)
                                .onContinuousHover { phase in
                                    if case .active = phase, model.index != index, ShortcutRecorder.shared.action == nil { model.index = index }
                                }
                                .onTapGesture { model.pick(item, in: workspace) }
                        }
                        if items.isEmpty, model.step != .renameTab {
                            Text("No matches").foregroundStyle(theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).frame(height: 28)
                        }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: model.index) { if items.indices.contains(model.index) { scroll.scrollTo(items[model.index].id) } }
            }
            .frame(height: min(CGFloat(max(items.count, model.step == .renameTab ? 0 : 1)) * 28, 392))
            .padding(.horizontal, 6)
            .padding(.bottom, 6)

            Rectangle().fill(theme.line).frame(height: 1)
            footer(items.indices.contains(model.index) ? items[model.index] : nil)
        }
        .font(.system(size: 13))
        .frame(width: 372)
        .floatingGlass(radius: 16)
        .onAppear { isFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Commands")
    }

    private func row(_ item: CommandPanelModel.Item, isSelected: Bool) -> some View {
        HStack(spacing: 7) {
            Text(item.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let action = item.action, ShortcutRecorder.shared.action == action {
                    Text("Press keys")
                } else if item.isOn {
                    Image(systemName: "checkmark")
                } else if let hint = item.hint {
                    Text(hint).tracking(item.action == nil ? 0 : 0.6)
                }
                if item.action?.hasSecondStep == true { Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)) }
            }
            .font(.system(size: 12))
            .foregroundStyle(isSelected ? theme.onAccent : theme.muted)
        }
        .foregroundStyle(isSelected ? theme.onAccent : theme.text)
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(isSelected ? theme.accent : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func footer(_ item: CommandPanelModel.Item?) -> some View {
        HStack(spacing: 7) {
            if let note = ShortcutRecorder.shared.note {
                Text(note.text).foregroundStyle(note.isBad ? theme.red : theme.text).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer(minLength: 0)
                if model.step != nil {
                    hint("Back", "esc")
                    if item != nil { hint(model.step == .renameTab ? "Rename" : "Choose", "↩") }
                } else if let item {
                    if item.action != nil { hint("Change Shortcut", "⌘↩") }
                    hint(item.action?.hasSecondStep == true ? "Open" : item.action == nil ? "Go" : "Run", "↩")
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.muted)
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 34)
    }

    @ViewBuilder private func hint(_ text: String, _ key: String) -> some View {
        Text(text)
        Keycap(key).padding(.trailing, 3)
    }
}
