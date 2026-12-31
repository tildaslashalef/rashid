import AppKit
import Carbon
import RashidCore

/// A window that drops down from the top of the screen over whatever app is
/// in front, and goes again when it is left. Its shortcut works everywhere,
/// so there is none until the user turns it on.
@Observable
final class QuickTerminal {
    static let shared = QuickTerminal()
    static let usualShortcut = Shortcut(modifiers: .control, key: "`")

    @ObservationIgnored private var hotKey: EventHotKeyRef?
    @ObservationIgnored private var registered: Shortcut?
    @ObservationIgnored private var hasHandler = false
    @ObservationIgnored private weak var window: WorkspaceWindow?

    /// Another app has the keys.
    private(set) var isRefused = false

    /// Asks the Mac for the shortcut, or gives it back.
    func follow() {
        // A script must not take keys from the user.
        let shortcut = Development.isScripted ? nil : Action.quickTerminal.shortcut
        guard shortcut != registered else { return }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        (hotKey, registered, isRefused) = (nil, shortcut, false)
        guard let shortcut, let code = shortcut.code else { return }
        if !hasHandler {
            hasHandler = true
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
                MainActor.assumeIsolated { QuickTerminal.shared.toggle() }
                return noErr
            }, 1, &kind, nil, nil)
        }
        let flags: [(KeyModifiers, Int)] = [(.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey)]
        let modifiers = flags.reduce(0) { shortcut.modifiers.contains($1.0) ? $0 | $1.1 : $0 }
        let id = EventHotKeyID(signature: OSType(0x52534844), id: 1)
        isRefused = RegisterEventHotKey(UInt32(code), UInt32(modifiers), id, GetEventDispatcherTarget(), 0, &hotKey) != noErr
    }

    func toggle() {
        guard let window else { open(); return }
        if window.workspace.tabs.isEmpty {
            // Its last tab was closed a moment ago, and Undo Close can still
            // bring that back, beside a new one.
            guard window.workspace.newTab() != nil else { return }
            (NSApp.delegate as? AppDelegate)?.takeBack(window)
            return
        }
        if window.window.isVisible, window.window.isKeyWindow || Development.isScripted { window.leave() } else { show(window) }
    }

    private func open() {
        guard let new = (NSApp.delegate as? AppDelegate)?.newWindow(isQuick: true) else { return }
        window = new
        show(new)
    }

    func show(_ window: WorkspaceWindow) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }
        window.drop(in: screen.visibleFrame)
    }
}

/// Takes the keyboard without bringing the app in front, so that the app
/// before gets it back.
final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    static func make() -> QuickPanel {
        let panel = QuickPanel(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 420), styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        return panel
    }
}

extension WorkspaceWindow {
    /// Its share of the screen, as the user left it.
    private static let sizeKey = "quickTerminal.size"

    /// Comes down from the top of the space, in the middle.
    func drop(in space: NSRect) {
        let share = AppData.defaults.array(forKey: Self.sizeKey) as? [Double] ?? [1, 0.45]
        let size = NSSize(width: max(window.contentMinSize.width, (space.width * share[0]).rounded()), height: max(window.contentMinSize.height, (space.height * share[1]).rounded()))
        let frame = NSRect(x: (space.midX - size.width / 2).rounded(), y: space.maxY - size.height, width: size.width, height: size.height)
        if Development.isScripted { window.setFrame(frame, display: true); window.orderBack(nil); workspace.focusActive(); return }
        let isStill = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.setFrame(isStill ? frame : frame.offsetBy(dx: 0, dy: 24), display: true)
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        workspace.focusActive()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
            window.animator().setFrame(frame, display: true)
        }
    }

    func leave() {
        // Out at once: the keyboard goes back to the app behind.
        window.orderOut(nil)
    }

    func keepSize() {
        guard let space = window.screen?.visibleFrame, space.width > 0, space.height > 0 else { return }
        AppData.defaults.set([min(1, window.frame.width / space.width), min(1, window.frame.height / space.height)], forKey: Self.sizeKey)
    }
}
