import AppKit
import CursorBeaconCore
import UserNotifications

enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func lightChanged(from old: Light, to new: Light, snapshot: BeaconSnapshot) {
        if new == .needsYou, old != .needsYou, SettingsStore.notifyOnRed {
            notify(
                title: "需要你介入",
                body: snapshot.plan?.currentTodo ?? snapshot.plan?.name ?? "Cursor 在等你"
            )
        }
        if new == .done, old != .done, SettingsStore.soundOnGreen {
            NSSound(named: "Glass")?.play()
        }
    }

    private static func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(
            identifier: "cursor-beacon-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
