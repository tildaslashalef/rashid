import AppKit
import RashidCore
import SwiftUI

struct TerminalPage: View {
    @Bindable private var settings = Settings.shared

    var body: some View {
        Form {
            typography
            arabic
            Section {
                PageRow(page: .cursor, caption: "\(settings.cursor.shape.title), \(settings.cursor.blink == .off ? "steady" : "blinking")")
                PageRow(page: .colors, caption: "Contrast, Display P3 and bold text")
            }
            Section("Keyboard") {
                Picker(selection: $settings.optionKey) { ForEach(OptionKey.allCases, id: \.self) { Text($0.title) } } label: {
                    Text("Option key")
                    Text("Automatic sends Alt on a US keyboard and types characters on others")
                }
                Toggle(isOn: $settings.remembersKeyboard) {
                    Text("Each pane remembers its keyboard")
                    Text("Arabic in one pane and English in another, without switching")
                }
                Toggle(isOn: $settings.securesPasswords) {
                    Text("Protect passwords you type")
                    Text("No other app can read the keyboard at a password prompt")
                }
            }
            Section("Commands") {
                Toggle(isOn: $settings.marksCommands) {
                    Text("Mark commands in zsh")
                    Text("Keeps each command and its output together, as fish does by itself. Your own files stay as they are. For panes opened from now on")
                }
            }
            Section("History") {
                Picker(selection: $settings.scrollback) {
                    ForEach([1_000, 10_000, 50_000, 100_000, 1_000_000], id: \.self) { Text($0.formatted(.number.locale(Locale(identifier: "en")))) }
                } label: {
                    Text("Lines kept above the screen")
                    Text("For panes opened from now on. Quiet panes keep their history packed, in little memory")
                }
            }
        }
    }

    // MARK: Fonts

    private var typography: some View {
        Section("Typography") {
            FontRow(title: "Terminal font", systemName: "SF Mono", families: FontLibrary.fixedFamilies, sample: "let x = 0;", family: $settings.fontFamily, style: $settings.fontStyle)
            HStack(alignment: .top, spacing: 14) {
                StylePicker(family: settings.fontFamily, style: $settings.fontStyle)
                Divider()
                NumberField(title: "Size", value: $settings.fontSize, range: Settings.fontSizes, step: 0.5, unit: "pt")
                Divider()
                NumberField(title: "Line height", value: percent($settings.lineHeight), range: 110...220, step: 5, unit: "%")
            }
            FontRow(title: "Arabic font", systemName: "SF Arabic", families: FontLibrary.arabicFamilies, sample: "أبجد هوز", family: $settings.arabicFamily, style: $settings.arabicStyle)
            HStack(alignment: .top, spacing: 14) {
                StylePicker(family: settings.arabicFamily, style: $settings.arabicStyle)
                Divider()
                NumberField(title: "Size next to Latin text", value: percent($settings.arabicScale), range: 90...160, step: 2, unit: "%")
            }
            Sample(rows: Sample.typography)
            Toggle("Thicker strokes", isOn: $settings.hasThickStrokes)
            Toggle(isOn: $settings.joinsSymbols) {
                Text("Ligatures")
                Text("Draws symbols such as => and != as one sign, in fonts that have them")
            }
        }
    }

    /// A share, shown as a whole percentage.
    private func percent(_ value: Binding<Double>) -> Binding<Double> {
        Binding(get: { (value.wrappedValue * 100).rounded() }, set: { value.wrappedValue = $0 / 100 })
    }

    // MARK: Arabic

    private var arabic: some View {
        Section("Arabic text") {
            Picker(selection: $settings.direction) { ForEach(TextDirection.allCases, id: \.self) { Text($0.title) } } label: {
                Text("Text direction")
                Text("Automatic goes by the first letter of a line. Any pane can override this from its header")
            }
            Picker(selection: $settings.arabicStart) { ForEach(ArabicStart.allCases, id: \.self) { Text($0.title) } } label: {
                Text("Arabic lines start at")
                Text("In Automatic. Commands, tables and boxes stay at the left")
            }
            .disabled(settings.direction != .automatic)
            Toggle(isOn: $settings.arrowsFollowScreen) {
                Text("Left and Right follow the screen")
                Text("The cursor moves the way the arrow points, also inside Arabic")
            }
        }
    }
}

