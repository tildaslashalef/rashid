import AppKit
import RashidCore
import ServiceManagement
import SwiftUI

struct GeneralPage: View {
    @Bindable private var settings = Settings.shared
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle(isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin)) {
                    Text("Open Rashid at login")
                    if let problem { Text(problem) }
                }
                .disabled(AppData.isDevelopment)
            }
            Section("Closing") {
                Toggle("Ask before closing a running program", isOn: $settings.asksBeforeClosing)
            }
            Section("New tabs and splits") {
                Picker("New tabs and splits open in", selection: $settings.splitFolder) { ForEach(SplitFolder.allCases, id: \.self) { Text($0.title) } }
            }
        }
    }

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
            Section("Window") {
                Slider(value: $settings.transparency, in: 0...1) { Text("Window glass") } minimumValueLabel: { Text("Tinted") } maximumValueLabel: { Text("Clear") }
            }
            Section("Panes") {
                LabeledContent("Strength of inactive panes") {
                    Slider(value: $settings.inactiveStrength, in: 0.7...1).labelsHidden().frame(width: 180)
                    Amount(text: "\(Int((settings.inactiveStrength * 100).rounded()))%")
                }
            }
        }
    }
}

private struct Amount: View {
    var text: String
    var body: some View { Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing) }
}

struct ThemesPage: View {
    private let settings = Settings.shared

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) { ForEach(Appearance.allCases, id: \.self) { choice($0) } }.padding(.vertical, 8)
            }
        }
    }

    private func choice(_ appearance: Appearance) -> some View {
        let isOn = settings.appearance == appearance
        return Button { settings.appearance = appearance } label: {
            VStack(spacing: 7) {
                HStack(spacing: 0) {
                    if appearance != .dark { thumbnail(.light) }
                    if appearance != .light { thumbnail(.dark) }
                }
                .padding(.init(top: 12, leading: 12, bottom: 0, trailing: 12))
                .frame(height: 84)
                .background(LinearGradient(colors: [OKLCH(0.72, 0.07, 215).color, OKLCH(0.66, 0.09, 50).color], startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(.rect(cornerRadius: 10))
                .overlay { if isOn { RoundedRectangle(cornerRadius: 12.5).strokeBorder(Color.accentColor, lineWidth: 2.5).padding(-4) } }
                Text(appearance.title).fontWeight(isOn ? .semibold : .regular).foregroundStyle(isOn ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func thumbnail(_ theme: Theme) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6).fill(theme.solidWindow)
            .overlay(alignment: .bottom) { UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(theme.solidPane).padding(.init(top: 9, leading: 3, bottom: 0, trailing: 3)) }
    }
}

struct ShortcutsPage: View {
    private let recorder = ShortcutRecorder.shared

    var body: some View {
        Form {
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
