import Carbon
import RashidCore

/// The keyboards the user has turned on in System Settings.
struct Keyboard {
    let id: String
    private let source: TISInputSource

    private init(_ source: TISInputSource) {
        self.source = source
        id = (Self.property(source, kTISPropertyInputSourceID) as NSString?) as String? ?? ""
    }

    private static func property<T: AnyObject>(_ source: TISInputSource, _ key: CFString) -> T? {
        TISGetInputSourceProperty(source, key).map { Unmanaged<T>.fromOpaque($0).takeUnretainedValue() }
    }

    static var current: Keyboard { Keyboard(TISCopyCurrentKeyboardInputSource().takeRetainedValue()) }

    static var all: [Keyboard] {
        let list = TISCreateInputSourceList([kTISPropertyInputSourceIsSelectCapable: true] as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource]
        return (list ?? []).map(Keyboard.init).filter { !$0.id.isEmpty }
    }

    func select() {
        // It changes the keyboard of the whole Mac.
        guard !Development.isScripted, id != Self.current.id else { return }
        TISSelectInputSource(source)
    }

    /// What a key types on it, or nil for one that types nothing.
    func text(_ code: UInt16, isShifted: Bool) -> String? {
        guard let layout = Self.property(source, kTISPropertyUnicodeKeyLayoutData) as CFData? else { return nil }
        var dead: UInt32 = 0, count = 0
        var units = [UniChar](repeating: 0, count: 8)
        let status = CFDataGetBytePtr(layout).withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
            UCKeyTranslate($0, code, UInt16(kUCKeyActionDown), isShifted ? UInt32(shiftKey >> 8) : 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, units.count, &count, &units)
        }
        guard status == noErr, count > 0, units[0] >= 0x20 else { return nil }
        return String(utf16CodeUnits: units, count: count)
    }

    /// Its letters go from right to left.
    var isRightToLeft: Bool {
        // The row of keys that has letters on every keyboard.
        (0...3).contains { code in text(code, isShifted: false).map { TextDirection.isRightToLeft($0) } ?? false }
    }

    /// The one last used for that kind of letters, or the first there is.
    static func forLetters(rightToLeft: Bool) -> Keyboard? {
        let fitting = all.filter { $0.text(0, isShifted: false) != nil && $0.isRightToLeft == rightToLeft }
        return fitting.first { $0.id == lastUsed[rightToLeft] } ?? fitting.first
    }

    private static var lastUsed: [Bool: String] = [:]

    /// Remembers what the user types on, for the next time.
    static func noteUse() {
        let now = current
        if lastUsed[true] != now.id, lastUsed[false] != now.id { lastUsed[now.isRightToLeft] = now.id }
    }
}