struct ColorsPage: View {
    @Bindable private var settings = Settings.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.keepsTextReadable) {
                    Text("Improve text contrast")
                    Text("Darkens or lightens text that is too close to its background")
                }
                Toggle("Use Display P3 colors", isOn: $settings.isDisplayP3)
                Toggle(isOn: $settings.usesOnlyThemeColors) {
                    Text("Use only the theme's colors")
                    Text("Text in any other color takes the nearest one")
                }
                Toggle(isOn: $settings.mixesAllColors) {
                    Text("Mix all 256 colors from the theme")
                    Text("Programs that pick a color by its number then match the theme")
                }
                Toggle("Bold text uses bright colors", isOn: $settings.boldIsBright)
            }
        }
    }
}

struct CursorPage: View {
    @Bindable private var settings = Settings.shared

    var body: some View {
        Form {
            Section {
                Sample(rows: Sample.cursor, cursorRow: 0)
                Picker(selection: $settings.cursor.shape) {
                    Label("Block", systemImage: "rectangle.portrait.fill").tag(CursorShape.block)
                    Label("Bar", systemImage: "character.cursor.ibeam").tag(CursorShape.bar)
                    Label("Underline", systemImage: "underline").tag(CursorShape.underline)
                } label: {
                    Text("Cursor shape")
                    Text("A bar sits on the right side of Arabic letters")
                }
                .pickerStyle(.segmented)
                .labelStyle(.titleAndIcon)
                Picker("Blink speed", selection: $settings.cursor.blink) { ForEach(CursorStyle.Blink.allCases, id: \.self) { Text($0.title) } }
                LabeledContent("Thickness") {
                    Slider(value: $settings.cursor.thickness, in: 1...5, step: 1).labelsHidden().frame(width: 160)
                    Text("\(Int(settings.cursor.thickness)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
                }
                .disabled(settings.cursor.shape == .block)
                Toggle("Rounded corners", isOn: $settings.cursor.isRounded)
                Toggle(isOn: $settings.cursor.isForced) {
                    Text("Keep this shape")
                    Text("Programs can't change it")
                }
            }
        }
    }
}

// MARK: Controls

private struct FontRow: View {
    var title: String
    var systemName: String
    var families: @MainActor () -> [String]
    var sample: String
    @Binding var family: String
    @Binding var style: String
    @State private var isChoosing = false

    var body: some View {
        LabeledContent(title) {
            Text(family.isEmpty ? systemName : family)
                .font(family.isEmpty ? .system(size: 13, design: systemName == "SF Mono" ? .monospaced : .default) : .custom(family, size: 13))
                .lineLimit(1)
                .foregroundStyle(.primary)
            Button("Choose…") { isChoosing = true }
                .accessibilityLabel("Choose \(title)")
                .popover(isPresented: $isChoosing, arrowEdge: .bottom) {
                    FontList(systemName: systemName, families: families, sample: sample, chosen: family) { new in
                        family = new
                        // The same style in the new family, when it has it.
                        if !FontLibrary.hasStyle(style, in: new) {
                            let styles = FontLibrary.styles(of: new)
                            style = styles.first { ["Regular", "Roman", "Book", "Plain"].contains($0) } ?? styles.first ?? "Regular"
                        }
                        isChoosing = false
                    }
                }
        }
    }
}

private struct FontList: View {
    var systemName: String
    var families: @MainActor () -> [String]
    var sample: String
    var chosen: String
    var choose: (String) -> Void
    @State private var query = ""
    @State private var all: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search fonts", text: $query).textFieldStyle(.roundedBorder).padding(10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(([""] + all).filter { query.isEmpty || name($0).localizedStandardContains(query) }, id: \.self) { row($0) }
                }
                .padding(6)
            }
        }
        .frame(width: 340, height: 320)
        .onAppear { all = families() }
    }

    private func name(_ family: String) -> String { family.isEmpty ? systemName : family }

    private func row(_ family: String) -> some View {
        Button { choose(family) } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).opacity(family == chosen ? 1 : 0)
                Text(name(family)).lineLimit(1)
                if FontLibrary.isBundled(family) { Text("Comes with Rashid").font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 12)
                Text(sample)
                    .font(family.isEmpty ? .system(size: 13, design: systemName == "SF Mono" ? .monospaced : .default) : .custom(family, size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(family == chosen ? .isSelected : [])
    }
}

