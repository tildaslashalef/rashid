import Foundation

/// Keeps text readable when a program's colours were chosen for another
/// background, such as a shell theme made for a dark one.
final class Contrast {
    private let minimum: Double
    private let target: RGB
    /// Programs can use any of 16 million colours.
    private var known = BoundedCache<UInt64, RGB>(limit: 4096)

    init(minimum: Double, towards target: RGB) { (self.minimum, self.target) = (minimum, target) }

    /// The colour itself when it can be read, else as little of the way
    /// towards black, white or the usual text colour as makes it so.
    func readable(_ color: RGB, on background: RGB) -> RGB {
        // The same colour as its background is hidden on purpose.
        guard minimum > 1, color != background else { return color }
        let key = UInt64(color.r) << 40 | UInt64(color.g) << 32 | UInt64(color.b) << 24 | UInt64(background.r) << 16 | UInt64(background.g) << 8 | UInt64(background.b)
        if let found = known[key] { return found }
        var result = color
        if Self.ratio(color, background) < minimum {
            let ends = [target, RGB(0, 0, 0), RGB(255, 255, 255)]
            let end = ends.first { Self.ratio($0, background) >= minimum } ?? target
            for step in 1...20 {
                result = Self.mix(color, end, Double(step) / 20)
                if Self.ratio(result, background) >= minimum { break }
            }
        }
        known[key] = result
        return result
    }

    private static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        func part(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8((Double(x) + (Double(y) - Double(x)) * t).rounded()) }
        return RGB(part(a.r, b.r), part(a.g, b.g), part(a.b, b.b))
    }

    /// WCAG's contrast ratio, from 1 to 21.
    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        func light(_ color: RGB) -> Double {
            func part(_ value: UInt8) -> Double {
                let x = Double(value) / 255
                return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(color.r) + 0.7152 * part(color.g) + 0.0722 * part(color.b)
        }
        let one = light(a), two = light(b)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }
}
