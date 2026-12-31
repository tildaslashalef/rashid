import AppKit
import RashidCore

/// The windows as they were, to open again after quitting. Programs start
/// anew; what is kept is where everything was.
struct SavedWindow: Codable, Equatable {
    struct Pane: Codable, Equatable {
        var id: UUID
        var folder: String?
        var direction: String?
    }

    struct Tab: Codable, Equatable {
        var name: String?
        var tree: PaneTree
        var panes: [Pane]
        var active: UUID
    }

    var frame: CGRect
    var tabs: [Tab]
    var selected: Int

    private static let key = "windows"

    static func load() -> [SavedWindow] {
        guard let data = AppData.defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SavedWindow].self, from: data)) ?? []
    }

    static func save(_ windows: [SavedWindow]) {
        guard windows != load() else { return }
        AppData.defaults.set(try? JSONEncoder().encode(windows), forKey: key)
    }
}

extension Workspace {
    var saved: SavedWindow {
        let tabs = tabs.map { tab in
            SavedWindow.Tab(name: tab.name, tree: tab.tree, panes: tab.tree.panes.compactMap { tab.panes[$0] }.map { pane in
                .init(id: pane.id, folder: pane.session.directory, direction: pane.ownDirection?.rawValue)
            }, active: tab.activeID)
        }
        return SavedWindow(frame: window?.frame ?? .zero, tabs: tabs, selected: self.tabs.firstIndex { $0.id == selectedID } ?? 0)
    }
}
