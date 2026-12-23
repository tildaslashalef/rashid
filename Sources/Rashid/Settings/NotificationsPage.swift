import AppKit
import RashidCore
import SwiftUI

struct NotificationsPage: View {
    @Bindable private var settings = Settings.shared
    @State private var isAllowed = true

    var body: some View {
        Form {
            Section {
                Toggle("Mark the tab", isOn: $settings.marksTabs)
                Toggle(isOn: $settings.showsNotifications) {
                    Text("Show a notification")
                    if settings.showsNotifications, !isAllowed { Text("macOS doesn't allow it for Rashid").foregroundStyle(.red) }
                }
                if settings.showsNotifications, !isAllowed {
                    Button("Open System Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
                    }
                }
                Toggle("Play a sound", isOn: $settings.playsSounds).disabled(!settings.showsNotifications)
                Toggle("Badge the Dock icon", isOn: $settings.badgesDock)
            } header: {
                Text("When a program needs you, fails or finishes")
            } footer: {
                Text("Works with any program that reports its status, its progress or a notification to the terminal. Nothing is sent for a pane you are looking at.")
            }
            Section("Marks") {
                legend(.needsYou, "Needs you", "It waits for an answer, or rang the bell")
                legend(.failed, "Failed", "It stopped with an error")
                legend(.working, "Working", "It is busy, with how far it is when it says so")
                legend(.done, "Finished", "The result is there")
            }
            Section("Commands") {
                Picker("Tell me when a command took longer than", selection: $settings.longCommand) {
                    Text("10 seconds").tag(10)
                    Text("30 seconds").tag(30)
                    Text("1 minute").tag(60)
                    Text("5 minutes").tag(300)
                    Divider()
                    Text("Never").tag(0)
                }
                Toggle("The bell makes a sound", isOn: $settings.soundsBell)
            }
        }
        .task { isAllowed = await Notifier.shared.checkPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { isAllowed = await Notifier.shared.checkPermission() }
        }
    }

    private func legend(_ activity: Activity, _ title: String, _ caption: String) -> some View {
        HStack(spacing: 10) {
            ActivityMark(activity: activity, percent: activity == .working ? 65 : nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
