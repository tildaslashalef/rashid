import AppKit
import RashidCore

/// Drives a development build from a file, to try it without touching the
/// keyboard or taking the focus from what is in front.
///
///     build/Rashid.app/Contents/MacOS/Rashid --script steps.txt
///
/// Each line is a step: type TEXT, key SHORTCUT, action NAME, wait SECONDS,
/// appearance light|dark, theme ID, fonts LATIN, ARABIC, size W H, settings PAGE, scroll Y (that page), hover X Y, click X Y,
/// typed TEXT (as on a US keyboard), typedArabic TEXT (the same keys on an Arabic one), drag X Y X Y [option] (a click when both are the same), hoverTab NUMBER, find TEXT, matches (waits, prints how many), menu X Y (prints its titles), link X Y (under the pointer), open FOLDER, tip ACTION X Y, pause NAME (prints it and waits, to take a
/// picture), front NUMBER (the window that the next steps are for), pick NUMBER (from the command panel), draw FILE WINDOW (into a PNG, also while the screen is locked: main, about, news or settings), screen, selection, spoken TEXT (what VoiceOver is told, and where TEXT is), tabs, windows, dock (the menu of its icon), focus (print what they name), window
/// (prints the window's number), quit.
///
/// To measure (scripts/perf.sh), each printing a name, a number and a unit with
/// tabs between them: raise (the window over the others, still without the
/// focus), startup, delay NAME TEXT (typing each letter of TEXT), flood NAME
/// COMMAND (its pictures, until nothing new comes).
enum Development {
    private static let script: String? = {
        guard AppData.isDevelopment, let index = CommandLine.arguments.firstIndex(of: "--script"), CommandLine.arguments.indices.contains(index + 1) else { return nil }
        return try? String(contentsOfFile: CommandLine.arguments[index + 1], encoding: .utf8)
    }()

    static var isScripted: Bool { script != nil }
    static let clock = isScripted ? FrameClock() : nil
    /// The window that the steps are for, once a script chose one.
    private(set) weak static var window: WorkspaceWindow?
    /// A script starts from nothing, unless it is about this.
    static var savesWindows: Bool { !isScripted || CommandLine.arguments.contains("--restore") }
    /// Draws as if the window were in front.
    static var actsActive: Bool { isScripted }

    /// As if the Mac asked for more contrast.
    static let actsStrong = isScripted && CommandLine.arguments.contains("--contrast")

    static func run(_ app: AppDelegate) {
        guard let script else { return }
        // Behind other windows the Mac would slow it down.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "A script runs")
        Task {
            defer { ProcessInfo.processInfo.endActivity(activity) }
            for line in script.split(separator: "\n") {
                let words = line.split(separator: " ", maxSplits: 1).map(String.init)
                await step(words[0], words.count > 1 ? words[1] : "", app)
            }
        }
    }

