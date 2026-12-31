import AppKit
import RashidCore
import ServiceManagement
import SwiftUI

struct GeneralPage: View {
    @Bindable private var settings = Settings.shared
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?
    @State private var hasCommand = ShellCommand.isInstalled
    @State private var commandProblem: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle(isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin)) {
                    Text("Open Rashid at login")
                    if let problem { Text(problem) }
                }
                .disabled(AppData.isDevelopment)
                Toggle(isOn: $settings.reopensWindows) {
                    Text("Reopen windows, tabs and splits")
                    Text("In the folders they were in. Programs start again")
                }
                Toggle(isOn: $settings.keepsScreens) {
                    Text("Bring back what was on screen")
                    Text("With its history. It is kept encrypted on this Mac for up to two weeks, and never while you type a password")
                }
                .disabled(!settings.reopensWindows)
            }
            Section("Quick terminal") {
                Toggle(isOn: Binding(get: { Action.quickTerminal.shortcut != nil }, set: { Action.quickTerminal.setShortcut($0 ? QuickTerminal.usualShortcut : nil) })) {
                    Text("Open a terminal over any app")
                    if let shortcut = Action.quickTerminal.shortcut {
                        Text(QuickTerminal.shared.isRefused ? "Another app has \(shortcut.label). Choose other keys in Shortcuts" : "\(shortcut.label) drops it down and puts it away. Choose other keys in Shortcuts")
                    } else {
                        Text("It drops down from the top of the screen and goes when you leave it")
                    }
                }
            }
            Section("Closing") {
                Toggle("Ask before closing a running program", isOn: $settings.asksBeforeClosing)
            }
            Section("New tabs and splits") {
                Picker("New tabs and splits open in", selection: $settings.splitFolder) { ForEach(SplitFolder.allCases, id: \.self) { Text($0.title) } }
            }
            Section("In the shell") {
                Toggle(isOn: Binding(get: { hasCommand }, set: setCommand)) {
                    Text("The rashid command")
                    Text(commandProblem ?? "\(ShellCommand.place) opens folders here from any terminal: rashid ~/project")
                }
                .disabled(AppData.isDevelopment)
            }
            Section("Your settings") {
                LabeledContent {
                    if settings.hasFile {
                        Button("Edit") { NSWorkspace.shared.open(AppData.settingsFile) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppData.settingsFile]) }
                    } else {
                        Button("Create File") { settings.createFile() }
                    }
                } label: {
                    Text("Settings as a text file")
                    if let problem = settings.fileProblem { Text(problem).foregroundStyle(.red) } else if settings.hasFile, !Action.shortcutProblems.isEmpty {
                        Text("Some shortcuts in \(path) can't be used. Shortcuts says why").foregroundStyle(.red)
                    } else {
                        Text(settings.hasFile ? "\(path). What you change here is written into it, and what you change in it shows here" : "Makes \(path), for your dotfiles. The file then has your settings")
                    }
                }
            }
        }
    }

    private func setCommand(_ on: Bool) {
        do {
            if on { try ShellCommand.install() } else { try ShellCommand.remove() }
            commandProblem = nil
        } catch { commandProblem = error.localizedDescription }
        hasCommand = ShellCommand.isInstalled
    }

    private var path: String { (AppData.settingsFile.path as NSString).abbreviatingWithTildeInPath }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch { problem = error.localizedDescription }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct InterfacePage: View {
    @Bindable private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Appearance") {
                HStack(spacing: 14) { ForEach(Appearance.allCases, id: \.self) { choice($0) } }.padding(.vertical, 8)
                Slider(value: $settings.transparency, in: 0...1) { Text("Window glass") } minimumValueLabel: { Text("Tinted") } maximumValueLabel: { Text("Clear") }
            }
            Section("Panes") {
                LabeledContent("Pane spacing") {
                    HStack(spacing: 10) { ForEach(PaneStyle.allCases, id: \.self) { spacing($0) } }
                }
                Picker("Pane headers", selection: $settings.paneHeaders) { ForEach(PaneHeaders.allCases, id: \.self) { Text($0.title) } }
                LabeledContent("Strength of inactive panes") {
                    Slider(value: $settings.inactiveStrength, in: 0.7...1).labelsHidden().frame(width: 180)
                    Amount(text: "\(Int((settings.inactiveStrength * 100).rounded()))%")
                }
            }
        }
    }

    private func choice(_ appearance: Appearance) -> some View {
        PictureChoice(title: appearance.title, isOn: settings.appearance == appearance) { settings.appearance = appearance } picture: {
            HStack(spacing: 0) {
                if appearance != .dark { WindowPicture(theme: .chosen(isDark: false)) }
                if appearance != .light { WindowPicture(theme: .chosen(isDark: true)) }
            }
            .padding(.init(top: 12, leading: 12, bottom: 0, trailing: 12))
            .frame(height: 84)
            .background(LinearGradient(colors: [OKLCH(0.72, 0.07, 215).color, OKLCH(0.66, 0.09, 50).color], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    private func spacing(_ style: PaneStyle) -> some View {
        let gap: CGFloat = style == .compact ? 1 : 3.5
        return PictureChoice(title: style.title, isOn: settings.paneStyle == style) { settings.paneStyle = style } picture: {
            HStack(spacing: gap) {
                RoundedRectangle(cornerRadius: 3).fill(.background)
                VStack(spacing: gap) {
                    RoundedRectangle(cornerRadius: 3).fill(.background)
                    RoundedRectangle(cornerRadius: 3).fill(.background)
                }
            }
            .padding(max(2, gap))
            .frame(width: 92, height: 54)
            .background(.secondary.opacity(0.45))
        }
    }
}

/// A picture to choose by, with its name under it.
struct PictureChoice<Picture: View>: View {
    var title: String
    var isOn: Bool
    var choose: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 7) {
                picture
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                    .overlay { if isOn { RoundedRectangle(cornerRadius: 12.5).strokeBorder(Color.accentColor, lineWidth: 2.5).padding(-4) } }
                Text(title).lineLimit(1).fontWeight(isOn ? .semibold : .regular).foregroundStyle(isOn ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct WindowPicture: View {
    var theme: Theme

    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6).fill(theme.solidWindow)
            .overlay(alignment: .bottom) { UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(theme.solidPane).padding(.init(top: 9, leading: 3, bottom: 0, trailing: 3)) }
    }
}

private struct Amount: View {
    var text: String
    var body: some View { Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing) }
}

struct ShortcutsPage: View {
    private let recorder = ShortcutRecorder.shared

    var body: some View {
        let problems = Settings.shared.hasFile ? Action.shortcutProblems : []
        Form {
            if !problems.isEmpty {
                Section("In your settings file") { ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) } }
            }
            Section {} footer: {
                Text(recorder.note?.text ?? "Click a shortcut, then press the new keys. Delete removes it.")
                    .foregroundStyle(recorder.note?.isBad == true ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            }
            ForEach(Action.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(Action.allCases.filter { $0.group == group }) { action in
                        LabeledContent(action.title) {
                            if action.isChanged { Button("Reset") { recorder.reset(action) }.buttonStyle(.link) }
                            Button { recorder.begin(action) } label: { key(action) }.buttonStyle(.plain)
                                .accessibilityLabel("\(action.title), \(action.shortcut?.label ?? "no shortcut")")
                        }
                    }
                    if group == .tabs { LabeledContent("Go to Tab 1 to 9") { Text("⌘1–9").foregroundStyle(.secondary) } }
                }
            }
        }
        .onDisappear { recorder.cancel(); recorder.clear() }
    }

    private func key(_ action: Action) -> some View {
        let isRecording = recorder.action == action
        return Text(isRecording ? "Press keys" : action.shortcut?.label ?? "None")
            .tracking(isRecording || action.shortcut == nil ? 0 : 0.7)
            .foregroundStyle(isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 7)
            .frame(minWidth: 44, minHeight: 22)
            .background(isRecording ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.6)), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
    }
}
