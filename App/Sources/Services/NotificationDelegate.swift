import Foundation
import UserNotifications

/// Without it the system shows nothing when a reminder is due while Hera is open.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private static let shared = NotificationDelegate()

    /// Has to happen before the app has finished launching. The system doesn't keep its delegate, so Hera does.
    static func install() { UNUserNotificationCenter.current().delegate = shared }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
