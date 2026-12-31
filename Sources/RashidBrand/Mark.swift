import CoreGraphics
import SwiftUI

/// The mark: ر, the first letter of رشيد, with a terminal's cursor where the
/// next letter goes, at its left. Drawn here, not taken from a font.
///
/// Coordinates are on a canvas of 1024 by 1024, y growing downwards.
public enum Mark {
    public static let canvas: CGFloat = 1024

    /// The letter: a short stem cut at the angle of a reed pen, and a tail
    /// that thins as it sweeps under the cursor.
    public static let letter: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 596, y: 452))
        path.addLine(to: CGPoint(x: 716, y: 372))
        path.addCurve(to: CGPoint(x: 756, y: 548), control1: CGPoint(x: 742, y: 424), control2: CGPoint(x: 756, y: 484))
        path.addCurve(to: CGPoint(x: 306, y: 792), control1: CGPoint(x: 756, y: 716), control2: CGPoint(x: 560, y: 806))
        path.addCurve(to: CGPoint(x: 304, y: 768), control1: CGPoint(x: 294, y: 791), control2: CGPoint(x: 292, y: 772))
        path.addCurve(to: CGPoint(x: 628, y: 566), control1: CGPoint(x: 500, y: 726), control2: CGPoint(x: 628, y: 664))
        path.addCurve(to: CGPoint(x: 596, y: 452), control1: CGPoint(x: 628, y: 524), control2: CGPoint(x: 616, y: 486))
        path.closeSubpath()
        return path
    }()

    public static let cursor = CGPath(roundedRect: CGRect(x: 366, y: 252, width: 148, height: 330), cornerWidth: 20, cornerHeight: 20, transform: nil)

    /// Where the letter and the cursor are, together.
    public static let bounds = letter.boundingBoxOfPath.union(cursor.boundingBoxOfPath)

    /// A broken slab, after the stone found at Rashid: its top corners and
    /// its lower right one are gone.
    static let slab: CGPath = {
        let points: [(CGFloat, CGFloat)] = [
            (226, 330), (250, 262), (318, 214), (352, 186), (640, 178), (668, 214), (724, 236), (752, 300), (804, 340),
            (816, 700), (790, 752), (762, 770), (738, 830), (690, 846), (232, 850), (214, 832),
        ]
        let path = CGMutablePath()
        path.move(to: midpoint(points[0], points[1]))
        for index in 1...points.count {
            let corner = points[index % points.count], next = points[(index + 1) % points.count]
            path.addArc(tangent1End: CGPoint(x: corner.0, y: corner.1), tangent2End: midpoint(corner, next), radius: 14)
        }
        path.closeSubpath()
        return path
    }()

    private static func midpoint(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> CGPoint { CGPoint(x: (a.0 + b.0) / 2, y: (a.1 + b.1) / 2) }

    /// The icon's body on its canvas, as macOS shapes icons.
    static let body = Path(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerRadius: 186, style: .continuous).cgPath

    public enum Look: String, CaseIterable, Sendable { case dark, light, tinted, mono }

    static func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }

    /// The accent of the app's dark and light themes.
    public static let teal = color(111, 212, 225)
    public static let deepTeal = color(0, 98, 115)
    public static let ink = color(24, 30, 35)
    public static let chalk = color(238, 243, 244)

    /// Draws the app icon into a square. Small ones leave the slab out and
    /// fill more of the canvas.
    public static func drawIcon(in context: CGContext, size: CGFloat, look: Look = .dark, small: Bool = false) {
        context.saveGState()
        // CoreGraphics counts upwards.
        context.translateBy(x: 0, y: size)
        context.scaleBy(x: size / canvas, y: -size / canvas)

        let colors: (top: CGColor, bottom: CGColor, slab: CGColor, letter: CGColor, cursor: CGColor) = switch look {
        case .dark: (color(37, 52, 60), color(13, 20, 25), color(255, 255, 255, 0.055), chalk, teal)
        case .light: (color(250, 252, 252), color(214, 224, 227), color(20, 50, 60, 0.07), ink, color(0, 122, 141))
        case .tinted: (color(48, 48, 50), color(20, 20, 22), color(255, 255, 255, 0.06), color(255, 255, 255), color(255, 255, 255, 0.55))
        case .mono: (color(255, 255, 255), color(255, 255, 255), color(0, 0, 0, 0), color(0, 0, 0), color(0, 0, 0))
        }

        if !small, look != .mono {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -10 * size / canvas), blur: 22 * size / canvas, color: color(0, 0, 0, 0.32))
            context.addPath(body)
            context.setFillColor(colors.bottom)
            context.fillPath()
            context.restoreGState()
        }
        context.saveGState()
        context.addPath(body)
        context.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [colors.top, colors.bottom] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
        if !small {
            context.addPath(slab)
            context.setFillColor(colors.slab)
            context.fillPath()
            // Light on the slab's upper edge.
            context.addPath(slab)
            context.clip()
            context.translateBy(x: 0, y: 3)
            context.addPath(slab)
            context.setStrokeColor(look == .light ? color(255, 255, 255, 0.8) : color(255, 255, 255, 0.16))
            context.setLineWidth(6)
            context.strokePath()
        }
        context.restoreGState()

        if !small, look != .mono {
            // The rim of glass that macOS icons have.
            context.saveGState()
            context.addPath(body)
            context.clip()
            context.addPath(body)
            context.setStrokeColor(color(255, 255, 255, look == .light ? 0.9 : 0.18))
            context.setLineWidth(6)
            context.strokePath()
            context.restoreGState()
        }

        let scale: CGFloat = small ? 1.2 : 0.92
        context.translateBy(x: 512, y: 512)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.midX, y: -bounds.midY)
        draw(in: context, letter: colors.letter, cursor: colors.cursor)
        context.restoreGState()
    }

    /// The letter and the cursor alone, in canvas coordinates.
    static func draw(in context: CGContext, letter color: CGColor, cursor cursorColor: CGColor) {
        context.addPath(cursor)
        context.setFillColor(cursorColor)
        context.fillPath()
        context.addPath(letter)
        context.setFillColor(color)
        context.fillPath()
    }

    /// The mark alone, filling a square with no background.
    public static func drawGlyph(in context: CGContext, size: CGFloat, letter: CGColor, cursor: CGColor, inset: CGFloat = 0) {
        context.saveGState()
        let scale = (size - inset * 2) / max(bounds.width, bounds.height)
        context.translateBy(x: size / 2, y: size / 2)
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -bounds.midX, y: -bounds.midY)
        draw(in: context, letter: letter, cursor: cursor)
        context.restoreGState()
    }

    // MARK: SVG

    public static func svg(letter: String, cursor: String) -> String {
        let box = bounds.insetBy(dx: -24, dy: -24)
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="\(Int(box.minX)) \(Int(box.minY)) \(Int(box.width.rounded(.up))) \(Int(box.height.rounded(.up)))" role="img" aria-label="Rashid">
          <path fill="\(cursor)" d="\(commands(Self.cursor))"/>
          <path fill="\(letter)" d="\(commands(Self.letter))"/>
        </svg>

        """
    }

    private static func commands(_ path: CGPath) -> String {
        var out: [String] = []
        nonisolated func number(_ value: CGFloat) -> String { String(format: "%g", (value * 10).rounded() / 10) }
        path.applyWithBlock { element in
            let e = element.pointee
            func points(_ count: Int) -> String { (0..<count).map { "\(number(e.points[$0].x)) \(number(e.points[$0].y))" }.joined(separator: " ") }
            switch e.type {
            case .moveToPoint: out.append("M" + points(1))
            case .addLineToPoint: out.append("L" + points(1))
            case .addQuadCurveToPoint: out.append("Q" + points(2))
            case .addCurveToPoint: out.append("C" + points(3))
            case .closeSubpath: out.append("Z")
            @unknown default: break
            }
        }
        return out.joined()
    }
}
