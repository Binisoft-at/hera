import Foundation
import Observation
import BinisoftKit
import HeraCore

#if os(iOS)
/// The sign of Maria, George and Nina that their score file is new. It only has a name, and it only arrives while Hera is running.
enum SisterSignal {
    private static let arrived = Notification.Name("hera.sisters.arrived")

    static func start(_ look: @escaping @MainActor () async -> Void) {
        for app in SisterScoreFile.supportedApps {
            // A C function can't hold on to anything, so it only passes the sign on.
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                NotificationCenter.default.post(name: SisterSignal.arrived, object: nil)
            }, SisterScoreFile.changedNotification(app) as CFString, nil, .deliverImmediately)
        }
        NotificationCenter.default.addObserver(forName: arrived, object: nil, queue: .main) { _ in Task { @MainActor in await look() } }
    }
}
#endif

/// What the last look at the score files of Maria, George and Nina found, for the pages of the apps. The scores themselves are in the
/// calculator's books.
@MainActor
@Observable
final class SisterInbox {
    static let shared = SisterInbox()

    private(set) var looks: [SiblingApp: SisterLook] = [:]
    /// One look after the other.
    @ObservationIgnored var reading: Task<Void, Never>?

    var problems: [ExchangeScan.Problem] { SisterScoreFile.supportedApps.compactMap { looks[$0]?.problem } }

    func take(_ look: SisterLook, from app: SiblingApp) {
        if let problem = look.problem, problem != looks[app]?.problem { AppLog.warning("\(problem.app): \(problem.file) – \(problem.reason)", category: "apps") }
        looks[app] = look
    }

    /// With "Delete health data" and with the copies of the other apps.
    func forget() { looks = [:] }
}
