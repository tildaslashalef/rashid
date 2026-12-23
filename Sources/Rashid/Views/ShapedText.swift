import RashidCore
import SwiftUI

/// A stretch of a line, drawn by what draws the terminal: the same letters
/// with their marks in the same places.
struct ShapedText: View {
    var text: String
    var isRightToLeft: Bool
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var scale

    private static var font: FontChoice {
        var font = Settings.shared.font
        font.size = 12
        font.lineHeight = 1.7
        return font
    }

    var body: some View {
        let fonts = Fonts(Self.font, backingScale: scale), palette = theme.palette
        let row = ScreenRow(text, columns: 0)
        let screen = Screen(columns: row.cells.count, rows: [row], selections: [nil])
        let order = LineOrder.order(screen, direction: isRightToLeft ? .rightToLeft : .leftToRight, arabicAtRight: false)[0]
        let shape = RowShape(row: row, order: order, fonts: fonts)
        let left = shape.edges.map(\.lowerBound).min() ?? 0, right = shape.edges.map(\.upperBound).max() ?? 0
        Canvas { context, _ in
            context.withCGContext { cg in
                cg.translateBy(x: -left, y: 0)
                RowPainter(fonts: fonts, palette: palette).drawText(row, shape: shape, top: 0, in: cg)
            }
        }
        .frame(width: max(1, right - left), height: fonts.cell.height)
        .accessibilityLabel(text)
    }
}
