import SwiftUI
import WatchKit
import BinisoftKit
import HeraCore

/// Hera on the wrist: today's scores, one tap for the journal, breathing with taps on the wrist, today's plan.
/// The watch calculates nothing and stores no history; everything comes from the iPhone.
@main
struct HeraWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @State private var model = WatchModel.shared

    init() { AppLog.bootstrap(appName: AppInfo.name) }

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environment(model)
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
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            Task { @MainActor in
                await WatchModel.shared.finishTransfers()
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}
