import CoreServices
import Foundation
import RashidCore

/// Where the settings are kept: in the app's own place and, when the user
/// made one, in a text file that can go into their dotfiles. The file then
/// decides: what it leaves out is as Rashid comes. It can be edited while
/// Rashid runs, and a change in Settings is written into it.
final class SettingsStore {
    static let file = AppData.developmentRoot?.appending(path: "settings.json")
        ?? URL.homeDirectory.appending(path: ".config/rashid/settings.json", directoryHint: .notDirectory)

    private let defaults = AppData.defaults
    private var text: SettingsText?
    /// What the file held when it was last read or written here.
    private var known: Data?
    private var isWaiting = false
    private var stream: FSEventStreamRef?
    /// While the settings are read, setting them changes nothing here.
    var isLoading = false
    /// The file changed; the settings are to be read again.
    var onChange: () -> Void = {}

    private(set) var problem: String?
    var hasFile: Bool { text != nil || problem != nil }

    init() { read() }

    // MARK: Values

    func object(_ key: String) -> Any? { text.map { $0.values[key] } ?? defaults.object(forKey: key) }

    func set(_ value: Any, forKey key: String) {
        guard !isLoading else { return }
        defaults.set(value, forKey: key)
        text?.set(value, for: key)
        writeSoon()
    }

    /// Kept as data here, and written out in the file.
    func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        let data = text == nil ? defaults.data(forKey: key) : text?.values[key].flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        return data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    func encode(_ value: some Encodable, _ key: String) {
        guard !isLoading, let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
        if let object = try? JSONSerialization.jsonObject(with: data) { text?.set(object, for: key) }
        writeSoon()
    }

    // MARK: The file

    /// Makes the file, with what the user has changed.
    func createFile(keys: [String]) {
        guard !hasFile else { return }
        var new = SettingsText()
        for key in keys {
            guard let value = defaults.object(forKey: key) else { continue }
            if let data = value as? Data { (try? JSONSerialization.jsonObject(with: data)).map { new.set($0, for: key) } } else { new.set(value, for: key) }
        }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        text = new
        write()
        watch()
        onChange()
    }

    private func read() {
        // Not there is one thing; there and unreadable is another.
        guard FileManager.default.fileExists(atPath: Self.file.path) else { (text, known, problem) = (nil, nil, nil); return }
        guard let data = try? Data(contentsOf: Self.file) else { problem = "Rashid can't read it"; return }
        known = data
        if let new = SettingsText(data) { (text, problem) = (new, nil) } else { problem = "It isn't valid JSON. The last settings that worked are in use" }
    }

    /// A slider sets its value many times a second.
    private func writeSoon() {
        guard text != nil, !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.flush() }
    }

    func flush() {
        guard isWaiting else { return }
        isWaiting = false
        write()
    }

    private func write() {
        // A file being repaired is the user's.
        guard let data = text?.data, problem == nil, data != known else { return }
        do {
            // Through a link, as dotfiles have it, so that the link stays.
            try data.write(to: Self.file.resolvingSymlinksInPath(), options: .atomic)
            known = data
        } catch { problem = "Rashid can't write to it: \(error.localizedDescription)"; onChange() }
    }

    /// Looks at the folders of the file and of what it links to. Editors
    /// replace a file as often as they write into it.
    func watch() {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
        let folders = Set([Self.file.deletingLastPathComponent().resolvingSymlinksInPath().path, Self.file.resolvingSymlinksInPath().deletingLastPathComponent().path])
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            guard let info else { return }
            let store = Unmanaged<SettingsStore>.fromOpaque(info)
            MainActor.assumeIsolated { store.takeUnretainedValue().look() }
        }, &context, Array(folders) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    private func look() {
        let data = try? Data(contentsOf: Self.file)
        guard data != known || (data == nil) == hasFile else { return }
        // What the user wrote wins over a change that was on its way.
        isWaiting = false
        read()
        onChange()
    }
}
