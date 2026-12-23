import AppKit
import RashidCore
import SwiftUI
import UniformTypeIdentifiers

struct ThemesPage: View {
    @Bindable private var settings = Settings.shared
    @Bindable private var navigation = SettingsWindow.navigation
    @Environment(\.colorScheme) private var scheme
    @State private var isImporting = false
    @State private var problem: String?

    var body: some View {
        Form {
            themes(isDark: scheme == .dark)
            themes(isDark: scheme != .dark)
            Section {
                Toggle(isOn: $settings.tintsWindow) {
                    Text("Tint the window with the theme")
                    Text("The window's glass takes the theme's background color")
                }
                LabeledContent {
                    Button("Edit…") { SettingsWindow.navigation.editedTheme = settings.theme(isDark: scheme == .dark).toEdit }
                } label: {
                    Text("Edit the theme in use")
                    Text("One that came with Rashid stays as it is: you change a copy")
                }
                LabeledContent {
                    Button("Import…") { isImporting = true }
                } label: {
                    Text("Import a theme")
                    if let problem { Text(problem).foregroundStyle(.red) } else { Text("A Ghostty theme file, or the colors exported from iTerm") }
                }
            }
        }
        .sheet(item: $navigation.editedTheme) { theme in
            ThemeEditor(theme: theme) { new in
                if let index = settings.ownThemes.firstIndex(where: { $0.id == new.id }) { settings.ownThemes[index] = new } else { settings.ownThemes.append(new) }
                settings.use(new)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.item]) { result in
            do { try bringIn(try result.get()) } catch { problem = error.localizedDescription }
        }
    }

    private func themes(isDark: Bool) -> some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                ForEach(settings.themes(isDark: isDark)) { theme in
                    PictureChoice(title: theme.name, isOn: settings.theme(isDark: isDark).id == theme.id) { settings.use(theme) } picture: { ThemeCard(theme: theme) }
                        .contextMenu {
                            Button(settings.ownThemes.contains(theme) ? "Edit Theme…" : "Edit a Copy…") { navigation.editedTheme = theme.toEdit }
                            if settings.ownThemes.contains(theme) { Button("Delete Theme", role: .destructive) { settings.ownThemes.removeAll { $0.id == theme.id } } }
                        }
                }
            }
            .padding(.vertical, 8)
        } header: {
            HStack(spacing: 6) {
                Text(isDark ? "Dark" : "Light")
                if (scheme == .dark) == isDark { Text("In use").foregroundStyle(.secondary).fontWeight(.regular) }
            }
        }
    }

    private func bringIn(_ file: URL) throws {
        let isOpen = file.startAccessingSecurityScopedResource()
        defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
        // No theme is this big; don't read a disk image into memory.
        if let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 1 << 20 { throw ThemeFile.Problem.unreadable }
        let known = ["itermcolors", "conf", "ghostty", "txt", "theme"].contains(file.pathExtension.lowercased())
        let theme = try ThemeFile.read(Data(contentsOf: file), name: known ? file.deletingPathExtension().lastPathComponent : file.lastPathComponent)
        settings.ownThemes.removeAll { $0.name == theme.name }
        settings.ownThemes.append(theme)
        settings.use(theme)
        problem = nil
    }
}

/// A theme's text, cursor and colours.
private struct ThemeCard: View {
    var theme: TerminalTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Text("Aa").font(.system(size: 17, design: .monospaced))
                Text("أبجد").font(.system(size: 17))
                RoundedRectangle(cornerRadius: 1.5).fill(Color(theme.cursor)).frame(width: 7, height: 16)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(theme.foreground))
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 4) { ForEach(1..<7) { Circle().fill(Color(theme.ansi[$0])).frame(width: 13, height: 13) } }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 74)
        .background(Color(theme.background))
    }
}
