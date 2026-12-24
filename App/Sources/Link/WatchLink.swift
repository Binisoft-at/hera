#if os(iOS)
import Foundation
import WatchConnectivity
import BinisoftKit
import HeraCore

/// Sends the watch the newest snapshot and what it needs to calculate a night by itself, and takes its answers and that night.
@MainActor
final class WatchLink {
    var onAction: ((WatchAction) -> Void)?
    /// The night as the watch calculated it.
    var onNight: ((HeraSnapshot) -> Void)?
    /// The watch has nothing it could calculate a night with.
    var onNightNeeded: (() -> Void)?
    private let delegate = Delegate()
    private var last: HeraSnapshot?
    /// What couldn't be said yet, because the session wasn't ready.
    private var waiting = HeraSnapshot.News.nothing
    private var isNightNeeded = false

    /// When the last night was sent, and for which formulas. No health value.
    private static let nightKey = "hera.watch.night"
    /// Files wait here until the watch has them.
    private static let nights = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("night", isDirectory: true)
    /// Of the 50 transfers with priority a day, so many are kept for the morning.
    private static let keptForTheNight = 20

    func start() {
        guard WCSession.isSupported() else { return }
        delegate.onAction = { [weak self] action in self?.receive(action) }
        delegate.onNight = { [weak self] night in self?.onNight?(night) }
        delegate.onNightNeeded = { [weak self] in
            self?.isNightNeeded = true
            self?.onNightNeeded?()
        }
        delegate.onNightFailed = { [weak self] name in
            // An older one that was called off doesn't matter.
            if name == Self.sentNight.map({ Self.name($0.date) }) { self?.isNightNeeded = true }
        }
        delegate.onReady = { [weak self] in self?.deliver(.nothing) }
        WCSession.default.delegate = delegate
        WCSession.default.activate()
    }

