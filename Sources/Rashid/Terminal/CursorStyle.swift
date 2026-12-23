import CoreGraphics
import RashidCore

/// How the cursor looks.
struct CursorStyle: Equatable {
    enum Blink: String, CaseIterable {
        case off, slow, normal, fast
        var title: String { rawValue.capitalized }
        /// How long it is shown, and then hidden.
        var interval: Double? { switch self { case .off: nil; case .slow: 0.8; case .normal: 0.53; case .fast: 0.3 } }
    }

    var shape = CursorShape.block
    var blink = Blink.off
    /// Of a bar or an underline, in points.
    var thickness: CGFloat = 2
    var isRounded = true
    /// Programs can't ask for another shape.
    var isForced = false

    /// Draws the cursor over a cell. A bar is on the side the next letter
    /// goes in at: the right one in Arabic.
    func draw(_ shape: CursorShape, in cell: CGRect, isRightToLeft: Bool, isEmpty: Bool, painter: RowPainter, context: CGContext) {
        let color = painter.palette.cursor
        let body = cell.insetBy(dx: 0, dy: 2)
        func fill(_ rect: CGRect, opacity: Double = 1) {
            let radius = isRounded ? min(1.5, rect.width / 2, rect.height / 2) : 0
            context.setFillColor(painter.color(color, opacity: opacity))
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        switch isForced && shape != .hollow ? self.shape : shape {
        case .bar: fill(CGRect(x: isRightToLeft ? cell.maxX - thickness : cell.minX, y: body.minY, width: thickness, height: body.height))
        case .underline: fill(CGRect(x: cell.minX, y: cell.maxY - 1 - thickness, width: cell.width, height: thickness))
        case .block: fill(body, opacity: isEmpty ? 1 : 0.45)
        case .hollow:
            let radius = isRounded ? 1.5 : 0
            context.setStrokeColor(painter.color(painter.palette.foreground, opacity: 0.6))
            context.setLineWidth(1)
            context.addPath(CGPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.strokePath()
        }
    }
}

extension CursorShape {
    var title: String { rawValue.capitalized }
}

/// What the Option key does.
enum OptionKey: String, CaseIterable {
    case automatic, alt, characters

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .alt: "Sends Alt"
        case .characters: "Types special characters"
        }
    }
}
