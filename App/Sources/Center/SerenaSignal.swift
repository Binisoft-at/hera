#if os(iOS)
import Foundation
import HeraCore

/// Serena's sign that her file is new. It only has a name, and it only arrives while Hera is running.
enum SerenaSignal {
    static let arrived = Notification.Name("hera.serena.arrived")

    static func start() {
        // A C function can't hold on to anything, so it only passes the sign on.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            NotificationCenter.default.post(name: SerenaSignal.arrived, object: nil)
        }, SerenaFile.changedNotification as CFString, nil, .deliverImmediately)
    }
}
#endif
