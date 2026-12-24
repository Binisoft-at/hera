#if os(iOS)
import Foundation
import WatchConnectivity
import BinisoftKit
import HeraCore

/// Sends the newest snapshot to the watch and takes its answers. The watch calculates and stores nothing itself.
@MainActor
final class WatchLink {
    var onAction: ((WatchAction) -> Void)?
    private let delegate = Delegate()
    private var last: HeraSnapshot?

    func start() {
        guard WCSession.isSupported() else { return }
        delegate.onAction = { [weak self] action in self?.receive(action) }
        delegate.onReady = { [weak self] in self?.deliver(toComplication: true) }
        WCSession.default.delegate = delegate
        WCSession.default.activate()
    }

    func send(_ snapshot: HeraSnapshot) {
        let before = last
        last = snapshot
        guard !snapshot.looksLike(before) else { return }
        deliver(toComplication: !snapshot.forWidgets.looksLike(before?.forWidgets))
    }

    /// `news`: how much the faces of the watch would change.
    func send(_ snapshot: HeraSnapshot, news: HeraSnapshot.News) { send(snapshot) }

    /// A `NightFile`, so the watch can calculate the coming night by itself.
    func send(night data: Data, madeAt: Date) {}
    func wantsNight(now: Date) -> Bool { false }

    /// The health data were deleted here: the watch has to forget them too, also when it is out of reach right now.
    func erase() {
        guard WCSession.isSupported(), last != nil else { return }
        last = nil
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        // Numbers that are still on their way must not arrive afterwards.
        session.outstandingUserInfoTransfers.forEach { $0.cancel() }
        let message = HeraSnapshot.eraseMessage(at: Date())
        do {
            try session.updateApplicationContext(message)
            if session.isReachable { session.sendMessage(message, replyHandler: nil) }
        } catch {
            AppLog.warning("The watch wasn't told to delete its numbers: \(error.localizedDescription)", category: "watch")
        }
    }

    private func deliver(toComplication: Bool) {
        guard WCSession.isSupported(), let last else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do {
            // The newest state replaces an older one that hasn't arrived yet.
            try session.updateApplicationContext(last.message)
            if session.isReachable { session.sendMessage(last.message, replyHandler: nil) }
            // A complication may be updated in the background a limited number of times a day.
            if toComplication, session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 5 { session.transferCurrentComplicationUserInfo(last.message) }
        } catch {
            AppLog.notice("The watch didn't get the newest numbers: \(error.localizedDescription)", category: "watch")
        }
    }

    private func receive(_ action: WatchAction) {
        switch action {
        case .refresh:
            // What is known comes at once; newer numbers follow by themselves.
            deliver(toComplication: false)
            onAction?(action)
        case .mindful: onAction?(action)
        case .answer, .mark:
            onAction?(action)
            // The watch already shows its tap. When the iPhone knew better, the watch has to hear that too.
            last?.updatedAt = Date()
            deliver(toComplication: false)
        }
    }

    /// WatchConnectivity calls on its own queue.
    private final class Delegate: NSObject, WCSessionDelegate, @unchecked Sendable {
        var onAction: (@MainActor (WatchAction) -> Void)?
        var onReady: (@MainActor () -> Void)?

        private func take(_ message: [String: Any]) {
            guard let action = WatchAction(message: message), let onAction else { return }
            Task { @MainActor in onAction(action) }
        }

        private func ready() {
            guard let onReady else { return }
            Task { @MainActor in onReady() }
        }

        func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
            if activationState == .activated { ready() }
        }

        func sessionDidBecomeInactive(_ session: WCSession) {}
        // Another watch was paired: start again for it.
        func sessionDidDeactivate(_ session: WCSession) { session.activate() }
        func sessionWatchStateDidChange(_ session: WCSession) { ready() }
        func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { take(message) }
        func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { take(userInfo) }
    }
}
#endif
