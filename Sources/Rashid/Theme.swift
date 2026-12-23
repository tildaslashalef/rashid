import AppKit
import RashidCore
import SwiftUI

/// A colour by lightness, chroma and hue, so that both themes are built on
/// even steps.
struct OKLCH {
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

    var color: Color { let c = components; return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: alpha) }
    var rgb: RGB { let c = components; return RGB(UInt8((c.r * 255).rounded()), UInt8((c.g * 255).rounded()), UInt8((c.b * 255).rounded())) }
}

/// The colours of the window and of the terminal in it.
struct Theme: Equatable {
    var isDark: Bool

    static let light = Theme(isDark: false)
    static let dark = Theme(isDark: true)

    private func pick(_ light: OKLCH, _ dark: OKLCH) -> Color { (isDark ? dark : light).color }

    /// The tint of the window's glass, of a pane on it, and of a floating
    /// panel. Clear goes from 0, tinted, to 1.
    func window(clear: Double) -> Color { pick(OKLCH(0.915, 0.006, 225, 0.93 - 0.43 * clear), OKLCH(0.205, 0.010, 240, 0.95 - 0.43 * clear)) }
    func pane(clear: Double) -> Color { pick(OKLCH(0.992, 0.002, 225, 0.95 - 0.27 * clear), OKLCH(0.150, 0.012, 245, 0.95 - 0.31 * clear)) }
    func panel(clear: Double) -> Color { pick(OKLCH(0.985, 0.003, 225, 0.96 - 0.20 * clear), OKLCH(0.235, 0.012, 240, 0.96 - 0.22 * clear)) }
    var solidWindow: Color { pick(OKLCH(0.915, 0.006, 225), OKLCH(0.205, 0.010, 240)) }
    var solidPane: Color { pick(OKLCH(0.992, 0.002, 225), OKLCH(0.150, 0.012, 245)) }
    var solidPanel: Color { pick(OKLCH(0.975, 0.003, 225), OKLCH(0.215, 0.011, 240)) }

    var rimBright: Color { pick(OKLCH(1, 0, 0, 0.95), OKLCH(1, 0, 0, 0.26)) }
    var rimFaint: Color { pick(OKLCH(1, 0, 0, 0.25), OKLCH(1, 0, 0, 0.05)) }
    var edge: Color { pick(OKLCH(0.25, 0.03, 235, 0.14), OKLCH(0, 0, 0, 0.45)) }
    var selected: Color { pick(OKLCH(1, 0, 0, 0.62), OKLCH(1, 0, 0, 0.13)) }
    var hover: Color { pick(OKLCH(0.25, 0.02, 225, 0.07), OKLCH(1, 0, 0, 0.08)) }
    var press: Color { pick(OKLCH(0.25, 0.02, 225, 0.12), OKLCH(1, 0, 0, 0.14)) }
    var line: Color { pick(OKLCH(0.25, 0.02, 225, 0.14), OKLCH(1, 0, 0, 0.12)) }
    var text: Color { pick(OKLCH(0.23, 0.014, 235), OKLCH(0.92, 0.006, 225)) }
    var muted: Color { pick(OKLCH(0.41, 0.016, 235), OKLCH(0.76, 0.012, 225)) }
    var accent: Color { pick(OKLCH(0.45, 0.095, 215), OKLCH(0.81, 0.095, 205)) }
    var onAccent: Color { pick(OKLCH(0.99, 0, 0), OKLCH(0.18, 0.02, 225)) }
    var mark: Color { pick(OKLCH(0.50, 0.095, 215, 0.13), OKLCH(0.78, 0.095, 205, 0.15)) }
    var red: Color { pick(OKLCH(0.46, 0.17, 25), OKLCH(0.77, 0.13, 25)) }

    var palette: Palette {
        let colors: [OKLCH] = isDark ? [
            OKLCH(0.34, 0.012, 240), OKLCH(0.77, 0.13, 25), OKLCH(0.81, 0.11, 155), OKLCH(0.84, 0.10, 85),
            OKLCH(0.76, 0.10, 250), OKLCH(0.78, 0.11, 320), OKLCH(0.81, 0.095, 205), OKLCH(0.86, 0.006, 225),
            OKLCH(0.62, 0.012, 235), OKLCH(0.83, 0.12, 25), OKLCH(0.87, 0.11, 155), OKLCH(0.90, 0.10, 90),
            OKLCH(0.83, 0.09, 250), OKLCH(0.84, 0.10, 320), OKLCH(0.88, 0.08, 205), OKLCH(0.97, 0.003, 225),
        ] : [
            OKLCH(0.23, 0.014, 235), OKLCH(0.46, 0.17, 25), OKLCH(0.42, 0.11, 155), OKLCH(0.45, 0.10, 75),
            OKLCH(0.44, 0.13, 255), OKLCH(0.46, 0.15, 320), OKLCH(0.45, 0.095, 215), OKLCH(0.52, 0.010, 235),
            OKLCH(0.48, 0.014, 235), OKLCH(0.52, 0.19, 25), OKLCH(0.48, 0.12, 155), OKLCH(0.51, 0.11, 70),
            OKLCH(0.50, 0.15, 255), OKLCH(0.52, 0.17, 320), OKLCH(0.50, 0.10, 215), OKLCH(0.38, 0.012, 235),
        ]
        let settings = Settings.shared
        var palette = Palette(
            foreground: (isDark ? OKLCH(0.92, 0.006, 225) : OKLCH(0.23, 0.014, 235)).rgb,
            background: (isDark ? OKLCH(0.150, 0.012, 245) : OKLCH(0.992, 0.002, 225)).rgb,
            cursor: (isDark ? OKLCH(0.81, 0.095, 205) : OKLCH(0.45, 0.095, 215)).rgb,
            selection: (isDark ? OKLCH(0.78, 0.095, 205) : OKLCH(0.55, 0.095, 215)).rgb,
            selectionOpacity: isDark ? 0.30 : 0.24,
            ansi: colors.map(\.rgb),
            minimumContrast: settings.keepsTextReadable ? 3 : 1)
        palette.usesOnlyItsColors = settings.usesOnlyThemeColors
        palette.boldIsBright = settings.boldIsBright
        palette.isDisplayP3 = settings.isDisplayP3
        palette.hasThickStrokes = settings.hasThickStrokes
        return palette
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme.dark
}