    private static func step(_ name: String, _ value: String, _ app: AppDelegate) async {
        let window = app.current?.window
        let numbers = value.split(separator: " ").compactMap { Double($0) }
        switch name {
        case "type":
            // A text field takes keys only in the window in front.
            if let field = window?.firstResponder as? NSTextView { field.insertText(value, replacementRange: field.selectedRange()); return }
            for letter in value { press(String(letter), code: 200, [], app); try? await Task.sleep(for: .milliseconds(15)) }
        case "key":
            guard let shortcut = Shortcut(value) else { return }
            let code = shortcut.code ?? 200
            let flags = shortcut.menuKey.1
            let text = shortcut.key.count == 1 ? shortcut.key : ["enter": "\r", "tab": "\t", "escape": "\u{1B}", "backspace": "\u{7F}", "space": " "][shortcut.key] ?? shortcut.menuKey.0
            press(text, code: code, flags, app)
        case "action": if let action = Action(rawValue: value) { app.perform(action) }
        case "typed":
            // As typed on a US keyboard, for typing it again on another.
            guard let view = app.current?.workspace.active?.view else { return }
            view.typedKeys.clear()
            for letter in value { if let code = (0...127).first(where: { KeyCode.latin($0) == letter }) { view.typedKeys.type(String(letter), code: code, isShifted: false) } }
            view.session.type(value)
        case "typedArabic":
            // The same keys, on the user's Arabic keyboard.
            guard let view = app.current?.workspace.active?.view, let keyboard = Keyboard.forLetters(rightToLeft: true) else { return }
            view.typedKeys.clear()
            for letter in value {
                guard let code = (0...127).first(where: { KeyCode.latin($0) == letter }) ?? (letter == " " ? 49 : nil), let text = keyboard.text(code, isShifted: false) else { continue }
                view.typedKeys.type(text, code: code, isShifted: false)
                view.session.type(text)
                try? await Task.sleep(for: .milliseconds(90))
            }
        case "paste": app.current?.workspace.active?.view.insert(pasted: value.replacing("\\n", with: "\n"))
        case "raise": window?.orderFrontRegardless()
        case "startup":
            say("start to the shell's prompt", clock?.firstText ?? 0, "ms")
        case "delay":
            guard let clock, let view = app.current?.workspace.active?.view, let name = value.split(separator: " ").first else { return }
            var times: [Double] = []
            for (index, letter) in value.dropFirst(name.count + 1).enumerated() {
                // Not in step with the screen's refresh.
                try? await Task.sleep(for: .milliseconds(40 + index * 7 % 23))
                times.append(await clock.delay(in: view) { press(String(letter), code: 200, [], app) })
            }
            let (middle, slowest) = FrameClock.summary(times, few: 5)
            say("typing a letter, \(name)", middle, "ms")
            say("  slowest 5%", slowest, "ms")
        case "flood":
            guard let clock, let view = app.current?.workspace.active?.view, let name = value.split(separator: " ").first else { return }
            clock.forget()
            view.session.type(value.dropFirst(name.count + 1) + "\r")
            let start = ContinuousClock.now
            while clock.last < start || clock.last.duration(to: .now) < .seconds(1) { try? await Task.sleep(for: .milliseconds(50)) }
            let (middle, slowest) = FrameClock.summary(clock.frames)
            say("window: a frame of \(name)", middle, "ms")
            say("  slowest 1%", slowest, "ms")
        case "wait": try? await Task.sleep(for: .seconds(numbers.first ?? 1))
        case "appearance": Settings.shared.appearance = Appearance(rawValue: value) ?? .system
        case "theme": if let theme = (TerminalTheme.builtIn + Settings.shared.ownThemes).first(where: { $0.id == value }) { Settings.shared.use(theme) }
        case "fonts":
            let families = value.split(separator: ", ").map(String.init)
            if families.count == 2 { (Settings.shared.fontFamily, Settings.shared.arabicFamily) = (families[0], families[1]) }
        case "size": if numbers.count == 2 { window?.setContentSize(NSSize(width: numbers[0], height: numbers[1])) }
        case "editTheme": SettingsWindow.navigation.editedTheme = Settings.shared.theme(isDark: value != "light").toEdit
        case "sheet": print("window", (SettingsWindow.window?.attachedSheet ?? window?.attachedSheet)?.windowNumber ?? 0); fflush(stdout)
        case "settingsFile": Settings.shared.createFile()
        case "settings": SettingsWindow.show(SettingsPage(rawValue: value) ?? .general)
        case "scroll":
            func scrollers(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollers) }
            guard let content = SettingsWindow.window?.contentView, let page = scrollers(content).max(by: { $0.frame.width < $1.frame.width }) else { return }
            page.contentView.scroll(to: NSPoint(x: 0, y: numbers.first ?? 0))
            page.reflectScrolledClipView(page.contentView)
        case "click", "hover":
            guard numbers.count >= 2, let window else { return }
            let point = NSPoint(x: numbers[0], y: window.frame.height - numbers[1])
            let kinds: [NSEvent.EventType] = name == "click" ? [.leftMouseDown, .leftMouseUp] : [.mouseMoved]
            let content = window.contentView?.superview
            let terminal = content?.hitTest(point) as? TerminalView
            for kind in kinds {
                if let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    // A window that isn't in front keeps clicks to itself.
                    if let terminal { kind == .leftMouseDown ? terminal.mouseDown(with: event) : kind == .leftMouseUp ? terminal.mouseUp(with: event) : () } else { window.sendEvent(event) }
                }
            }
        case "hoverTab":
            guard let workspace = app.current?.workspace, let index = numbers.first.map(Int.init), workspace.tabs.indices.contains(index - 1) else { return }
            workspace.hoveredID = workspace.tabs[index - 1].id
        case "front": if let index = numbers.first.map(Int.init), app.windows.indices.contains(index - 1) { Self.window = app.windows[index - 1] }
        case "pick":
            // An entry of the command panel, counted from 1.
            guard let workspace = app.current?.workspace, let index = numbers.first.map(Int.init) else { return }
            let items = workspace.panel.items(workspace)
            print("items", items.map(\.title).joined(separator: " | ")); fflush(stdout)
            if items.indices.contains(index - 1) { workspace.panel.pick(items[index - 1], in: workspace) }
        case "find": app.current?.workspace.active?.finder.query = value
        case "matches":
            guard let finder = app.current?.workspace.active?.finder else { return }
            let start = ContinuousClock.now
            while finder.isLooking { try? await Task.sleep(for: .milliseconds(5)) }
            print("matches", finder.matches.count, "after", start.duration(to: .now))
            fflush(stdout)
        case "menu":
            // The titles of the menu at a point.
            guard numbers.count == 2, let window, let view = app.current?.workspace.active?.view,
                  let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: numbers[0], y: window.frame.height - numbers[1]), modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            print("menu", view.menu(for: event)?.items.map { $0.title + ($0.subtitle.map { " (\($0))" } ?? "") }.joined(separator: " | ") ?? "none")
            fflush(stdout)
        case "link":
            // As if the pointer were there with Command held.
            guard numbers.count == 2, let window, let view = window.contentView?.superview?.hitTest(NSPoint(x: numbers[0], y: window.frame.height - numbers[1])) as? TerminalView,
                  let event = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: numbers[0], y: window.frame.height - numbers[1]), modifierFlags: .command, timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
            view.mouseMoved(with: event)
            print("link", app.current?.workspace.active?.link ?? "none")
            fflush(stdout)
        case "open": app.application(NSApp, open: [URL(filePath: value)])
        case "openLink":
            // What the question says.
            guard let link = URL(string: value).flatMap({ FolderLink($0) }) else { print("link refused"); fflush(stdout); return }
            let alert = app.question(about: link)
            print("question", alert.messageText, alert.informativeText, alert.buttons.map(\.title)); fflush(stdout)
        case "clipboard":
            print("clipboard", NSPasteboard.current.string(forType: .string) ?? "")
            if let html = NSPasteboard.current.string(forType: .html) { print("html", html) }
            fflush(stdout)
        case "pause":
            print("pause", value)
            fflush(stdout)
            try? await Task.sleep(for: .seconds(1.2))
        case "tip":
            let parts = value.split(separator: " ")
            guard parts.count == 3, let action = Action(rawValue: String(parts[0])), let x = Double(parts[1]), let y = Double(parts[2]) else { return }
            app.current?.workspace.tips.show(.init(title: action.title, shortcut: action.shortcut?.label, anchor: CGRect(x: x - 13, y: y - 13, width: 26, height: 26)))
        case "drag":
            guard numbers.count == 4, let window else { return }
            let from = NSPoint(x: numbers[0], y: window.frame.height - numbers[1]), to = NSPoint(x: numbers[2], y: window.frame.height - numbers[3])
            func event(_ kind: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
                NSEvent.mouseEvent(with: kind, location: point, modifierFlags: value.hasSuffix("option") ? .option : [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            guard let view = window.contentView?.superview?.hitTest(from) as? TerminalView else {
                window.sendEvent(event(.leftMouseDown, from))
                for part in 1...10 {
                    let at = Double(part) / 10
                    window.sendEvent(event(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * at, y: from.y + (to.y - from.y) * at)))
                    try? await Task.sleep(for: .milliseconds(30))
                }
                window.sendEvent(event(.leftMouseUp, to))
                return
            }
            view.mouseDown(with: event(.leftMouseDown, from))
            if from != to { view.mouseDragged(with: event(.leftMouseDragged, to)) }
            view.mouseUp(with: event(.leftMouseUp, to))
        case "draw":
            // For a locked screen: the window's own drawing, without the glass.
            let words = value.split(separator: " ").map(String.init)
            guard words.count == 2, let view = (words[1] == "settings" ? SettingsWindow.window : AppWindows.windows[words[1]] ?? window)?.contentView,
                  let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
                (view.window?.backgroundColor ?? .windowBackgroundColor).setFill()
                view.bounds.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            view.cacheDisplay(in: view.bounds, to: picture)
            try? picture.representation(using: .png, properties: [:])?.write(to: URL(filePath: words[0]))
            print("drawn", words[0]); fflush(stdout)
        case "spoken":
            // What VoiceOver is told: the cursor's line, and where a text is.
            guard let view = app.current?.workspace.active?.view, let window else { return }
            let line = view.accessibilityInsertionPointLineNumber()
            print("spoken", line, view.accessibilityString(for: view.accessibilityRange(forLine: line)) ?? "none", view.accessibilitySelectedTextRange())
            if let text = view.accessibilityValue() as? NSString, !value.isEmpty {
                let range = text.range(of: value), frame = window.convertFromScreen(view.accessibilityFrame(for: range))
                print("place", range, Int(frame.minX), Int(window.frame.height - frame.maxY), Int(frame.width), Int(frame.height), view.accessibilityRange(for: NSPoint(x: view.accessibilityFrame(for: range).maxX - 4, y: view.accessibilityFrame(for: range).midY)))
            }
            fflush(stdout)
        case "selection": print("selection", app.current?.workspace.active?.view.selectedText ?? "none"); fflush(stdout)
        case "tabs":
            for tab in app.current?.workspace.tabs ?? [] { print("tab", tab.title, tab.panes.count, tab.zoomedID == nil ? "" : "zoomed") }
            fflush(stdout)
        case "dock": print("dock", app.applicationDockMenu(NSApp)?.items.map(\.title).joined(separator: " | ") ?? "none"); fflush(stdout)
        case "windows": print("windows", app.windows.count, "away", app.awayWindows.count, "visible", app.windows.filter(\.window.isVisible).count); fflush(stdout)
        case "focus": print("focus", window?.firstResponder.map { String(describing: type(of: $0)) } ?? "none"); fflush(stdout)
        case "hit":
            guard numbers.count == 2, let content = window?.contentView else { return }
            print("hit", content.superview?.hitTest(NSPoint(x: numbers[0], y: content.frame.height - numbers[1])).map { String(describing: type(of: $0)) } ?? "none")
            fflush(stdout)
        case "screen": print(app.current?.workspace.active?.session.allText ?? ""); fflush(stdout)
        case "window":
            print("window", (value == "settings" ? SettingsWindow.window : AppWindows.windows[value] ?? window)?.windowNumber ?? 0)
            fflush(stdout)
        case "quit":
            // A sheet would keep the app from going.
            SettingsWindow.navigation.editedTheme = nil
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            try? await Task.sleep(for: .seconds(0.6))
            NSApp.terminate(nil)
        default: print("unknown step", name)
        }
    }

    private static func say(_ name: String, _ value: Double, _ unit: String) { print("\(name)\t\(value)\t\(unit)"); fflush(stdout) }

    private static func press(_ text: String, code: UInt16, _ flags: NSEvent.ModifierFlags, _ app: AppDelegate) {
        guard let window = app.current?.window,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                           isARepeat: false, keyCode: code) else { return }
        if let event = app.handle(event) { window.sendEvent(event) }
    }
}

/// Looks like the window in front, for pictures, wherever the focus is.
final class ScriptedWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    // What the window's own buttons go by.
    @objc(_hasActiveAppearance) var hasActiveAppearance: Bool { true }
    @objc(_hasActiveControls) var hasActiveControls: Bool { true }
    @objc(hasKeyAppearance) var hasKeyAppearance: Bool { true }
    @objc(hasMainAppearance) var hasMainAppearance: Bool { true }
}

extension NSPasteboard {
    /// A script and the tests leave the user's clipboard alone.
    static let current = Development.isScripted || !AppData.isBundled ? NSPasteboard(name: .init("dev.nuclis.rashid.script")) : .general
}
