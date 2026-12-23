import AppKit
import RashidCore
import UserNotifications

/// Tells the user what happened in a pane they aren't looking at.
final class Notifier: NSObject {
    static let shared = Notifier()

    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    func start() {
        guard !Development.isScripted else { return }
        center?.delegate = self
    }

    func checkPermission() async -> Bool {
        guard let center else { return true }
        return await center.notificationSettings().authorizationStatus != .denied
    }

    func tell(_ alert: ActivityTracker.Alert, from pane: Pane) {
        let settings = Settings.shared
        guard settings.showsNotifications, !Development.isScripted, let center else { return }
        let content = UNMutableNotificationContent()
        let program = alert.title.isEmpty ? pane.title : alert.title
        content.title = switch alert.activity {
        case .needsYou: "\(program) needs you"
        case .failed: "\(program) failed"
        case .done, .working: "\(program) finished"
        }
        // Where it came from, so that a program can't pass for another.
        content.subtitle = pane.workspace?.tab(of: pane)?.title ?? ""
        content.body = alert.message
        content.sound = settings.playsSounds ? .default : nil
        content.userInfo = ["pane": pane.id.uuidString]
        // One per pane: a new one takes the place of the last.
        let request = UNNotificationRequest(identifier: pane.id.uuidString, content: content, trigger: nil)
        Task {
            // Asked for the first time there is something to say.
            guard (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true else { return }
            try? await center.add(request)
        }
    }

    func forget(_ pane: Pane) {
        guard !Development.isScripted else { return }
        center?.removeDeliveredNotifications(withIdentifiers: [pane.id.uuidString])
    }

    /// The Dock icon counts the panes with something new.
    func updateBadge() {
        guard let app = NSApp.delegate as? AppDelegate else { return }
        let count = Settings.shared.badgesDock ? app.windows.flatMap(\.workspace.tabs).flatMap(\.panes.values).filter { ($0.activity ?? .working) != .working }.count : 0
        let label = count == 0 ? nil : "\(count)"
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = (response.notification.request.content.userInfo["pane"] as? String).flatMap(UUID.init) else { return }
        await MainActor.run { (NSApp.delegate as? AppDelegate)?.reveal(id) }
    }
}
