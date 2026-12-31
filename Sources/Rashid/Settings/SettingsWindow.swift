import AppKit
import RashidCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, interface, themes, terminal, colors, cursor, shortcuts, notifications

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .interface: "Interface"
        case .themes: "Themes"
        case .terminal: "Terminal"
        case .colors: "Colors"
        case .cursor: "Cursor"
        case .shortcuts: "Shortcuts"
        case .notifications: "Notifications"
        }
    }

    static let groups: [[SettingsPage]] = [[.general], [.interface, .themes], [.terminal, .shortcuts, .notifications]]

    /// The page that leads to this one, when the sidebar doesn't.
    var parent: SettingsPage? { self == .colors || self == .cursor ? .terminal : nil }

    /// What a search finds on the page, besides its title.
    var settings: [String] {
        switch self {
        case .general: ["Open Rashid at login", "Reopen windows, tabs and splits", "Bring back what was on screen", "Open a terminal over any app", "Ask before closing a running program", "New tabs and splits open in", "The rashid command", "Settings as a text file"]
        case .interface: ["Match System", "Light", "Dark", "Window glass", "Pane spacing", "Pane headers", "Strength of inactive panes"]
        case .themes: ["Tint the window with the theme", "Edit the theme in use", "Import a theme"] + (TerminalTheme.builtIn + Settings.shared.ownThemes).map(\.name)
        case .terminal: ["Terminal font", "Font size", "Line height", "Arabic font", "Size next to Latin text", "Thicker strokes", "Ligatures", "Text direction", "Arabic lines start at",
                          "Left and Right follow the screen", "Option key", "Each pane remembers its keyboard", "Protect passwords you type", "Mark commands in zsh", "Lines kept above the screen"]
        case .colors: ["Improve text contrast", "Use Display P3 colors", "Use only the theme's colors", "Mix all 256 colors from the theme", "Bold text uses bright colors"]
        case .cursor: ["Cursor shape", "Blink speed", "Thickness", "Rounded corners", "Keep this shape"]
        case .shortcuts: Action.allCases.map(\.title)
        case .notifications: ["Mark the tab", "Show a notification", "Badge the Dock icon", "Play a sound", "Tell me when a command took longer than", "The bell makes a sound"]
        }
    }
}

enum SettingsWindow {
    private(set) static var window: NSWindow?
    static let navigation = SettingsNavigation()

    static func toggle() {
        if let window, window.isKeyWindow { window.close() } else { show() }
    }

    static func show(_ page: SettingsPage? = nil) {
        if let page { navigation.visit(page) }
        if window == nil {
            let new = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 620),
                               styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            new.title = "Settings"
            new.isReleasedWhenClosed = false
            new.toolbarStyle = .unified
            new.contentViewController = NSHostingController(rootView: SettingsView(navigation: navigation))
            new.setContentSize(NSSize(width: 780, height: 620))
            new.center()
            window = new
        }
        if Development.isScripted { window?.orderBack(nil) } else { NSApp.activate(); window?.makeKeyAndOrderFront(nil) }
    }
}

/// The page shown, and the ones visited before and after it.
@Observable
final class SettingsNavigation {
    private(set) var history: [SettingsPage] = [.general]
    private(set) var position = 0
    /// The theme being changed.
    var editedTheme: TerminalTheme?

    var page: SettingsPage { history[position] }
    var canGoBack: Bool { position > 0 }
    var canGoForward: Bool { position < history.count - 1 }

    func visit(_ page: SettingsPage) {
        ShortcutRecorder.shared.cancel()
        ShortcutRecorder.shared.clear()
        guard page != self.page else { return }
        history = Array(history.prefix(position + 1)) + [page]
        position = history.count - 1
    }

    func travel(_ step: Int) { if history.indices.contains(position + step) { position += step } }
}

private struct SettingsView: View {
    var navigation: SettingsNavigation
    @State private var query = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { navigation.page.parent ?? navigation.page }, set: { if let page = $0 { navigation.visit(page) } })) {
                if query.isEmpty {
                    ForEach(SettingsPage.groups, id: \.self) { group in Section { ForEach(group) { row($0) } } }
                } else {
                    ForEach(SettingsPage.allCases.filter { !matches($0).isEmpty }) { row($0, found: matches($0)) }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $query, placement: .sidebar, prompt: "Search Settings")
            .frame(width: 214)
            .navigationSplitViewColumnWidth(214)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            page
                .formStyle(.grouped)
                .navigationTitle(navigation.page.title)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        ControlGroup {
                            Button("Back", systemImage: "chevron.left") { navigation.travel(-1) }.disabled(!navigation.canGoBack)
                            Button("Forward", systemImage: "chevron.right") { navigation.travel(1) }.disabled(!navigation.canGoForward)
                        }
                        .controlGroupStyle(.navigation)
                    }
                    ToolbarSpacer(.fixed, placement: .navigation)
                }
        }
        .frame(width: 780, height: 620)
        .environment(\.theme, .chosen(isDark: scheme == .dark))
    }

    @ViewBuilder private var page: some View {
        switch navigation.page {
        case .general: GeneralPage()
        case .interface: InterfacePage()
        case .themes: ThemesPage()
        case .terminal: TerminalPage()
        case .colors: ColorsPage()
        case .cursor: CursorPage()
        case .shortcuts: ShortcutsPage()
        case .notifications: NotificationsPage()
        }
    }

    private func matches(_ page: SettingsPage) -> [String] {
        let query = Folding.fold(query)
        return ([page.title] + page.settings).filter { Folding.fold($0).contains(query) }
    }

    private func row(_ page: SettingsPage, found: [String] = []) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(page.title)
                if let first = found.first(where: { $0 != page.title }) { Text(first).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
        } icon: { SettingsIcon(page: page.parent ?? page) }
        .tag(page)
    }
}

/// A row that opens another page.
struct PageRow: View {
    var page: SettingsPage
    var caption: String
    @State private var isHovered = false

    var body: some View {
        Button { SettingsWindow.navigation.visit(page) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.title)
                    Text(caption).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(isHovered ? .secondary : .tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
