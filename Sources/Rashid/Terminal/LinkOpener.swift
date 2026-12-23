import AppKit
import RashidCore
import UniformTypeIdentifiers

/// What a link in a terminal leads to.
enum LinkTarget: Equatable {
    case address(URL)
    case file(URL)

    /// As it really is, for showing before it opens.
    var label: String {
        switch self {
        case .address(let url): url.absoluteString
        case .file(let url): (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    /// An address a program gave.
    init?(address: String) {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased() else { return nil }
        guard scheme == "file" else { self = .address(url); return }
        // A file on another machine can have the name of one here.
        let host = url.host() ?? ""
        guard ["", "localhost", ProcessInfo.processInfo.hostName].contains(host), FileManager.default.fileExists(atPath: url.path) else { return nil }
        self = .file(URL(filePath: url.path))
    }

    /// A path in the text, if there is such a file.
    init?(path: String, folder: String?) {
        let full = path.hasPrefix("/") ? path : path.hasPrefix("~/") ? NSHomeDirectory() + path.dropFirst(1) : folder.map { $0 + "/" + path }
        guard let full, path != ".", path != "..", FileManager.default.fileExists(atPath: full) else { return nil }
        self = .file(URL(filePath: full).standardizedFileURL)
    }

    /// Opens it, without letting text in a terminal start a program.
    func open(from window: NSWindow?) {
        switch self {
        case .address(let url):
            if Links.safeSchemes.contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url); return }
            guard let window else { return }
            let alert = NSAlert()
            let app = NSWorkspace.shared.urlForApplication(toOpen: url)
            alert.messageText = app.map { "Open this in \(FileManager.default.displayName(atPath: $0.path))?" } ?? "No app opens this address."
            alert.informativeText = String(url.absoluteString.prefix(400))
            if app != nil { alert.addButton(withTitle: "Open") }
            alert.addButton(withTitle: "Cancel")
            alert.beginSheetModal(for: window) { response in
                if app != nil, response == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
            }
        case .file(let url):
            let facts = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey, .isPackageKey, .isExecutableKey])
            guard let facts, let type = facts.contentType else { return }
            if facts.isDirectory == true, facts.isPackage != true { NSWorkspace.shared.open(url); return }
            if facts.isDirectory != true, type.conforms(to: .text) {
                // Only text that no app runs or draws goes to its own app.
                // Scripts, pages, drawings and settings are for reading here.
                if facts.isExecutable != true, LinkSafety.isInert(type) {
                    NSWorkspace.shared.open(url)
                } else if let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText) {
                    NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
                }
                return
            }
            if facts.isExecutable != true, [.image, .pdf, .audiovisualContent].contains(where: type.conforms) { NSWorkspace.shared.open(url); return }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}
