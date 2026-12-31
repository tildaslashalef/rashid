import Foundation

/// The colours of a terminal: what programs name by number, and the ones
/// they leave to it. The window takes its own colours from these.
public struct TerminalTheme: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var background: RGB
    public var foreground: RGB
    public var cursor: RGB
    /// Black, red, green, yellow, blue, magenta, cyan and white, then the
    /// bright ones.
    public var ansi: [RGB]
    /// Which of them the window uses for what is switched on.
    public var accent: Int

    public init(id: String, name: String, background: RGB, foreground: RGB, cursor: RGB? = nil, ansi: [RGB], accent: Int = 4) {
        self.id = id
        self.name = name
        self.background = background
        self.foreground = foreground
        self.cursor = cursor ?? foreground
        self.ansi = ansi
        self.accent = accent
    }

    /// From a file that people edit: without all of its colours it is none.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let foreground = try values.decode(RGB.self, forKey: .foreground)
        self.init(id: try values.decode(String.self, forKey: .id), name: try values.decode(String.self, forKey: .name),
                  background: try values.decode(RGB.self, forKey: .background), foreground: foreground,
                  cursor: try values.decodeIfPresent(RGB.self, forKey: .cursor), ansi: try values.decode([RGB].self, forKey: .ansi),
                  accent: try values.decodeIfPresent(Int.self, forKey: .accent) ?? 4)
        guard ansi.count == 16, ansi.indices.contains(accent) else {
            throw DecodingError.dataCorruptedError(forKey: .ansi, in: values, debugDescription: "a theme has 16 colours")
        }
    }

    fileprivate init(id: String, name: String, background: UInt32, foreground: UInt32, cursor: UInt32, accent: Int, ansi: [UInt32]) {
        self.init(id: id, name: name, background: RGB(background), foreground: RGB(foreground), cursor: RGB(cursor), ansi: ansi.map(RGB.init), accent: accent)
    }

    public var isDark: Bool { background.contrast(with: RGB(255, 255, 255)) > background.contrast(with: RGB(0, 0, 0)) }
}

extension RGB: Codable {
    public init(_ hex: UInt32) { self.init(UInt8(hex >> 16 & 0xFF), UInt8(hex >> 8 & 0xFF), UInt8(hex & 0xFF)) }

    /// Six hexadecimal digits, with or without a number sign.
    public init?(hex: some StringProtocol) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex.hasPrefix("0x") ? String(hex.dropFirst(2)) : String(hex)
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(value)
    }

    public var hex: String { String(format: "%02x%02x%02x", r, g, b) }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let color = RGB(hex: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a colour")
        }
        self = color
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }

    /// WCAG's contrast ratio, from 1 to 21.
    public func contrast(with other: RGB) -> Double { Contrast.ratio(self, other) }

    /// The colour itself, or as much closer to another as it takes to be
    /// read on a background.
    public func readable(on background: RGB, atLeast ratio: Double, towards target: RGB) -> RGB {
        Contrast(minimum: ratio, towards: target).readable(self, on: background)
    }
}

