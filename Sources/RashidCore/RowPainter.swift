import CoreText
import Foundation

/// The colours a terminal is drawn in.
public struct Palette: Equatable, Sendable {
    public var foreground: RGB
    /// What programs are told the background is. The pane draws it.
    public var background: RGB
    public var cursor: RGB
    public var selection: RGB
    public var selectionOpacity: Double
    /// The 16 ANSI colours.
    public var ansi: [RGB]
    /// Text with less contrast than this against what is behind it is drawn
    /// darker or lighter. 1 leaves every colour as the program set it.
    public var minimumContrast: Double
    /// Text in other colours takes the nearest of the theme's.
    public var usesOnlyItsColors = false
    /// Bold text in one of the first eight colours takes the bright one.
    public var boldIsBright = false
    /// Colours are read as Display P3, which makes them more vivid.
    public var isDisplayP3 = false
    /// The other 240 colours are mixed from these too, instead of the ones
    /// every terminal has.
    public var mixesAllColors = false
    /// Text is drawn with slightly heavier strokes.
    public var hasThickStrokes = false

    public init(foreground: RGB, background: RGB, cursor: RGB, selection: RGB, selectionOpacity: Double, ansi: [RGB], minimumContrast: Double = 1) {
        self.foreground = foreground
        self.background = background
        self.cursor = cursor
        self.selection = selection
        self.selectionOpacity = selectionOpacity
        self.ansi = ansi
        self.minimumContrast = minimumContrast
    }
}

extension Palette {
    func nearest(to color: RGB) -> RGB {
        func distance(_ other: RGB) -> Int {
            let r = Int(color.r) - Int(other.r), g = Int(color.g) - Int(other.g), b = Int(color.b) - Int(other.b)
            return 2 * r * r + 4 * g * g + 3 * b * b
        }
        return (ansi + [foreground]).min { distance($0) < distance($1) } ?? color
    }
}

/// Draws one row into a context whose y grows downwards.
public struct RowPainter {
    let fonts: Fonts
    public let palette: Palette
    private let space: CGColorSpace
    private let contrast: Contrast

    public init(fonts: Fonts, palette: Palette) {
        self.fonts = fonts
        self.palette = palette
        space = CGColorSpace(name: palette.isDisplayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB)!
        contrast = Contrast(minimum: palette.minimumContrast, towards: palette.foreground)
    }

    public func color(_ rgb: RGB, opacity: Double = 1) -> CGColor {
        CGColor(colorSpace: space, components: [CGFloat(rgb.r) / 255, CGFloat(rgb.g) / 255, CGFloat(rgb.b) / 255, opacity])!
    }

    /// What is behind the text: colours that programs set, and the selection.
    public func drawBackground(_ row: ScreenRow, shape: RowShape, top: CGFloat, selection: ClosedRange<Int>?, in context: CGContext) {
        drawFills(row, shape: shape, top: top, in: context)
        if var selection {
            // Up to the end of the text: the rest of the row can be on the
            // other side of it.
            selection = selection.lowerBound...min(selection.upperBound, max(selection.lowerBound, row.textEnd - 1))
            context.setFillColor(color(palette.selection, opacity: palette.selectionOpacity))
            for span in shape.spans(selection) {
                context.fill(CGRect(x: span.lowerBound, y: top, width: span.upperBound - span.lowerBound, height: fonts.cell.height))
            }
        }
    }

    public func drawText(_ row: ScreenRow, shape: RowShape, top: CGFloat, in context: CGContext) {
        for column in shape.boxes {
            let edge = shape.edges[column]
            BoxDrawing.draw(row.cells[column].scalar, in: CGRect(x: edge.lowerBound, y: top, width: edge.upperBound - edge.lowerBound, height: fonts.cell.height),
                            pixel: fonts.pixel, color: ink(row.cells[column]), context: context)
        }
        drawGlyphs(row, shape: shape, top: top, in: context)
        drawLines(row, shape: shape, top: top, in: context)
    }

