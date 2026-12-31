import GhosttyVt

public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public static let shift = KeyModifiers(rawValue: 1 << 0)
    public static let control = KeyModifiers(rawValue: 1 << 1)
    public static let option = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)
    public static let capsLock = KeyModifiers(rawValue: 1 << 4)
}

/// A key press for the program in the terminal.
public struct KeyPress: Sendable {
    /// macOS's virtual key code: the key's place on the keyboard.
    public var code: UInt16
    public var modifiers: KeyModifiers
    /// What the key typed, after input methods.
    public var text: String
    public var isRepeat: Bool
    /// The character the key types on its own in the current layout.
    public var plain: UInt32
    /// Option is the Alt key of other keyboards, and types nothing itself.
    public var optionIsAlt = false

    public init(code: UInt16, modifiers: KeyModifiers = [], text: String = "", isRepeat: Bool = false, plain: UInt32 = 0) {
        self.code = code
        self.modifiers = modifiers
        self.text = text
        self.isRepeat = isRepeat
        self.plain = plain
    }
}

public enum KeyCode {
    public static let left: UInt16 = 123
    public static let right: UInt16 = 124
    public static let down: UInt16 = 125
    public static let up: UInt16 = 126
    public static let enter: UInt16 = 36
    public static let tab: UInt16 = 48
    public static let escape: UInt16 = 53
    public static let backspace: UInt16 = 51

    /// The Latin character printed at a key's place on a US keyboard, so
    /// that shortcuts and Control work on every layout.
    public static func latin(_ code: UInt16) -> Character? { latinKeys[code] }

    private static let latinKeys: [UInt16: Character] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q", 13: "w", 14: "e", 15: "r",
        16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "o", 32: "u", 33: "[", 34: "i", 35: "p", 37: "l", 38: "j", 39: "'", 40: "k", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "n", 46: "m", 47: ".", 49: " ", 50: "`",
    ]

    static func ghostty(_ code: UInt16) -> GhosttyKey { keys[code] ?? GHOSTTY_KEY_UNIDENTIFIED }

    private static let keys: [UInt16: GhosttyKey] = [
        0: GHOSTTY_KEY_A, 1: GHOSTTY_KEY_S, 2: GHOSTTY_KEY_D, 3: GHOSTTY_KEY_F, 4: GHOSTTY_KEY_H, 5: GHOSTTY_KEY_G, 6: GHOSTTY_KEY_Z,
        7: GHOSTTY_KEY_X, 8: GHOSTTY_KEY_C, 9: GHOSTTY_KEY_V, 10: GHOSTTY_KEY_INTL_BACKSLASH, 11: GHOSTTY_KEY_B, 12: GHOSTTY_KEY_Q,
        13: GHOSTTY_KEY_W, 14: GHOSTTY_KEY_E, 15: GHOSTTY_KEY_R, 16: GHOSTTY_KEY_Y, 17: GHOSTTY_KEY_T, 18: GHOSTTY_KEY_DIGIT_1,
        19: GHOSTTY_KEY_DIGIT_2, 20: GHOSTTY_KEY_DIGIT_3, 21: GHOSTTY_KEY_DIGIT_4, 22: GHOSTTY_KEY_DIGIT_6, 23: GHOSTTY_KEY_DIGIT_5,
        24: GHOSTTY_KEY_EQUAL, 25: GHOSTTY_KEY_DIGIT_9, 26: GHOSTTY_KEY_DIGIT_7, 27: GHOSTTY_KEY_MINUS, 28: GHOSTTY_KEY_DIGIT_8,
        29: GHOSTTY_KEY_DIGIT_0, 30: GHOSTTY_KEY_BRACKET_RIGHT, 31: GHOSTTY_KEY_O, 32: GHOSTTY_KEY_U, 33: GHOSTTY_KEY_BRACKET_LEFT,
        34: GHOSTTY_KEY_I, 35: GHOSTTY_KEY_P, 36: GHOSTTY_KEY_ENTER, 37: GHOSTTY_KEY_L, 38: GHOSTTY_KEY_J, 39: GHOSTTY_KEY_QUOTE,
        40: GHOSTTY_KEY_K, 41: GHOSTTY_KEY_SEMICOLON, 42: GHOSTTY_KEY_BACKSLASH, 43: GHOSTTY_KEY_COMMA, 44: GHOSTTY_KEY_SLASH,
        45: GHOSTTY_KEY_N, 46: GHOSTTY_KEY_M, 47: GHOSTTY_KEY_PERIOD, 48: GHOSTTY_KEY_TAB, 49: GHOSTTY_KEY_SPACE, 50: GHOSTTY_KEY_BACKQUOTE,
        51: GHOSTTY_KEY_BACKSPACE, 53: GHOSTTY_KEY_ESCAPE, 65: GHOSTTY_KEY_NUMPAD_DECIMAL, 67: GHOSTTY_KEY_NUMPAD_MULTIPLY,
        69: GHOSTTY_KEY_NUMPAD_ADD, 71: GHOSTTY_KEY_NUM_LOCK, 75: GHOSTTY_KEY_NUMPAD_DIVIDE, 76: GHOSTTY_KEY_NUMPAD_ENTER,
        78: GHOSTTY_KEY_NUMPAD_SUBTRACT, 81: GHOSTTY_KEY_NUMPAD_EQUAL, 82: GHOSTTY_KEY_NUMPAD_0, 83: GHOSTTY_KEY_NUMPAD_1,
        84: GHOSTTY_KEY_NUMPAD_2, 85: GHOSTTY_KEY_NUMPAD_3, 86: GHOSTTY_KEY_NUMPAD_4, 87: GHOSTTY_KEY_NUMPAD_5, 88: GHOSTTY_KEY_NUMPAD_6,
        89: GHOSTTY_KEY_NUMPAD_7, 91: GHOSTTY_KEY_NUMPAD_8, 92: GHOSTTY_KEY_NUMPAD_9, 96: GHOSTTY_KEY_F5, 97: GHOSTTY_KEY_F6,
        98: GHOSTTY_KEY_F7, 99: GHOSTTY_KEY_F3, 100: GHOSTTY_KEY_F8, 101: GHOSTTY_KEY_F9, 103: GHOSTTY_KEY_F11, 105: GHOSTTY_KEY_F13,
        106: GHOSTTY_KEY_F16, 107: GHOSTTY_KEY_F14, 109: GHOSTTY_KEY_F10, 110: GHOSTTY_KEY_CONTEXT_MENU, 111: GHOSTTY_KEY_F12,
        113: GHOSTTY_KEY_F15, 114: GHOSTTY_KEY_INSERT, 115: GHOSTTY_KEY_HOME, 116: GHOSTTY_KEY_PAGE_UP, 117: GHOSTTY_KEY_DELETE,
        118: GHOSTTY_KEY_F4, 119: GHOSTTY_KEY_END, 120: GHOSTTY_KEY_F2, 121: GHOSTTY_KEY_PAGE_DOWN, 122: GHOSTTY_KEY_F1,
        123: GHOSTTY_KEY_ARROW_LEFT, 124: GHOSTTY_KEY_ARROW_RIGHT, 125: GHOSTTY_KEY_ARROW_DOWN, 126: GHOSTTY_KEY_ARROW_UP,
    ]
}
