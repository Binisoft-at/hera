import Foundation
import WatchConnectivity
import BinisoftKit
import HeraCore

/// Keeps the newest snapshot from the iPhone and sends answers back. An answer shows right away; the iPhone confirms it
/// with its next snapshot.
@MainActor
@Observable
final class WatchModel {
    static let shared = WatchModel()

    private(set) var snapshot: HeraSnapshot?
    /// Set by a tapped complication or a launch argument.
    var page: WatchPage = .scores
    private let link = Link()
    private let launch = LaunchOptions.current

    func start() {
        HeraLanguage.load()
        if launch.isDemo {
            take(.sample())
            page = launch.screen.flatMap { WatchPage(rawValue: $0) } ?? .scores
            return
        }
        if let stored = WidgetBridge.read() { take(stored) }
        guard WCSession.isSupported() else { return }
        link.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        WCSession.default.delegate = link
        WCSession.default.activate()
    }

    func becameActive() {
        guard !launch.isDemo, WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        if WCSession.default.isReachable { WCSession.default.sendMessage(WatchAction.refresh.message, replyHandler: nil) }
    }

    func finishTransfers() async {
        guard WCSession.isSupported() else { return }
        for _ in 0..<20 where WCSession.default.hasContentPending { try? await Task.sleep(for: .milliseconds(250)) }
        try? await Task.sleep(for: .milliseconds(250))
    }

    private func receive(_ new: HeraSnapshot) {
        guard new.updatedAt >= snapshot?.updatedAt ?? .distantPast else { return }
        take(new)
        WidgetBridge.publish(new)
    }

    private func take(_ new: HeraSnapshot) {
        UserDefaults.standard.set((new.isGerman ? AppLanguage.german : .english).rawValue, forKey: AppLanguage.storageKey)
        HeraLanguage.load()
        snapshot = new
    }

    private func send(_ action: WatchAction) {
        guard !launch.isDemo, WCSession.isSupported() else { return }
        // Queued until the iPhone is there, even when Hera isn't running on it.
        WCSession.default.transferUserInfo(action.message)
    }

    // MARK: What can be done on the wrist

    /// Yes and no switch over; an amount grows by one step.
    func answer(_ question: HeraSnapshot.Question, _ value: Double?) {
        guard let day = snapshot?.questionsDay ?? snapshot?.day, let index = snapshot?.questions.firstIndex(where: { $0.id == question.id }) else { return }
        snapshot?.questions[index].answer = value
        send(.answer(day: day, factor: question.id, value: value, at: Date()))
    }

    func toggle(_ item: HeraSnapshot.PlanItem) {
        guard let day = snapshot?.day, let index = snapshot?.plan.firstIndex(where: { $0.id == item.id }) else { return }
        snapshot?.plan[index].isDone.toggle()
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

    private func take(_ message: [String: Any]) {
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
