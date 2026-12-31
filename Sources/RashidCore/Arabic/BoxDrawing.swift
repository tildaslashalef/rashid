import CoreGraphics

/// Lines and blocks drawn as shapes, so that they meet between cells
/// whatever the font and the row height.
enum BoxDrawing {
    /// U+2500 to U+257F: two bits each for the left, right, up and down
    /// arm. 1 is light, 2 heavy, 3 double.
    private static let arms: [UInt8] = [
        5, 10, 80, 160, 5, 10, 80, 160, 5, 10, 80, 160, 68, 72, 132, 136, 
        65, 66, 129, 130, 20, 24, 36, 40, 17, 18, 33, 34, 84, 88, 100, 148, 
        164, 104, 152, 168, 81, 82, 97, 145, 161, 98, 146, 162, 69, 70, 73, 74, 
        133, 134, 137, 138, 21, 22, 25, 26, 37, 38, 41, 42, 85, 86, 89, 90, 
        101, 149, 165, 102, 105, 150, 153, 106, 154, 166, 169, 170, 5, 10, 80, 160, 
        15, 240, 76, 196, 204, 67, 193, 195, 28, 52, 60, 19, 49, 51, 92, 244, 
        252, 83, 241, 243, 79, 197, 207, 31, 53, 63, 95, 245, 255, 68, 65, 17, 
        20, 0, 0, 0, 1, 16, 4, 64, 2, 32, 8, 128, 9, 144, 6, 96
    ]

    static func covers(_ scalar: UInt32) -> Bool {
        if (0x2500...0x257F).contains(scalar) { return arms[Int(scalar) - 0x2500] != 0 }
        return (0x2580...0x259F).contains(scalar)
    }

    static func draw(_ scalar: UInt32, in cell: CGRect, pixel: CGFloat, color: CGColor, context: CGContext) {
        context.setFillColor(color)
        if scalar >= 0x2580 {
            drawBlock(scalar, in: cell, color: color, context: context)
        } else if (0x256D...0x2570).contains(scalar) {
            drawArc(scalar, in: cell, pixel: pixel, color: color, context: context)
        } else {
            drawArms(arms[Int(scalar) - 0x2500], in: cell, pixel: pixel, context: context)
        }
    }

    private static func thickness(_ cell: CGRect, pixel: CGFloat) -> CGFloat {
        max(pixel, (cell.width / 8 / pixel).rounded() * pixel)
    }

    private static func drawArms(_ arms: UInt8, in cell: CGRect, pixel: CGFloat, context: CGContext) {
        let light = thickness(cell, pixel: pixel)
        func snap(_ value: CGFloat) -> CGFloat { (value / pixel).rounded() * pixel }
        let x = snap(cell.midX - light / 2), y = snap(cell.midY - light / 2)
        let weights = (left: arms & 3, right: arms >> 2 & 3, up: arms >> 4 & 3, down: arms >> 6 & 3)
        func horizontal(_ weight: UInt8, from start: CGFloat, to end: CGFloat) {
            switch weight {
            case 1: context.fill(CGRect(x: start, y: y, width: end - start, height: light))
            case 2: context.fill(CGRect(x: start, y: y - light / 2, width: end - start, height: light * 2))
            case 3:
                context.fill(CGRect(x: start, y: y - light, width: end - start, height: light))
                context.fill(CGRect(x: start, y: y + light, width: end - start, height: light))
            default: break
            }
        }
        func vertical(_ weight: UInt8, from start: CGFloat, to end: CGFloat) {
            switch weight {
            case 1: context.fill(CGRect(x: x, y: start, width: light, height: end - start))
            case 2: context.fill(CGRect(x: x - light / 2, y: start, width: light * 2, height: end - start))
            case 3:
                context.fill(CGRect(x: x - light, y: start, width: light, height: end - start))
                context.fill(CGRect(x: x + light, y: start, width: light, height: end - start))
            default: break
            }
        }
        horizontal(weights.left, from: cell.minX, to: x + light)
        horizontal(weights.right, from: x, to: cell.maxX)
        vertical(weights.up, from: cell.minY, to: y + light)
        vertical(weights.down, from: y, to: cell.maxY)
    }

    private static func drawArc(_ scalar: UInt32, in cell: CGRect, pixel: CGFloat, color: CGColor, context: CGContext) {
        let light = thickness(cell, pixel: pixel)
        let center = CGPoint(x: ((cell.midX - light / 2) / pixel).rounded() * pixel + light / 2,
                             y: ((cell.midY - light / 2) / pixel).rounded() * pixel + light / 2)
        // Down and right, down and left, up and left, up and right.
        let right = scalar == 0x256D || scalar == 0x2570
        let down = scalar == 0x256D || scalar == 0x256E
        let sideEnd = CGPoint(x: right ? cell.maxX : cell.minX, y: center.y)
        let end = CGPoint(x: center.x, y: down ? cell.maxY : cell.minY)
        context.saveGState()
        context.setStrokeColor(color)
        context.setLineWidth(light)
        context.move(to: sideEnd)
        context.addArc(tangent1End: center, tangent2End: end, radius: abs(sideEnd.x - center.x))
        context.addLine(to: end)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawBlock(_ scalar: UInt32, in cell: CGRect, color: CGColor, context: CGContext) {
        let w = cell.width, h = cell.height
        func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            context.fill(CGRect(x: cell.minX + x, y: cell.minY + y, width: width, height: height))
        }
        switch scalar {
        case 0x2580: fill(0, 0, w, h / 2)
        case 0x2581...0x2588:
            let part = h * CGFloat(scalar - 0x2580) / 8
            fill(0, h - part, w, part)
        case 0x2589...0x258F: fill(0, 0, w * CGFloat(0x2590 - scalar) / 8, h)
        case 0x2590: fill(w / 2, 0, w / 2, h)
        case 0x2591...0x2593:
            context.setFillColor(color.copy(alpha: color.alpha * CGFloat(scalar - 0x2590) / 4) ?? color)
            fill(0, 0, w, h)
        case 0x2594: fill(0, 0, w, h / 8)
        case 0x2595: fill(w * 7 / 8, 0, w / 8, h)
        default:
            // Quadrants: upper left, upper right, lower left, lower right.
            let quadrants: [UInt8] = [4, 8, 1, 13, 9, 7, 11, 2, 6, 14]
            let set = quadrants[Int(scalar - 0x2596)]
            if set & 1 != 0 { fill(0, 0, w / 2, h / 2) }
            if set & 2 != 0 { fill(w / 2, 0, w / 2, h / 2) }
            if set & 4 != 0 { fill(0, h / 2, w / 2, h / 2) }
            if set & 8 != 0 { fill(w / 2, h / 2, w / 2, h / 2) }
        }
    }
}
