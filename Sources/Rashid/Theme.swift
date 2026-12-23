import AppKit
import RashidCore
import SwiftUI

/// A colour by lightness, chroma and hue, so that every theme is built on the
/// same even steps.
struct OKLCH: Equatable {
    var l, c, h: Double
    var alpha = 1.0

    init(_ l: Double, _ c: Double, _ h: Double, _ alpha: Double = 1) { (self.l, self.c, self.h, self.alpha) = (l, c, h, alpha) }

    private var components: (r: Double, g: Double, b: Double) {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        let long = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let medium = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let short = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        func gamma(_ x: Double) -> Double {
            let x = min(max(x, 0), 1)
            return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        }
        return (gamma(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short),
                gamma(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short),
                gamma(-0.0041960863 * long - 0.7034186147 * medium + 1.7076147010 * short))
    }

    init(_ color: RGB) {
        func linear(_ value: UInt8) -> Double { let x = Double(value) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = linear(color.r), g = linear(color.g), b = linear(color.b)
        let long = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let medium = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let short = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let x = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
        let y = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
        let angle = atan2(y, x) * 180 / .pi
        self.init(0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short, hypot(x, y), angle < 0 ? angle + 360 : angle)
    }

    func lighter(_ step: Double, _ alpha: Double = 1) -> OKLCH { OKLCH(min(max(l + step, 0), 1), c, h, alpha) }

    var color: Color { let c = components; return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: alpha) }
    var rgb: RGB { let c = components; return RGB(UInt8((c.r * 255).rounded()), UInt8((c.g * 255).rounded()), UInt8((c.b * 255).rounded())) }
}

/// The colours of the window and of the terminal in it. The window's are made
/// from the terminal's, so that both belong together in any theme.
struct Theme: Equatable {
    let terminal: TerminalTheme
    let isDark: Bool
    /// "Increase contrast" is on in the Mac's settings.
    let isStrong: Bool
    /// The background of the terminal, and what the window's glass is tinted with.
    private let ground, frame: OKLCH
    private let ink, soft, strong, bad, good, caution: RGB

    /// The chosen theme for a light or a dark screen.
    static func chosen(isDark: Bool) -> Theme { Theme(Settings.shared.theme(isDark: isDark)) }

    init(_ terminal: TerminalTheme, isStrong: Bool = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast) {
        self.terminal = terminal
        self.isStrong = isStrong
        let least = isStrong ? 7 : 4.5
        isDark = terminal.isDark
        ground = OKLCH(terminal.background)
        let own = terminal.isDark ? TerminalTheme.standardDark : .standardLight
        var frame = Settings.shared.tintsWindow ? ground : OKLCH(own.background)
        // A strong colour is too much around the whole window.
        frame.c = min(frame.c + (terminal.isDark ? 0 : 0.003), 0.035)
        self.frame = frame
        ink = terminal.foreground
        // Read on the window as well as on a pane.
        let behind = frame.lighter(terminal.isDark ? 0.055 : -0.077).rgb
        func mixed(_ a: RGB, _ b: RGB, _ share: Double) -> RGB {
            func part(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8((Double(x) + (Double(y) - Double(x)) * share).rounded()) }
            return RGB(part(a.r, b.r), part(a.g, b.g), part(a.b, b.b))
        }
        soft = mixed(terminal.foreground, terminal.background, isStrong ? 0.08 : 0.24).readable(on: behind, atLeast: least, towards: terminal.foreground)
        strong = terminal.ansi[terminal.accent].readable(on: behind, atLeast: least, towards: terminal.foreground)
        bad = terminal.ansi[1].readable(on: behind, atLeast: least, towards: terminal.foreground)
        good = terminal.ansi[2].readable(on: behind, atLeast: least, towards: terminal.foreground)
        caution = terminal.ansi[3].readable(on: behind, atLeast: least, towards: terminal.foreground)
    }

    private func pick(_ light: OKLCH, _ dark: OKLCH) -> Color { (isDark ? dark : light).color }

    /// The tint of the window's glass, of a pane on it, and of a floating
    /// panel. Clear goes from 0, tinted, to 1.
    func window(clear: Double) -> Color { pick(frame.lighter(-0.077, 0.93 - 0.43 * clear), frame.lighter(0.055, 0.95 - 0.43 * clear)) }
    func pane(clear: Double) -> Color { pick(ground.lighter(0, 0.95 - 0.27 * clear), ground.lighter(0, 0.95 - 0.31 * clear)) }
    func panel(clear: Double) -> Color { pick(ground.lighter(-0.007, 0.96 - 0.20 * clear), ground.lighter(0.085, 0.96 - 0.22 * clear)) }
    var solidWindow: Color { pick(frame.lighter(-0.077), frame.lighter(0.055)) }
    var solidPane: Color { ground.color }
    var solidPanel: Color { pick(ground.lighter(-0.017), ground.lighter(0.065)) }

    var rimBright: Color { pick(OKLCH(1, 0, 0, 0.95), OKLCH(1, 0, 0, 0.26)) }
    var rimFaint: Color { pick(OKLCH(1, 0, 0, 0.25), OKLCH(1, 0, 0, 0.05)) }
    var edge: Color { isStrong ? text.opacity(0.6) : pick(OKLCH(0.25, 0.03, 235, 0.14), OKLCH(0, 0, 0, 0.45)) }
    var selected: Color { pick(OKLCH(1, 0, 0, 0.62), OKLCH(1, 0, 0, 0.13)) }
    var hover: Color { pick(OKLCH(0.25, 0.02, 225, 0.07), OKLCH(1, 0, 0, 0.08)) }
    var press: Color { pick(OKLCH(0.25, 0.02, 225, 0.12), OKLCH(1, 0, 0, 0.14)) }
    var line: Color { isStrong ? text.opacity(0.6) : pick(OKLCH(0.25, 0.02, 225, 0.14), OKLCH(1, 0, 0, 0.12)) }
    var text: Color { Color(ink) }
    var muted: Color { Color(soft) }
    var accent: Color { Color(strong) }
    var onAccent: Color {
        let dark = RGB(0x0E1114), light = RGB(0xFFFFFF)
        return Color(strong.contrast(with: dark) > strong.contrast(with: light) ? dark : light)
    }
    var mark: Color { accent.opacity(isDark ? 0.15 : 0.13) }
    var red: Color { Color(bad) }
    var green: Color { Color(good) }
    var yellow: Color { Color(caution) }

    /// What the terminal draws with, by the theme and the settings.
    var palette: Palette {
        let settings = Settings.shared
        var palette = Palette(foreground: terminal.foreground, background: terminal.background, cursor: terminal.cursor,
                              selection: strong, selectionOpacity: isDark ? 0.30 : 0.24, ansi: terminal.ansi,
                              minimumContrast: !settings.keepsTextReadable ? 1 : isStrong ? 7 : 3)
        palette.usesOnlyItsColors = settings.usesOnlyThemeColors
        palette.mixesAllColors = settings.mixesAllColors
        palette.boldIsBright = settings.boldIsBright
        palette.isDisplayP3 = settings.isDisplayP3
        palette.hasThickStrokes = settings.hasThickStrokes
        return palette
    }
}

extension Color {
    init(_ rgb: RGB) { self.init(.sRGB, red: Double(rgb.r) / 255, green: Double(rgb.g) / 255, blue: Double(rgb.b) / 255) }
}

extension EnvironmentValues {
    @Entry var theme = Theme(.standardDark)
}
