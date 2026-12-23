import AppKit
import SwiftUI

/// A window and its workspace.
final class WorkspaceWindow: NSObject, NSWindowDelegate {
    let workspace = Workspace()
    let window: NSWindow
    private let onClose: (WorkspaceWindow) -> Void

    static let barHeight: CGFloat = 40

    /// Nil when no shell could start.
    init?(after previous: WorkspaceWindow?, restoring saved: SavedWindow? = nil, directory: String? = nil, adopting pane: Pane? = nil, onClose: @escaping (WorkspaceWindow) -> Void) {
        self.onClose = onClose
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Rashid"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        // An empty toolbar gives the title bar the height of the tabs.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unifiedCompact
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 420, height: 260)
        window.delegate = self
        workspace.window = window
        workspace.theme = .chosen(isDark: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        let folder = directory ?? previous.flatMap { Settings.shared.splitFolder == .same ? $0.workspace.active?.session.directory : nil }
        if let pane { workspace.adopt(pane) } else {
            guard saved.map(workspace.restore) == true || workspace.newTab(directory: folder) != nil else { return nil }
        }
        let content = NSHostingView(rootView: WindowView(workspace: workspace))
        content.sizingOptions = []
        window.contentView = content
        if let saved, NSScreen.screens.contains(where: { $0.visibleFrame.intersection(saved.frame).width > 100 && $0.visibleFrame.contains(CGPoint(x: saved.frame.midX, y: saved.frame.maxY - 10)) }) {
            window.setFrame(saved.frame, display: false)
        } else if let previous {
            window.setFrame(previous.window.frame.offsetBy(dx: 24, dy: -24), display: false)
        } else {
            window.center()
            if !Development.isScripted { window.setFrameAutosaveName("workspace") }
        }
    }

    func show() {
        if Development.isScripted { window.orderBack(nil) } else { window.makeKeyAndOrderFront(nil) }
        workspace.focusActive()
    }

    func windowDidBecomeKey(_ notification: Notification) { workspace.seePanes(); SecureInput.update() }
    func windowDidResignKey(_ notification: Notification) { SecureInput.update() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let running = workspace.runningPrograms
        guard Settings.shared.asksBeforeClosing, !running.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = "Close this window?"
        alert.informativeText = AppDelegate.warning(about: running)
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: sender) { response in
            if response == .alertFirstButtonReturn { sender.close() }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        workspace.closeEverything()
        onClose(self)
    }
}
