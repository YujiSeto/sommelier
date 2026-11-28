import AppKit
import UserNotifications

/// System notifications are best-effort: ad-hoc signed apps may not be allowed
/// to post them, and the in-app banner is always the source of truth.
enum UpdateNotifier {
    static func post(title: String, body: String) {
        DispatchQueue.main.async {
            NSApp.dockTile.badgeLabel = "1"
        }

        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "sommelier-update-\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            center.add(request, withCompletionHandler: nil)
        }
    }

    static func clearBadge() {
        DispatchQueue.main.async {
            NSApp.dockTile.badgeLabel = nil
        }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
