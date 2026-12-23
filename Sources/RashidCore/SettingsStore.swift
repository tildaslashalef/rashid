import CoreServices
import Foundation

/// Where the settings are kept: in the app's own place and, when the user
/// made one, in a text file that can go into their dotfiles. The file then
/// decides: what it leaves out is as Rashid comes. It can be edited while
/// Rashid runs, and a change in Settings is written into it.
@MainActor public final class SettingsStore {
    public let file: URL
    private let defaults: UserDefaults
    private var text: SettingsText?
    /// What the file held when it was last read or written here.
    private var known: Data?
    /// Changes that are not in the file yet.
    private var pending: [String: Any] = [:]
    private var isWaiting = false
    private var stream: FSEventStreamRef?
    private var watched: Set<String> = []
    /// What is in a list or a table but can't be used, to write it back.
    private var odd: [String: Any] = [:]
    /// While the settings are read, setting them changes nothing here.
    public var isLoading = false
    /// The file changed; the settings are to be read again.
    public var onChange: () -> Void = {}

    private var readProblem: String?
    private var writeProblem: String?
    public var problem: String? { readProblem ?? writeProblem }
    public var hasFile: Bool { text != nil || readProblem != nil }

    public init(file: URL, defaults: UserDefaults) {
        (self.file, self.defaults) = (file, defaults)
        read()
    }

    // MARK: Values

    public func object(_ key: String) -> Any? { text.map { $0.values[key] } ?? defaults.object(forKey: key) }

    public func set(_ value: Any, forKey key: String) {
        guard !isLoading else { return }
        defaults.set(value, forKey: key)
        change(value, key)
    }

    private func change(_ value: Any, _ key: String) {
        guard hasFile else { return }
        text?.set(value, for: key)
        pending[key] = value
        writeSoon()
    }

    /// A list, kept as data here and written out in the file. What can't be
    /// read in it is left out, and stays in the file.
    public func list<T: Decodable>(_ type: T.Type, _ key: String) -> [T]? {
        let values = text == nil ? defaults.data(forKey: key).flatMap { try? JSONSerialization.jsonObject(with: $0) } : text?.values[key]
        guard let values = values as? [Any] else { return nil }
        var found: [T] = [], others: [Any] = []
        for value in values {
            if let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed), let item = try? JSONDecoder().decode(type, from: data) { found.append(item) } else { others.append(value) }
        }
        odd[key] = others
        return found
    }

    public func set(list: some Encodable, _ key: String) {
        guard !isLoading, let data = try? JSONEncoder().encode(list), let values = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return }
        let all = values + (odd[key] as? [Any] ?? [])
        defaults.set(try? JSONSerialization.data(withJSONObject: all), forKey: key)
        change(all, key)
    }

    /// The same for a table of texts.
    public func table(_ key: String) -> [String: String]? {
        guard let values = object(key) as? [String: Any] else { return nil }
        odd[key] = values.filter { !($0.value is String) }
        return values.compactMapValues { $0 as? String }
    }

    public func set(table: [String: String], _ key: String) {
        guard !isLoading else { return }
        defaults.set(table, forKey: key)
        change((odd[key] as? [String: Any] ?? [:]).merging(table) { $1 }, key)
    }

    // MARK: The file

    /// Makes the file, with what the user has changed.
    public func createFile(keys: [String]) {
        guard !hasFile else { return }
        var new = SettingsText()
        for key in keys {
            guard let value = defaults.object(forKey: key) else { continue }
            if let data = value as? Data { (try? JSONSerialization.jsonObject(with: data)).map { new.set($0, for: key) } } else { new.set(value, for: key) }
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // One that came just now is the user's.
        if FileManager.default.fileExists(atPath: file.path) { read() } else { text = new; write() }
        watch()
        onChange()
    }

    private func read() {
        // Not there is one thing; there and unreadable is another.
        guard FileManager.default.fileExists(atPath: file.path) else { (text, known, readProblem, writeProblem, pending) = (nil, nil, nil, nil, [:]); return }
        guard let data = try? Data(contentsOf: file) else { readProblem = "Rashid can't read it"; return }
        known = data
        guard var new = SettingsText(data) else { readProblem = "It isn't valid JSON. The last settings that worked are in use"; return }
        // What was changed in Settings meanwhile goes on top.
        for (key, value) in pending { new.set(value, for: key) }
        (text, readProblem) = (new, nil)
    }

    /// A slider sets its value many times a second.
    private func writeSoon() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, isWaiting else { return }
            isWaiting = false
            write()
        }
    }

    /// Before the app goes.
    public func flush() {
        isWaiting = false
        if !pending.isEmpty { write() }
    }

    private func write() {
        // Somebody else may have written since, and nobody said so yet.
        if (try? Data(contentsOf: file)) != known {
            read()
            defer { onChange() }
            save()
        } else {
            save()
        }
    }

    private func save() {
        // A file being repaired is the user's.
        guard let data = text?.data, readProblem == nil else { return }
        let old = writeProblem
        do {
            // Through a link, as dotfiles have it, so that the link stays.
            if data != known { try data.write(to: file.resolvingSymlinksInPath(), options: .atomic) }
            (known, writeProblem, pending) = (data, nil, [:])
        } catch { writeProblem = "Rashid can't write to it: \(error.localizedDescription)" }
        if writeProblem != old { onChange() }
    }

    /// Looks at the folders of the file and of what it links to. Editors
    /// replace a file as often as they write into it.
    public func watch() {
        let folders = folders
        guard folders != watched else { return }
        stopWatching()
        watched = folders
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

    /// The app's own store lives as long as the app; any other stops first.
    public func stopWatching() {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
        (stream, watched) = (nil, [])
    }

    private var folders: Set<String> {
        [file.deletingLastPathComponent().resolvingSymlinksInPath().path, file.resolvingSymlinksInPath().deletingLastPathComponent().path]
    }

    private func look() {
        // It may be a link to another place by now.
        watch()
        let data = try? Data(contentsOf: file)
        guard data != known || (data == nil) == hasFile else { return }
        read()
        if !pending.isEmpty { writeSoon() }
        onChange()
    }
}
