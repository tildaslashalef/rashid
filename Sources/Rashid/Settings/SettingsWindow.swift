import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, interface, themes, terminal, arabic, shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .interface: "Interface"
        case .themes: "Themes"
        case .terminal: "Terminal"
        case .arabic: "Arabic Text"
        case .shortcuts: "Shortcuts"
        }
    }

    static let groups: [[SettingsPage]] = [[.general], [.interface, .themes], [.terminal, .arabic, .shortcuts]]

    private var colors: (OKLCH, OKLCH) {
        switch self {
        case .general: (OKLCH(0.72, 0.01, 240), OKLCH(0.52, 0.012, 240))
        case .interface: (OKLCH(0.62, 0.10, 250), OKLCH(0.46, 0.11, 255))
        case .themes: (OKLCH(0.70, 0.13, 330), OKLCH(0.52, 0.15, 310))
        case .terminal: (OKLCH(0.42, 0.05, 155), OKLCH(0.27, 0.035, 155))
        case .arabic: (OKLCH(0.62, 0.10, 205), OKLCH(0.44, 0.085, 215))
        case .shortcuts: (OKLCH(0.55, 0.008, 240), OKLCH(0.36, 0.008, 240))
        }
    }

    private var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .interface: "macwindow"
        case .themes: "circle.lefthalf.filled"
        case .terminal: "terminal.fill"
        case .arabic: ""
        case .shortcuts: "command"
        }
    }

    var tile: some View {
        ZStack {
            if self == .arabic { Text("ع").font(.system(size: 13, weight: .bold)).offset(y: -2) } else { Image(systemName: symbol).font(.system(size: 11, weight: .medium)) }
        }
        .foregroundStyle(.white)
        .frame(width: 20, height: 20)
        .background(LinearGradient(colors: [colors.0.color, colors.1.color], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 5.5))
        .overlay(RoundedRectangle(cornerRadius: 5.5).strokeBorder(.white.opacity(0.28), lineWidth: 0.5))
    }

    /// What a search finds on the page, besides its title.
    var settings: [String] {
        switch self {
        case .general: ["Open Rashid at login", "Ask before closing a running program", "New tabs and splits open in"]
        case .interface: ["Window glass", "Strength of inactive panes"]
        case .themes: ["Match System", "Light", "Dark"]
        case .terminal: ["Font size", "Keep colours readable", "Cursor shape", "Lines kept above the screen"]
        case .arabic: ["Default direction", "Left and Right follow the screen", "Size next to Latin text"]
        case .shortcuts: Action.allCases.map(\.title)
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

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { navigation.page }, set: { if let page = $0 { navigation.visit(page) } })) {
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
    }

    @ViewBuilder private var page: some View {
        switch navigation.page {
        case .general: GeneralPage()
        case .interface: InterfacePage()
        case .themes: ThemesPage()
        case .terminal: TerminalPage()
        case .arabic: ArabicPage()
        case .shortcuts: ShortcutsPage()
        }
    }

    private func matches(_ page: SettingsPage) -> [String] {
        let query = CommandPanelModel.folded(query)
        return ([page.title] + page.settings).filter { CommandPanelModel.folded($0).contains(query) }
    }

    private func row(_ page: SettingsPage, found: [String] = []) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(page.title)
                if let first = found.first(where: { $0 != page.title }) { Text(first).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
        } icon: { page.tile }
        .tag(page)
    }
}
