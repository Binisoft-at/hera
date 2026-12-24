import SwiftUI
import WatchKit
import BinisoftKit
import HeraCore

/// Hera on the wrist: today's scores, one tap for the journal, breathing with taps on the wrist, today's plan.
/// The watch reads and calculates the night itself (`NightWatch`); everything older comes from the iPhone.
@main
struct HeraWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @State private var model = WatchModel.shared

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        HeraRegion.follow()
    }

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environment(model)
                .environment(\.buddyPresence, model.presence)
                .tint(Palette.accent)
        }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        MainActor.assumeIsolated { WatchModel.shared.start() }
    }

    func applicationDidBecomeActive() {
        MainActor.assumeIsolated { WatchModel.shared.becameActive() }
        Task { await NightWatch.shared.look(.opened) }
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            // Whoever doesn't answer in time gets fewer moments.
            task.expirationHandler = { Task { @MainActor in NightWatch.shared.stop() } }
            Task { @MainActor in
                if let picture = task as? WKSnapshotRefreshBackgroundTask {
                    // The picture in the app switcher is wrong after midnight.
                    WatchModel.shared.followToday()
                    picture.setTaskCompleted(restoredDefaultState: false, estimatedSnapshotExpiration: WatchModel.shared.today.end(), userInfo: nil)
                } else if task is WKApplicationRefreshBackgroundTask {
                    await NightWatch.shared.look(.refresh)
                    task.setTaskCompletedWithSnapshot(false)
                } else {
                    await WatchModel.shared.finishTransfers()
                    task.setTaskCompletedWithSnapshot(false)
                }
            }
        }
    }
}
