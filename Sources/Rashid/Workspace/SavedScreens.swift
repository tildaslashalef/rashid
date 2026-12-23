import CryptoKit
import Foundation
import RashidCore
import Security

/// What was on screen in each pane, from one start to the next. Only when the
/// user turns it on, since a terminal can hold anything: each file is locked
/// with a key that is in this user's keychain, stays out of backups, and goes
/// when it is old or its pane is.
enum SavedScreens {
    private static let folder = AppData.folder.appending(path: "Screens", directoryHint: .isDirectory)
    private static let longest: TimeInterval = 14 * 24 * 3600

    private static func file(_ pane: UUID) -> URL { folder.appending(path: pane.uuidString + ".screen") }

    static func save(_ panes: [Pane]) {
        guard Settings.shared.keepsScreens, let key = key(makes: true) else { clear(); return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var place = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try place.setResourceValues(values)
        } catch { return }
        for pane in panes {
            // The name goes into the lock, so that no file passes for another.
            let sealed = pane.session.keep().flatMap { try? AES.GCM.seal($0, using: key, authenticating: Data(pane.id.uuidString.utf8)).combined }
            if let sealed { FileManager.default.createFile(atPath: file(pane.id).path, contents: sealed, attributes: [.posixPermissions: 0o600]) } else { try? FileManager.default.removeItem(at: file(pane.id)) }
        }
        remove { !panes.map(\.id).contains($0) }
    }

    static func load(_ pane: UUID) -> Data? {
        remove { date(file($0)).map { -$0.timeIntervalSinceNow > longest } ?? false }
        guard Settings.shared.keepsScreens, let sealed = try? Data(contentsOf: file(pane)),
              let key = key(makes: false), let box = try? AES.GCM.SealedBox(combined: sealed) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: Data(pane.uuidString.utf8))
    }

    /// Nothing stays on the disk.
    static func clear() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func remove(where isOver: (UUID) -> Bool) {
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            guard let pane = UUID(uuidString: file.deletingPathExtension().lastPathComponent), isOver(pane) else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func date(_ file: URL) -> Date? { try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }

    // MARK: The key

    private static func key(makes: Bool) -> SymmetricKey? {
        // A development build leaves nothing outside its own folder.
        if let root = AppData.developmentRoot {
            let file = root.appending(path: "screens.key")
            if let data = try? Data(contentsOf: file) { return SymmetricKey(data: data) }
            guard makes else { return nil }
            let key = SymmetricKey(size: .bits256)
            let isWritten = FileManager.default.createFile(atPath: file.path, contents: key.withUnsafeBytes { Data($0) }, attributes: [.posixPermissions: 0o600])
            return isWritten ? key : nil
        }
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Rashid", kSecAttrAccount: "Saved screens"]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        if status == errSecSuccess, let data = found as? Data { return SymmetricKey(data: data) }
        guard makes, status == errSecItemNotFound else { return nil }
        let key = SymmetricKey(size: .bits256)
        let new = item.merging([kSecValueData: key.withUnsafeBytes { Data($0) }, kSecAttrSynchronizable: false]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess ? key : nil
    }
}