/// The themes that come with Rashid: few, different from each other, and
/// with text that is easy to read, as dots and tashkeel are the first to go
/// when it isn't. Each has the colours its own authors publish; their
/// licences are in THIRD_PARTY_NOTICES.md.
extension TerminalTheme {
    public static let builtIn: [TerminalTheme] = [
        TerminalTheme(id: "rashid-dark", name: "Rashid Dark", background: 0x070c10, foreground: 0xe1e5e7, cursor: 0x6fd3de, accent: 6,
                      ansi: [0x33393e, 0xfc928a, 0x84d6a2, 0xe9c67d, 0x7fb6ee, 0xd7a0e3, 0x6fd3de, 0xcdd2d4,
                             0x80878c, 0xffa8a0, 0x98eab5, 0xf8dc90, 0x9bccff, 0xe8b6f3, 0x96e7f1, 0xf3f5f7]),
        TerminalTheme(id: "github-dark", name: "GitHub Dark", background: 0x0d1117, foreground: 0xe6edf3, cursor: 0xe6edf3, accent: 4,
                      ansi: [0x484f58, 0xff7b72, 0x3fb950, 0xd29922, 0x58a6ff, 0xbc8cff, 0x39c5cf, 0xb1bac4,
                             0x6e7681, 0xffa198, 0x56d364, 0xe3b341, 0x79c0ff, 0xd2a8ff, 0x56d4dd, 0xffffff]),
        TerminalTheme(id: "catppuccin-mocha", name: "Catppuccin Mocha", background: 0x1e1e2e, foreground: 0xcdd6f4, cursor: 0xf5e0dc, accent: 4,
                      ansi: [0x45475a, 0xf38ba8, 0xa6e3a1, 0xf9e2af, 0x89b4fa, 0xf5c2e7, 0x94e2d5, 0xa6adc8,
                             0x585b70, 0xf37799, 0x89d88b, 0xebd391, 0x74a8fc, 0xf2aede, 0x6bd7ca, 0xbac2de]),
        TerminalTheme(id: "tokyo-night", name: "Tokyo Night", background: 0x1a1b26, foreground: 0xc0caf5, cursor: 0xc0caf5, accent: 4,
                      ansi: [0x15161e, 0xf7768e, 0x9ece6a, 0xe0af68, 0x7aa2f7, 0xbb9af7, 0x7dcfff, 0xa9b1d6,
                             0x414868, 0xff899d, 0x9fe044, 0xfaba4a, 0x8db0ff, 0xc7a9ff, 0xa4daff, 0xc0caf5]),
        TerminalTheme(id: "rose-pine", name: "Rosé Pine", background: 0x191724, foreground: 0xe0def4, cursor: 0xe0def4, accent: 5,
                      ansi: [0x26233a, 0xeb6f92, 0x31748f, 0xf6c177, 0x9ccfd8, 0xc4a7e7, 0xebbcba, 0xe0def4,
                             0x6e6a86, 0xeb6f92, 0x31748f, 0xf6c177, 0x9ccfd8, 0xc4a7e7, 0xebbcba, 0xe0def4]),
        TerminalTheme(id: "kanagawa-dragon", name: "Kanagawa Dragon", background: 0x181616, foreground: 0xc5c9c5, cursor: 0xc8c093, accent: 3,
                      ansi: [0x0d0c0c, 0xc4746e, 0x8a9a7b, 0xc4b28a, 0x8ba4b0, 0xa292a3, 0x8ea4a2, 0xc8c093,
                             0xa6a69c, 0xe46876, 0x87a987, 0xe6c384, 0x7fb4ca, 0x938aa9, 0x7aa89f, 0xc5c9c5]),
        TerminalTheme(id: "everforest-dark", name: "Everforest Dark", background: 0x272e33, foreground: 0xd3c6aa, cursor: 0xd3c6aa, accent: 2,
                      ansi: [0x414b50, 0xe67e80, 0xa7c080, 0xdbbc7f, 0x7fbbb3, 0xd699b6, 0x83c092, 0xd3c6aa,
                             0x859289, 0xe67e80, 0xa7c080, 0xdbbc7f, 0x7fbbb3, 0xd699b6, 0x83c092, 0xd3c6aa]),
        TerminalTheme(id: "gruvbox-material-dark", name: "Gruvbox Material Dark", background: 0x282828, foreground: 0xd4be98, cursor: 0xd4be98, accent: 3,
                      ansi: [0x282828, 0xea6962, 0xa9b665, 0xd8a657, 0x7daea3, 0xd3869b, 0x89b482, 0xd4be98,
                             0x7c6f64, 0xea6962, 0xa9b665, 0xd8a657, 0x7daea3, 0xd3869b, 0x89b482, 0xddc7a1]),
        TerminalTheme(id: "flexoki-dark", name: "Flexoki Dark", background: 0x100f0f, foreground: 0xcecdc3, cursor: 0xcecdc3, accent: 6,
                      ansi: [0x100f0f, 0xd14d41, 0x879a39, 0xd0a215, 0x4385be, 0xce5d97, 0x3aa99f, 0x878580,
                             0x575653, 0xaf3029, 0x66800b, 0xad8301, 0x205ea6, 0xa02f6f, 0x24837b, 0xcecdc3]),
        TerminalTheme(id: "zenbones-dark", name: "Zenbones Dark", background: 0x1c1917, foreground: 0xb4bdc3, cursor: 0xc4cacf, accent: 4,
                      ansi: [0x1c1917, 0xde6e7c, 0x819b69, 0xb77e64, 0x6099c0, 0xb279a7, 0x66a5ad, 0xb4bdc3,
                             0x403833, 0xe8838f, 0x8bae68, 0xd68c67, 0x61abda, 0xcf86c1, 0x65b8c1, 0x888f94]),
        TerminalTheme(id: "rashid-light", name: "Rashid Light", background: 0xfbfdfd, foreground: 0x171e23, cursor: 0x006276, accent: 6,
                      ansi: [0x171e23, 0xa21921, 0x005e31, 0x754b00, 0x135298, 0x7b358b, 0x006276, 0x646a6e,
                             0x565f64, 0xbe222a, 0x00713e, 0x8d5901, 0x1762b6, 0x9240a4, 0x007187, 0x3c4448]),
        TerminalTheme(id: "github-light", name: "GitHub Light", background: 0xffffff, foreground: 0x1f2328, cursor: 0x1f2328, accent: 4,
                      ansi: [0x24292f, 0xcf222e, 0x116329, 0x4d2d00, 0x0969da, 0x8250df, 0x1b7c83, 0x6e7781,
                             0x57606a, 0xa40e26, 0x1a7f37, 0x633c01, 0x218bff, 0xa475f9, 0x3192aa, 0x8c959f]),
        TerminalTheme(id: "dayfox", name: "Dayfox", background: 0xf6f2ee, foreground: 0x3d2b5a, cursor: 0x3d2b5a, accent: 4,
                      ansi: [0x352c24, 0xa5222f, 0x396847, 0xac5402, 0x2848a9, 0x6e33ce, 0x287980, 0xf2e9e1,
                             0x534c45, 0xb3434e, 0x577f63, 0xb86e28, 0x4863b6, 0x8452d5, 0x488d93, 0xf4ece6]),
        TerminalTheme(id: "zenbones-light", name: "Zenbones Light", background: 0xf0edec, foreground: 0x2c363c, cursor: 0x2c363c, accent: 4,
                      ansi: [0xf0edec, 0xa8334c, 0x4f6c31, 0x944927, 0x286486, 0x88507d, 0x3b8992, 0x2c363c,
                             0xcfc1ba, 0x94253e, 0x3f5a22, 0x803d1c, 0x1d5573, 0x7b3b70, 0x2b747c, 0x4f5e68]),
        TerminalTheme(id: "flexoki-light", name: "Flexoki Light", background: 0xfffcf0, foreground: 0x100f0f, cursor: 0x100f0f, accent: 6,
                      ansi: [0x100f0f, 0xaf3029, 0x66800b, 0xad8301, 0x205ea6, 0xa02f6f, 0x24837b, 0x6f6e69,
                             0xb7b5ac, 0xd14d41, 0x879a39, 0xd0a215, 0x4385be, 0xce5d97, 0x3aa99f, 0xcecdc3]),
        TerminalTheme(id: "gruvbox-material-light", name: "Gruvbox Material Light", background: 0xfbf1c7, foreground: 0x654735, cursor: 0x654735, accent: 3,
                      ansi: [0xfbf1c7, 0xc14a4a, 0x6c782e, 0xb47109, 0x45707a, 0x945e80, 0x4c7a5d, 0x654735,
                             0xa89984, 0xc14a4a, 0x6c782e, 0xb47109, 0x45707a, 0x945e80, 0x4c7a5d, 0x4f3829]),
        TerminalTheme(id: "catppuccin-latte", name: "Catppuccin Latte", background: 0xeff1f5, foreground: 0x4c4f69, cursor: 0xdc8a78, accent: 4,
                      ansi: [0x5c5f77, 0xd20f39, 0x40a02b, 0xdf8e1d, 0x1e66f5, 0xea76cb, 0x179299, 0xacb0be,
                             0x6c6f85, 0xde293e, 0x49af3d, 0xeea02d, 0x456eff, 0xfe85d8, 0x2d9fa8, 0xbcc0cc]),
    ]

    public static let standardDark = builtIn.first { $0.id == "rashid-dark" }!
    public static let standardLight = builtIn.first { $0.id == "rashid-light" }!
}
