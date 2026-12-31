import AppKit
import RashidCore
import SwiftUI

/// Changes the colours of a theme of the user's own.
struct ThemeEditor: View {
    @State var theme: TerminalTheme
    var save: (TerminalTheme) -> Void
    @Environment(\.dismiss) private var dismiss

    private static let names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $theme.name)
                    preview
                }
                Section {
                    color("Background", $theme.background)
                    color("Text", $theme.foreground, caption: contrast)
                    color("Cursor", $theme.cursor)
                    Picker("Highlights in the window", selection: $theme.accent) { ForEach(1..<7, id: \.self) { Text(Self.names[$0]) } }
                }
                Section("The 16 colors programs use") {
                    Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                        GridRow {
                            Text("")
                            ForEach(Self.names, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).fixedSize() }
                        }
                        row("Usual", from: 0)
                        row("Bright", from: 8)
                    }
                    .padding(.vertical, 4)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(theme); dismiss() }.keyboardShortcut(.defaultAction).disabled(theme.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(14)
        }
        .frame(width: 560, height: 600)
    }

    /// Tashkeel is the first thing that is lost.
    private var contrast: String? {
        let ratio = theme.foreground.contrast(with: theme.background)
        return ratio >= 7 ? nil : ratio >= 4.5 ? "Small marks can be hard to see on this background" : "Hard to read on this background"
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                Text("~/foobar ").foregroundStyle(Color(theme.ansi[4]))
                Text("main ").foregroundStyle(Color(theme.ansi[5]))
                Text("$ swift test ")
                Rectangle().fill(Color(theme.cursor)).frame(width: 8, height: 16)
            }
            HStack(spacing: 0) {
                Text("ok ").foregroundStyle(Color(theme.ansi[2]))
                Text("warning ").foregroundStyle(Color(theme.ansi[3]))
                Text("error ").foregroundStyle(Color(theme.ansi[1]))
                Text("12 KB ").foregroundStyle(Color(theme.ansi[8]))
                Text("link").foregroundStyle(Color(theme.ansi[6]))
            }
            Text("العَرَبِيَّةُ لُغَةٌ جَمِيلَةٌ").font(.system(size: 16))
        }
        .font(.system(size: 13, design: .monospaced))
        .foregroundStyle(Color(theme.foreground))
        .environment(\.layoutDirection, .leftToRight)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(theme.background), in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    private func row(_ title: String, from first: Int) -> some View {
        GridRow {
            Text(title).font(.caption).foregroundStyle(.secondary).fixedSize()
            ForEach(0..<8, id: \.self) { index in
                ColorPicker("\(title) \(Self.names[index])", selection: Self.color($theme.ansi[first + index]), supportsOpacity: false).labelsHidden()
            }
        }
    }

    private func color(_ title: String, _ value: Binding<RGB>, caption: String? = nil) -> some View {
        ColorPicker(selection: Self.color(value), supportsOpacity: false) {
            Text(title)
            if let caption { Text(caption) }
        }
    }

    private static func color(_ value: Binding<RGB>) -> Binding<Color> {
        Binding(get: { Color(value.wrappedValue) }, set: { new in
            guard let color = NSColor(new).usingColorSpace(.sRGB) else { return }
            func byte(_ part: CGFloat) -> UInt8 { UInt8((min(max(part, 0), 1) * 255).rounded()) }
            value.wrappedValue = RGB(byte(color.redComponent), byte(color.greenComponent), byte(color.blueComponent))
        })
    }
}

extension TerminalTheme {
    /// The user's own to change: itself when it is one, or a copy.
    var toEdit: TerminalTheme {
        if Settings.shared.ownThemes.contains(where: { $0.id == id }) { return self }
        var copy = self
        copy.id = "own-" + UUID().uuidString
        copy.name = "My \(name)"
        return copy
    }
}
