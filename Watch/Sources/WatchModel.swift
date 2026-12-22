import Foundation
import WatchConnectivity
import BinisoftKit
import BinisoftKitCore
import HeraCore

/// Keeps the newest snapshot from the iPhone and sends answers back. An answer shows right away; the iPhone confirms it
/// with its next snapshot.
@MainActor
@Observable
final class WatchModel {
    static let shared = WatchModel()

    private(set) var snapshot: HeraSnapshot?
    /// How much of Hera the person chose on the iPhone. Kept apart from the numbers, so that "quiet" still counts when those were deleted.
    private(set) var presence: BuddyPresence = UserDefaults.standard.string(forKey: WatchModel.presenceKey).flatMap(BuddyPresence.init(rawValue:)) ?? .compact
    /// Pages read it, so one that stayed open overnight is drawn again in the morning.
    private(set) var today = DayKey(Date())
    /// Set by a tapped complication or a launch argument.
    var page: WatchPage = .scores
    private let link = Link()
    private let launch = LaunchOptions.current
    /// Tapped in this run and not yet part of a snapshot from the iPhone.
    private var sent: [WatchAction] = []
    private static let presenceKey = "buddy.presence"

    /// What belongs to today. Yesterday's words and targets must not look like today's.
    var isCurrent: Bool { snapshot?.day == today }

    func start() {
        HeraLanguage.load()
        if launch.isDemo {
            openDemo()
            return
        }
        if let stored = Self.stored() { take(stored) }
        guard WCSession.isSupported() else { return }
        link.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        link.onErase = { [weak self] date in self?.forget(date) }
        WCSession.default.delegate = link
        WCSession.default.activate()
    }

    /// The pictures CI takes: "energy" opens a page, "older:energy" shows it with yesterday's numbers, "empty" is the first start and
    /// "breathed" the end of a breathing exercise.
    private func openDemo() {
        let parts = launch.screen?.split(separator: ":").map(String.init) ?? []
        guard parts.first != "empty" else { return }
        take(.sample(now: parts.first == "older" ? Date().addingTimeInterval(-86_400) : Date()))
        page = parts.first == "breathed" ? .breathe : parts.last.flatMap(WatchPage.init(rawValue:)) ?? .scores
    }

    /// The end of an exercise can't be reached in a picture otherwise.
    var showsDemoEnd: Bool { launch.isDemo && launch.screen == "breathed" }

    func followToday() {
        let day = DayKey(Date())
        if day != today { today = day }
    }

    func becameActive() {
        followToday()
        guard !launch.isDemo, WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        if WCSession.default.isReachable { WCSession.default.sendMessage(WatchAction.refresh.message, replyHandler: nil) }
    }

    func finishTransfers() async {
        guard WCSession.isSupported() else { return }
        // Started in the background, the session needs a moment before it knows what is waiting.
        for _ in 0..<20 where WCSession.default.activationState != .activated || WCSession.default.hasContentPending { try? await Task.sleep(for: .milliseconds(250)) }
        try? await Task.sleep(for: .milliseconds(250))
    }

    private func receive(_ new: HeraSnapshot) {
        // The same snapshot once more would only take back what was tapped since.
        guard new.updatedAt > snapshot?.updatedAt ?? .distantPast else { return }
        // One from before the health data were deleted can still be on its way.
        if let erased = HeraSnapshot.erasedAt(in: WCSession.default.receivedApplicationContext), new.updatedAt <= erased { return }
        sent.removeAll { $0.date <= new.updatedAt }
        let waiting = WCSession.default.outstandingUserInfoTransfers.compactMap { WatchAction(message: $0.userInfo) }
        let known = new.applying(waiting + sent)
        take(known)
        store()
        WidgetBridge.publish(known)
    }

    /// The health data were deleted on the iPhone.
    private func forget(_ date: Date) {
        guard let known = snapshot, known.updatedAt <= date else { return }
        snapshot = nil
        sent = []
        if let file = Self.file { try? FileManager.default.removeItem(at: file) }
        WidgetBridge.erase()
    }

    // MARK: Kept on the watch

    /// The whole snapshot stays in the watch app's own folder; complications get theirs from `WidgetBridge`.
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent(HeraSnapshot.fileName)

    private static func stored() -> HeraSnapshot? {
        file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(HeraSnapshot.self, from: $0) }
    }

    private func store() {
        guard let file = Self.file, let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            WidgetBridge.protect(file)
        } catch {
            AppLog.warning("The newest numbers weren't kept: \(error.localizedDescription)", category: "watch")
        }
    }

    private func take(_ new: HeraSnapshot) {
        followToday()
        UserDefaults.standard.set((new.isGerman ? AppLanguage.german : .english).rawValue, forKey: AppLanguage.storageKey)
        HeraLanguage.load()
        if presence != new.presence {
            presence = new.presence
            if !launch.isDemo { UserDefaults.standard.set(presence.rawValue, forKey: Self.presenceKey) }
        }
        snapshot = new
    }

    private func send(_ action: WatchAction) {
        // Shown right away, and kept in case watchOS ends the app before the iPhone answers.
        snapshot = snapshot?.applying([action])
        guard !launch.isDemo, WCSession.isSupported() else { return }
        store()
        sent.append(action)
        // Queued until the iPhone is there, even when Hera isn't running on it.
        WCSession.default.transferUserInfo(action.message)
    }

    // MARK: What can be done on the wrist

    /// Yes and no switch over; an amount grows by one step.
    func answer(_ question: HeraSnapshot.Question, _ value: Double?) {
        guard let day = snapshot?.questionsDay ?? snapshot?.day else { return }
        send(.answer(day: day, factor: question.id, value: value, at: Date()))
    }

    func toggle(_ item: HeraSnapshot.PlanItem) {
        guard let day = snapshot?.day else { return }
        send(.mark(day: day, program: item.program, item: item.key, isDone: !item.isDone, at: Date()))
    }

    func finishedBreathing(from start: Date, to end: Date) {
        guard end.timeIntervalSince(start) >= 30 else { return }
        send(.mindful(start: start, end: end))
    }
}

enum WatchPage: String, Hashable {
    case scores, energy, journal, plan, breathe
}

/// WatchConnectivity calls on its own queue; everything is decoded here and handed to the main actor.
private final class Link: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onSnapshot: (@MainActor (HeraSnapshot) -> Void)?
    var onErase: (@MainActor (Date) -> Void)?

    private func take(_ message: [String: Any]) {
        if let date = HeraSnapshot.erasedAt(in: message), let onErase {
            Task { @MainActor in onErase(date) }
            return
        }
        guard let snapshot = HeraSnapshot(message: message), let onSnapshot else { return }
        Task { @MainActor in onSnapshot(snapshot) }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        take(session.receivedApplicationContext)
        if session.isReachable { session.sendMessage(WatchAction.refresh.message, replyHandler: nil) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { take(applicationContext) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { take(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { take(message) }
}
