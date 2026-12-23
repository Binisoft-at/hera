import Foundation
import UserNotifications

/// Without it the system shows nothing when a message is due while Hera is open, and a tap on one only opens the app.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private static let shared = NotificationDelegate()

    /// How the ids of the messages about the night begin.
    static let morning = "morning."
    /// The person tapped on a message about the night.
    @MainActor static var onMorning: (() -> Void)?

    /// Has to happen before the app has finished launching. The system doesn't keep its delegate, so Hera does.
    static func install() { UNUserNotificationCenter.current().delegate = shared }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let isMorning = response.notification.request.identifier.hasPrefix(Self.morning)
        DispatchQueue.main.async {
            if isMorning { MainActor.assumeIsolated { Self.onMorning?() } }
            completionHandler()
        }
    }
}
