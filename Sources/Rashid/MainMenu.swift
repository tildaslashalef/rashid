import AppKit
import RashidCore

/// The menu bar, from the list of actions.
enum MainMenu {
    static func make() -> NSMenu {
        let bar = NSMenu()

        let app = menu("Rashid", in: bar)
        app.addItem(withTitle: "About Rashid", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(item(.settings, title: "Settings…"))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Rashid", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Rashid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = menu("File", in: bar)
        add([.newWindow, .newTab, .quickTerminal, nil, .splitRight, .splitDown, nil, .closePane, .closeTab, .undoClose], to: file)

        let edit = menu("Edit", in: bar)
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        add([.copy, .copyWithColors, .copyLastOutput, .saveLastOutput, .paste, nil, .selectAll, .selectWithKeys, nil, .find, .findNext, .findPrevious, nil, .retypeWord, .typeAgain, .clear], to: edit)

        let view = menu("View", in: bar)
        add([.commands, nil, .biggerText, .smallerText, .actualSize, nil, .previousPrompt, .nextPrompt, .lastFailure, nil, .markLine, .previousMark, .nextMark, nil, .readingView, .textDirection, .inspector, nil], to: view)
        let full = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]

        let panes = menu("Panes", in: bar)
        add([.zoomPane, .balanceSplits, .movePane, .typeInAll, nil, .focusLeft, .focusRight, .focusUp, .focusDown, .focusNext, .focusPrevious, nil,
             .moveDividerLeft, .moveDividerRight, .moveDividerUp, .moveDividerDown], to: panes)

        let window = menu("Window", in: bar)
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        add([.nextTab, .previousTab, .goToTab, .goToActivity, nil, .moveTabLeft, .moveTabRight, .renameTab], to: window)
        NSApp.windowsMenu = window
        return bar
    }

    private static func menu(_ title: String, in bar: NSMenu) -> NSMenu {
        let menu = NSMenu(title: title)
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }

    private static func add(_ actions: [Action?], to menu: NSMenu) {
        for action in actions { menu.addItem(action.map { item($0) } ?? .separator()) }
    }

    static func item(_ action: Action, title: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title ?? action.title, action: #selector(AppDelegate.performMenuAction(_:)), keyEquivalent: "")
        item.representedObject = action.rawValue
        item.target = NSApp.delegate
        if let shortcut = action.shortcut { (item.keyEquivalent, item.keyEquivalentModifierMask) = shortcut.menuKey }
        return item
    }
}

extension Shortcut {
    var menuKey: (String, NSEvent.ModifierFlags) {
        let named: [String: Int] = ["left": NSLeftArrowFunctionKey, "right": NSRightArrowFunctionKey, "up": NSUpArrowFunctionKey, "down": NSDownArrowFunctionKey]
        let plain = ["enter": "\r", "space": " ", "tab": "\t", "escape": "\u{1B}", "backspace": "\u{8}"]
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        let text = named[key].flatMap { UnicodeScalar($0) }.map { String(Character($0)) } ?? plain[key] ?? key
        return (text, flags)
    }
}