    /// Paired, installed and ready to talk.
    private var session: WCSession? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired && session.isWatchAppInstalled ? session : nil
    }

    // MARK: The snapshot

    func send(_ snapshot: HeraSnapshot) { send(snapshot, news: snapshot.news(since: last)) }

    /// `news`: how much the faces of the watch would change.
    func send(_ snapshot: HeraSnapshot, news: HeraSnapshot.News) {
        let before = last
        last = snapshot
        guard news != .nothing || !snapshot.looksLike(before) else { return }
        deliver(news)
    }

    /// The health data were deleted here: the watch has to forget them too, also when it is out of reach right now.
    func erase() {
        guard last != nil else { return }
        (last, waiting, isNightNeeded) = (nil, .nothing, false)
        UserDefaults.standard.removeObject(forKey: Self.nightKey)
        guard let session else { return }
        // Numbers that are still on their way must not arrive afterwards.
        session.outstandingUserInfoTransfers.forEach { $0.cancel() }
        session.outstandingFileTransfers.forEach { $0.cancel() }
        try? FileManager.default.removeItem(at: Self.nights)
        let message = HeraSnapshot.eraseMessage(at: Date())
        do {
            try session.updateApplicationContext(message)
            if session.isReachable { session.sendMessage(message, replyHandler: nil) }
        } catch {
            AppLog.warning("The watch wasn't told to delete its numbers: \(error.localizedDescription)", category: "watch")
        }
    }

    private func deliver(_ news: HeraSnapshot.News) {
        guard let last else { return }
        let news = news == .nothing || waiting == .night ? waiting : news
        guard let session else { waiting = news; return }
        waiting = .nothing
        do {
            // The newest state replaces an older one that hasn't arrived yet.
            try session.updateApplicationContext(last.message)
            if session.isReachable { session.sendMessage(last.message, replyHandler: nil) }
            // A complication may be updated in the background a limited number of times a day.
            let left = session.remainingComplicationUserInfoTransfers
            if news != .nothing, session.isComplicationEnabled, left > (news == .night ? 0 : Self.keptForTheNight) {
                session.transferCurrentComplicationUserInfo(last.message)
            }
        } catch {
            AppLog.notice("The watch didn't get the newest numbers: \(error.localizedDescription)", category: "watch")
        }
    }

    // MARK: The night

    private static var sentNight: (date: Date, engines: String)? {
        guard let sent = UserDefaults.standard.dictionary(forKey: nightKey), let date = sent["date"] as? Date, let engines = sent["engines"] as? String else { return nil }
        return (date, engines)
    }

    private static func name(_ date: Date) -> String { "\(Int(date.timeIntervalSince1970)).hera" }

    /// Every three hours is enough: what came in since then the watch reads itself.
    /// - Parameter changedAt: when the person last changed something the scores stand on.
    func wantsNight(now: Date, changedAt: Date? = nil) -> Bool {
        guard session != nil else { return false }
        guard !isNightNeeded, let sent = Self.sentNight, sent.engines == DayRun.engines else { return true }
        let age = now.timeIntervalSince(sent.date)
        // Somebody who is filling in the journal isn't done after the first answer.
        return age < 0 || age >= 3 * 3_600 || (age >= 600 && changedAt.map { $0 > sent.date } ?? false)
    }

    /// A `NightFile`, so the watch can calculate the coming night by itself.
    func send(night data: Data, madeAt: Date) {
        guard let session else { return }
        let url = Self.nights.appendingPathComponent(Self.name(madeAt))
        do {
            try FileManager.default.createDirectory(at: Self.nights, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            WidgetBridge.protect(url)
        } catch {
            AppLog.warning("The night for the watch wasn't written: \(error.localizedDescription)", category: "watch")
            return
        }
        // The newest one says everything.
        session.outstandingFileTransfers.forEach { $0.cancel() }
        session.transferFile(url, metadata: [NightFile.madeAt: madeAt])
        isNightNeeded = false
        UserDefaults.standard.set(["date": madeAt, "engines": DayRun.engines] as [String: Any], forKey: Self.nightKey)
        AppLog.info("The watch gets what it needs for the night, \(data.count / 1_024) kB", category: "watch")
    }

    // MARK: From the watch

    private func receive(_ action: WatchAction) {
        switch action {
        case .refresh:
            // What is known comes at once; newer numbers follow by themselves.
            deliver(.nothing)
            onAction?(action)
        case .mindful: onAction?(action)
        case .answer, .mark:
            onAction?(action)
            // The watch already shows its tap. When the iPhone knew better, the watch has to hear that too.
            last?.updatedAt = Date()
            deliver(.nothing)
        }
    }

    /// WatchConnectivity calls on its own queue.
    private final class Delegate: NSObject, WCSessionDelegate, @unchecked Sendable {
        var onAction: (@MainActor (WatchAction) -> Void)?
        var onNight: (@MainActor (HeraSnapshot) -> Void)?
        var onNightNeeded: (@MainActor () -> Void)?
        var onNightFailed: (@MainActor (_ name: String) -> Void)?
        var onReady: (@MainActor () -> Void)?

        private func take(_ message: [String: Any]) {
            if let action = WatchAction(message: message) {
                Task { @MainActor in onAction?(action) }
            } else if let night = HeraSnapshot(message: message) {
                Task { @MainActor in onNight?(night) }
            } else if NightContext.isNeeded(in: message) {
                Task { @MainActor in onNightNeeded?() }
            }
        }

        private func ready() { Task { @MainActor in onReady?() } }

        func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
            if activationState == .activated { ready() }
        }

        func sessionDidBecomeInactive(_ session: WCSession) {}
        // Another watch was paired: start again for it.
        func sessionDidDeactivate(_ session: WCSession) { session.activate() }
        func sessionWatchStateDidChange(_ session: WCSession) { ready() }
        func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { take(message) }
        func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { take(userInfo) }

        func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
            let url = fileTransfer.file.fileURL, hasFailed = error != nil
            // The watch has its own copy now, and nobody needs one that failed.
            try? FileManager.default.removeItem(at: url)
            if hasFailed { Task { @MainActor in onNightFailed?(url.lastPathComponent) } }
        }
    }
}
#endif