    /// Draws a picture with its first cell at a place.
    public func draw(_ picture: ScreenPicture, at place: CGPoint, in context: CGContext) {
        let image = picture.image.image, source = picture.source
        let isWhole = source == CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let part = isWhole ? image : image.cropping(to: source) else { return }
        let frame = CGRect(x: place.x + picture.frame.minX * fonts.pixel, y: place.y + picture.frame.minY * fonts.pixel,
                           width: picture.frame.width * fonts.pixel, height: picture.frame.height * fonts.pixel)
        context.saveGState()
        context.interpolationQuality = .high
        context.translateBy(x: frame.minX, y: frame.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(part, in: CGRect(origin: .zero, size: frame.size))
        context.restoreGState()
    }

    // MARK: Parts

    private func ink(_ cell: Cell) -> CGColor {
        var rgb = cell.style.contains(.inverse) ? cell.background ?? palette.background : cell.foreground ?? palette.foreground
        if !cell.style.contains(.inverse), let own = cell.foreground {
            if palette.usesOnlyItsColors { rgb = palette.nearest(to: own) }
            if palette.boldIsBright, cell.style.contains(.bold), palette.ansi.count >= 16, let index = palette.ansi.prefix(8).firstIndex(of: rgb) { rgb = palette.ansi[index + 8] }
        }
        // Shapes, and the symbols of prompts, often take the colour of what
        // is beside them on purpose.
        if !BoxDrawing.covers(cell.scalar), !(0xE000...0xF8FF).contains(cell.scalar) { rgb = contrast.readable(rgb, on: fill(cell) ?? palette.background) }
        return color(rgb, opacity: cell.style.contains(.faint) ? 0.62 : 1)
    }

    private func fill(_ cell: Cell) -> RGB? {
        cell.style.contains(.inverse) ? cell.foreground ?? palette.foreground : cell.background
    }

    private func drawFills(_ row: ScreenRow, shape: RowShape, top: CGFloat, in context: CGContext) {
        for (range, column) in shape.leftovers {
            guard let rgb = fill(row.cells[column]) else { continue }
            context.setFillColor(color(rgb))
            context.fill(CGRect(x: range.lowerBound, y: top, width: range.upperBound - range.lowerBound, height: fonts.cell.height))
        }
        var place = 0
        let logical = shape.order.logical
        while place < logical.count {
            guard let rgb = fill(row.cells[logical[place]]) else { place += 1; continue }
            var left = shape.edges[logical[place]].lowerBound, right = shape.edges[logical[place]].upperBound
            place += 1
            while place < logical.count, fill(row.cells[logical[place]]) == rgb {
                left = min(left, shape.edges[logical[place]].lowerBound)
                right = max(right, shape.edges[logical[place]].upperBound)
                place += 1
            }
            context.setFillColor(color(rgb))
            context.fill(CGRect(x: left, y: top, width: right - left, height: fonts.cell.height))
        }
    }

    private func drawGlyphs(_ row: ScreenRow, shape: RowShape, top: CGFloat, in context: CGContext) {
        context.setShouldSmoothFonts(palette.hasThickStrokes)
        // Letters go where their widths put them, not on whole pixels.
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        for run in shape.glyphs {
            context.saveGState()
            // Glyphs are drawn upright, with y growing upwards.
            context.translateBy(x: run.origin, y: top + fonts.baseline)
            context.scaleBy(x: run.stretch, y: -1)
            context.textMatrix = .identity
            context.setFillColor(ink(row.cells[run.column]))
            CTFontDrawGlyphs(run.font, run.glyphs, run.positions, run.glyphs.count, context)
            context.restoreGState()
        }
    }

    private func drawLines(_ row: ScreenRow, shape: RowShape, top: CGFloat, in context: CGContext) {
        let thin = max(fonts.pixel, (fonts.size / 14 / fonts.pixel).rounded() * fonts.pixel)
        for (column, cell) in row.cells.enumerated() where cell.underline != 0 || cell.style.contains(.strikethrough) || cell.style.contains(.overline) {
            let edge = shape.edges[column]
            let width = edge.upperBound - edge.lowerBound
            context.setFillColor(ink(cell))
            func line(_ y: CGFloat) { context.fill(CGRect(x: edge.lowerBound, y: y, width: width, height: thin)) }
            if cell.style.contains(.strikethrough) { line(top + fonts.baseline - fonts.size * 0.28) }
            if cell.style.contains(.overline) { line(top) }
            let under = top + fonts.baseline + fonts.size * 0.16
            switch cell.underline {
            case 0: break
            case 2: line(under); line(under + thin * 2)
            case 3:
                context.setStrokeColor(ink(cell))
                context.setLineWidth(thin)
                context.move(to: CGPoint(x: edge.lowerBound, y: under + thin))
                context.addCurve(to: CGPoint(x: edge.upperBound, y: under + thin),
                                 control1: CGPoint(x: edge.lowerBound + width / 2, y: under - thin * 1.5),
                                 control2: CGPoint(x: edge.lowerBound + width / 2, y: under + thin * 3.5))
                context.strokePath()
            case 4, 5:
                let dash = cell.underline == 4 ? thin * 1.5 : width / 3
                var x = edge.lowerBound
                while x < edge.upperBound {
                    context.fill(CGRect(x: x, y: under, width: min(dash, edge.upperBound - x), height: thin))
                    x += dash * 2
                }
            default: line(under)
            }
        }
    }
}
