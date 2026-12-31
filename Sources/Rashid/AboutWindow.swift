import AppKit
import RashidCore
import SwiftUI

/// About Rashid, and what is new in it.
enum AppWindows {
    private static var about: NSWindow?
    private static var news: NSWindow?

    static func showAbout() {
        if about == nil { about = make("About Rashid", AboutView(), size: NSSize(width: 340, height: 420), isResizable: false) }
        show(about)
    }

    static func showNews() {
        if news == nil { news = make("What's New", NewsView(text: Self.text("CHANGELOG")), size: NSSize(width: 560, height: 620), isResizable: true) }
        show(news)
    }

    static var windows: [String: NSWindow] { ["about": about, "news": news].compactMapValues(\.self) }

    static func text(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    private static func make(_ title: String, _ view: some View, size: NSSize, isResizable: Bool) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if isResizable { style.insert([.resizable, .miniaturizable]) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = isResizable ? .visible : .hidden
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.setContentSize(size)
        window.center()
        return window
    }

    private static func show(_ window: NSWindow?) {
        if Development.isScripted { window?.orderBack(nil) } else { NSApp.activate(); window?.makeKeyAndOrderFront(nil) }
    }
}

/// What to put in a report.
enum VersionInfo {
    private static func info(_ key: String) -> String { Bundle.main.infoDictionary?[key] as? String ?? "" }

    static let build = info("CFBundleVersion")
    static var name: String { "Version \(AppData.version) (\(build))" }

    static var report: String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var chip = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("machdep.cpu.brand_string", &chip, &size, nil, 0)
        return """
        Rashid \(AppData.version) (\(build))\(AppData.isDevelopment ? ", development build" : "")
        macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion), \(String(decoding: chip.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self))
        libghostty-vt \(info("RashidTerminalVersion"))
        """
    }
}

private struct AboutView: View {
    @State private var isCopied = false

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112).accessibilityHidden(true)
            Text("Rashid").font(.system(size: 24, weight: .semibold)).padding(.top, 8)
            Text(VersionInfo.name).font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 3)
            Text("A terminal whose Arabic is right").font(.system(size: 13)).padding(.top, 14)
            HStack(spacing: 8) {
                Button("What's New") { AppWindows.showNews() }
                Button(isCopied ? "Copied" : "Copy Version Info") {
                    NSPasteboard.copy(VersionInfo.report)
                    isCopied = true
                    Task { try? await Task.sleep(for: .seconds(1.6)); isCopied = false }
                }
            }
            .padding(.top, 18)
            Spacer(minLength: 12)
            VStack(spacing: 3) {
                Text("The terminal inside is [libghostty](https://github.com/ghostty-org/ghostty), by Mitchell Hashimoto and the Ghostty contributors.")
                Text("Much of how it feels was learned from [Rex](https://www.superlogical.com/rex), by Superlogical.")
                Button("Licenses") {
                    if let file = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
                .buttonStyle(.link)
                .padding(.top, 5)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(.init(top: 34, leading: 26, bottom: 20, trailing: 26))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

/// The changelog that comes with the app. It has headings, points and
/// paragraphs, and nothing else.
private struct NewsView: View {
    private enum Line { case version(String), group(String), point(AttributedString), text(AttributedString) }
    private let lines: [Line]

    init(text: String) {
        func styled(_ text: String) -> AttributedString { (try? AttributedString(markdown: text)) ?? AttributedString(text) }
        var lines: [Line] = [], paragraph = ""
        func close() { if !paragraph.isEmpty { lines.append(.text(styled(paragraph))); paragraph = "" } }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if line.hasPrefix("### ") { close(); lines.append(.group(String(line.dropFirst(4)))) }
            else if line.hasPrefix("## ") { close(); lines.append(.version(String(line.dropFirst(3)))) }
            else if line.hasPrefix("- ") { close(); lines.append(.point(styled(String(line.dropFirst(2))))) }
            else if line.hasPrefix("# ") || line.isEmpty { close() }
            else { paragraph += (paragraph.isEmpty ? "" : " ") + line }
        }
        close()
        self.lines = lines
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    switch line {
                    case .version(let name):
                        HStack(spacing: 8) {
                            Text(name).font(.system(size: 20, weight: .semibold))
                            if name == AppData.version { Text("This version").font(.system(size: 11)).padding(.horizontal, 8).padding(.vertical, 3).background(.quaternary, in: .capsule) }
                        }
                        .padding(.top, index == 0 ? 0 : 26)
                        .accessibilityAddTraits(.isHeader)
                    case .group(let name): Text(name).font(.system(size: 14, weight: .semibold)).padding(.top, 12).accessibilityAddTraits(.isHeader)
                    case .point(let text):
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("•").foregroundStyle(.secondary).accessibilityHidden(true)
                            Text(text)
                        }
                    case .text(let text): Text(text).foregroundStyle(.secondary)
                    }
                }
            }
            .font(.system(size: 13))
            .lineSpacing(2.5)
            .textSelection(.enabled)
            .frame(maxWidth: 480, alignment: .leading)
            .padding(.init(top: 20, leading: 34, bottom: 34, trailing: 34))
            .frame(maxWidth: .infinity)
        }
    }
}
