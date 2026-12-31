import Foundation
import Testing
@testable import RashidCore

@MainActor @Suite struct SettingsStoreTests {
    private let folder: URL
    private let file: URL
    private let defaults: UserDefaults

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "rashid-settings-\(UUID().uuidString)", directoryHint: .isDirectory).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appending(path: "settings.json")
        defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
    }

    private func write(_ text: String) throws { try Data(text.utf8).write(to: file) }
    private var values: [String: Any] { get throws { try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]) } }

    /// Nobody has said yet that the file changed.
    @Test func anEditMeanwhileIsKept() throws {
        try write(#"{"size": 13}"#)
        let store = SettingsStore(file: file, defaults: defaults)
        store.set("light", forKey: "look")
        try write(#"{"size": 18, "mine": true}"#)
        store.flush()
        #expect(try values["size"] as? Int == 18 && values["mine"] as? Bool == true && values["look"] as? String == "light")
        #expect(store.object("size") as? Int == 18)
    }

    @Test func aFileThatMovedBehindALinkIsStillWatched() async throws {
        try write(#"{"size": 13}"#)
        let store = SettingsStore(file: file, defaults: defaults)
        store.watch()
        defer { store.stopWatching() }
        let dotfiles = folder.appending(path: "dotfiles"), real = dotfiles.appending(path: "rashid.json")
        try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: real)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)
        try await Task.sleep(for: .seconds(1))
        try Data(#"{"size": 20}"#.utf8).write(to: real, options: .atomic)
        for _ in 0..<50 where store.object("size") as? Int != 20 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(store.object("size") as? Int == 20)
        store.set(21, forKey: "size")
        store.flush()
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == real.path)
        #expect(try values["size"] as? Int == 21)
    }

    @Test func aBrokenFileIsTheUsersToMend() throws {
        try write(#"{"size": 13}"#)
        let store = SettingsStore(file: file, defaults: defaults)
        try write(#"{"size": "#)
        store.set("light", forKey: "look")
        store.flush()
        #expect(try String(contentsOf: file, encoding: .utf8) == #"{"size": "#)
        #expect(store.problem != nil)
        try write(#"{"size": 14}"#)
        store.flush()
        #expect(try values["size"] as? Int == 14 && values["look"] as? String == "light")
        #expect(store.problem == nil)
    }

    @Test func aWriteThatFailedIsTriedAgain() throws {
        try write(#"{"size": 13}"#)
        let store = SettingsStore(file: file, defaults: defaults)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        store.set(15, forKey: "size")
        store.flush()
        #expect(store.problem != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        store.set("light", forKey: "look")
        store.flush()
        #expect(store.problem == nil)
        #expect(try values["size"] as? Int == 15 && values["look"] as? String == "light")
    }

    @Test func oneBadThemeOrShortcutLeavesTheOthers() throws {
        let theme = TerminalTheme.standardDark
        let good = String(decoding: try JSONEncoder().encode(theme), as: UTF8.self)
        try write(#"{"themes": [\#(good), {"id": "half", "ansi": []}], "keys": {"find": "cmd+j", "copy": null}}"#)
        let store = SettingsStore(file: file, defaults: defaults)
        #expect(store.list(TerminalTheme.self, "themes") == [theme])
        #expect(store.table("keys") == ["find": "cmd+j"])
        store.set(list: [theme, theme], "themes")
        store.set(table: ["find": "cmd+l"], "keys")
        store.flush()
        #expect(try (values["themes"] as? [Any])?.count == 3)
        #expect(try (values["keys"] as? [String: Any])?.count == 2)
    }

    @Test func aThemeHasAllOfItsColors() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(TerminalTheme.standardDark)) as? [String: Any])
        func read() throws -> TerminalTheme { try JSONDecoder().decode(TerminalTheme.self, from: JSONSerialization.data(withJSONObject: object)) }
        #expect(try read() == .standardDark)
        object["accent"] = 40
        #expect(throws: DecodingError.self) { try read() }
        object["accent"] = 4
        object["ansi"] = ["000000"]
        #expect(throws: DecodingError.self) { try read() }
    }
}
