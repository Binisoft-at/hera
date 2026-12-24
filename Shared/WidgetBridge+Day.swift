import Foundation
import BinisoftKitCore
import HeraCore

extension WidgetBridge {
    private static let sharesDaysKey = "hera.apps.sharesDays"

    /// The switch on the page of the apps: whether George and Nina may read Hera's day scores. On until somebody switches it off. Like the
    /// file it belongs to this device.
    static var sharesDays: Bool {
        get { UserDefaults.standard.object(forKey: sharesDaysKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: sharesDaysKey)
            if !newValue { eraseDays() }
        }
    }

    /// The last days for George and Nina, in Hera's own folder: `Hera/sisters/scores.json`. Only the app on the iPhone calls this, and never
    /// with the days of the demo.
    static func publishDay(_ days: [HeraScoresFile.Day]) {
        #if os(iOS)
        guard let group = folder?.deletingLastPathComponent() else { return }
        guard sharesDays else { return eraseDays() }
        do {
            if try SisterScoresOut.write(days, appVersion: AppVersion.main.marketing, in: group, protect: protect) { tell() }
        } catch {
            AppLog.warning("The day scores for the other apps weren't written: \(error.localizedDescription)", category: "apps")
        }
        #endif
    }

    /// With the switch and with "Delete health data".
    static func eraseDays() {
        guard let group = folder?.deletingLastPathComponent(), SisterScoresOut.remove(in: group) else { return }
        tell()
    }

    /// George and Nina listen while they are open.
    private static func tell() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(HeraScores.changedNotification as CFString), nil, nil, true)
    }
}