private struct StylePicker: View {
    var family: String
    @Binding var style: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Style").font(.callout).foregroundStyle(.secondary)
            Picker("Style", selection: $style) { ForEach(FontLibrary.styles(of: family), id: \.self) { Text($0) } }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NumberField: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                TextField(title, value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }), format: .number.precision(.fractionLength(0...1)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 52)
                Stepper(title, value: $value, in: range, step: step).labelsHidden()
                Text(unit).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }
}

/// Lines of text, drawn as a terminal draws them with the settings now.
private struct Sample: View {
    struct Piece {
        var text: String
        /// One of the 16 colours.
        var color: Int?
        var isBold = false
    }

    var rows: [[Piece]]
    var cursorRow: Int?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale

    static let typography: [[Piece]] = [
        [Piece(text: "~/foobar", color: 4), Piece(text: " main ", color: 5), Piece(text: "$ swift build && swift test")],
        [Piece(text: "Cart.swift:4: "), Piece(text: "warning: ", color: 3), Piece(text: "'total()' is deprecated")],
        [Piece(text: "القاهرة Cairo مدينة لا تنام على ضفاف النيل")],
        [Piece(text: "العَرَبِيَّةُ لُغَةٌ جَمِيلَةٌ", color: 2, isBold: true)],
    ]
    static let cursor: [[Piece]] = [[Piece(text: "$ ", color: 4), Piece(text: "echo مرحبا")]]

    var body: some View {
        let settings = Settings.shared
        let theme = Theme.chosen(isDark: scheme == .dark)
        let palette = theme.palette
        let fonts = Fonts(settings.font, backingScale: scale)
        let style = settings.cursor
        Canvas { context, area in
            let columns = Int((area.width - 24) / fonts.cell.width)
            guard columns > 1 else { return }
            let painter = RowPainter(fonts: fonts, palette: palette)
            let lines = rows.map { row($0, columns: columns, palette: palette) }
            let cursor = cursorRow.map { Cursor(row: $0, column: min(lines[$0].textEnd, columns - 1)) }
            let screen = Screen(columns: columns, rows: lines, selections: lines.map { _ in nil }, cursor: cursor)
            let orders = LineOrder.order(screen, direction: settings.direction, arabicAtRight: settings.arabicStart == .right)
            context.withCGContext { cg in
                cg.translateBy(x: 12, y: 0)
                for (index, line) in lines.enumerated() {
                    let shape = RowShape(row: line, order: orders[index], fonts: fonts)
                    let top = 10 + CGFloat(index) * fonts.cell.height
                    painter.drawBackground(line, shape: shape, top: top, selection: nil, in: cg)
                    if let cursor, cursor.row == index {
                        let edge = shape.edges[cursor.column]
                        style.draw(style.shape, in: CGRect(x: edge.lowerBound, y: top, width: min(edge.upperBound - edge.lowerBound, fonts.cell.width), height: fonts.cell.height),
                                   isRightToLeft: orders[index].isRightToLeft(cursor.column), isEmpty: true, painter: painter, context: cg)
                    }
                    painter.drawText(line, shape: shape, top: top, in: cg)
                }
            }
        }
        .frame(height: CGFloat(rows.count) * fonts.cell.height + 20)
        .background(theme.solidPane, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityLabel(rows.map { $0.map(\.text).joined() }.joined(separator: "\n"))
    }

    private func row(_ pieces: [Piece], columns: Int, palette: Palette) -> ScreenRow {
        var cells: [Cell] = []
        for piece in pieces {
            cells += ScreenRow(piece.text, columns: 0).cells.map { cell in
                var cell = cell
                cell.foreground = piece.color.map { palette.ansi[$0] }
                if piece.isBold { cell.style.insert(.bold) }
                return cell
            }
        }
        cells = Array(cells.prefix(columns))
        cells += Array(repeating: Cell(), count: columns - cells.count)
        return ScreenRow(cells: cells)
    }
}
