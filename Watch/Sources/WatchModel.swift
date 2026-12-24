import Foundation
import WatchConnectivity
import BinisoftKit
import BinisoftKitCore
import HeraCore

/// Keeps the newest snapshot from the iPhone and the night the watch calculated itself, and sends answers back. An answer shows right away;
/// the iPhone confirms it with its next snapshot.
@MainActor
@Observable
final class WatchModel {
    static let shared = WatchModel()

    /// What the pages and faces show, from both sources.
    private(set) var snapshot: HeraSnapshot?
    @ObservationIgnored private var phone: HeraSnapshot?
    /// The night as `NightWatch` calculated it.
    @ObservationIgnored private var own: HeraSnapshot?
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
    /// The night the iPhone was told about in this run.
    @ObservationIgnored private var toldNight: HeraSnapshot?
    @ObservationIgnored private var hasAskedForNight = false

    /// What belongs to today. Yesterday's words and targets must not look like today's.
    var isCurrent: Bool { snapshot?.day == today }

    func start() {
        // The pictures and the demo speak German, as on the iPhone.
        if launch.isDemo { UserDefaults.standard.register(defaults: [AppLanguage.storageKey: AppLanguage.german.rawValue]) }
        HeraLanguage.load()
        if launch.isDemo {
            openDemo()
            return
        }
        (phone, own) = (Self.stored(Self.file), Self.stored(Self.ownFile))
        combine()
        NightWatch.shared.start()
        guard WCSession.isSupported() else { return }
        link.onSnapshot = { [weak self] snapshot in self?.receive(snapshot) }
        link.onErase = { [weak self] date in self?.forget(date) }
        link.onReady = { [weak self] in self?.tellNight() }
        WCSession.default.delegate = link
        WCSession.default.activate()
    }

    /// The pictures CI takes: "energy" opens a page, "older:energy" shows it with yesterday's numbers, "about" is a night that may still go
    /// on, "empty" is the first start, "breathed" the end of a breathing exercise, "night" the question for Apple Health and "faces" what
    /// stands on a watch face.
    private func openDemo() {
        let parts = launch.screen?.split(separator: ":").map(String.init) ?? []
        guard parts.first != "empty" else { return }
        var sample = HeraSnapshot.sample(now: parts.first == "older" ? Date().addingTimeInterval(-86_400) : Date())
        if parts.first == "about" { sample.settlesAt = Date().addingTimeInterval(1_800) }
        phone = sample
        combine()
        page = parts.first == "breathed" ? .breathe : parts.last.flatMap(WatchPage.init(rawValue:)) ?? .scores
    }

    /// The end of an exercise can't be reached in a picture otherwise.
    var showsDemoEnd: Bool { launch.isDemo && launch.screen == "breathed" }
    /// Nor can the question for Apple Health.
    var showsDemoNight: Bool { launch.isDemo && launch.screen == "night" }
    /// Nor a complication.
    var showsDemoFaces: Bool { launch.isDemo && launch.screen?.hasSuffix("faces") == true }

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
        // What has just arrived may be what a night is calculated with.
        await NightWatch.shared.finish()
    }

    // MARK: Two sources

    private func receive(_ new: HeraSnapshot) {
        // The same snapshot once more would only take back what was tapped since.
        guard new.updatedAt > phone?.updatedAt ?? .distantPast else { return }
        // One from before the health data were deleted can still be on its way.
        if let erased = HeraSnapshot.erasedAt(in: WCSession.default.receivedApplicationContext), new.updatedAt <= erased { return }
        sent.removeAll { $0.date <= new.updatedAt }
        phone = new.applying(untold)
        store()
        combine()
        publish()
    }

    /// Taps the iPhone doesn't know about yet.
    private var untold: [WatchAction] { WCSession.default.outstandingUserInfoTransfers.compactMap { WatchAction(message: $0.userInfo) } + sent }

    /// The watch has calculated today itself.
    func take(own new: HeraSnapshot) {
        own = new.applying(untold)
        store()
        combine()
        publish()
        tellNight()
    }

    /// The iPhone shows the watch's night on its Lock Screen until it has read its own.
    private func tellNight() {
        guard snapshot?.isFromWatch == true, let own, own.day == today, own.news(since: toldNight) == .night, WCSession.default.activationState == .activated else { return }
        // Only the newest one, but never one of the taps.
        for transfer in WCSession.default.outstandingUserInfoTransfers where HeraSnapshot(message: transfer.userInfo) != nil { transfer.cancel() }
        WCSession.default.transferUserInfo(own.forWidgets.message)
        toldNight = own
    }

    /// There is nothing to calculate a night with: a new watch, or Hera is new on it.
    func askForNight() {
        guard !hasAskedForNight, WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        hasAskedForNight = true
        WCSession.default.transferUserInfo(NightContext.neededMessage)
    }

    /// There are numbers of today from the iPhone.
    var hasToday: Bool { phone?.day == DayKey(Date()) }

    /// When the night ended that is known for today, from whoever knows more of it.
    var nightEnd: Date? { [phone, own].compactMap { $0?.day == DayKey(Date()) ? $0?.nightEnd : nil }.max() }

    /// Somebody opens Hera, and calculating again would say the same.
    func isFresh(at now: Date, isSettled: Bool) -> Bool {
        func isYounger(_ date: Date?, than minutes: Double) -> Bool { date.map { now.timeIntervalSince($0) < minutes * 60 } ?? false }
        return (hasToday && phone?.nightEnd != nil && isYounger(phone?.readAt, than: 15)) || (isSettled && isYounger(own?.readAt, than: 5))
    }

    /// The health data were deleted on the iPhone. The message is there again at every launch, and newer numbers stay.
    private func forget(_ date: Date) {
        let isNightOld = StoredNight.madeAt.map { $0 <= date } ?? false
        guard isNightOld || [phone, own].contains(where: { $0.map { $0.updatedAt <= date } ?? false }) else { return }
        if isNightOld { StoredNight.remove() }
        if let known = phone, known.updatedAt <= date { phone = nil }
        // It stands on what the iPhone knew.
        (own, toldNight, sent) = (nil, nil, [])
        NightWatch.shared.forget()
        store()
        combine()
        if snapshot == nil { WidgetBridge.erase() } else { publish() }
    }

    // MARK: Kept on the watch

    /// The whole snapshot stays in the watch app's own folder; complications get theirs from `WidgetBridge`.
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static let file = folder.appendingPathComponent(HeraSnapshot.fileName), ownFile = folder.appendingPathComponent("own.json")

    private static func stored(_ file: URL) -> HeraSnapshot? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(HeraSnapshot.self, from: $0) }
    }

    private func store() {
        store(phone, in: Self.file)
        store(own, in: Self.ownFile)
    }

    private func store(_ snapshot: HeraSnapshot?, in file: URL) {
        guard let snapshot else { try? FileManager.default.removeItem(at: file); return }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            WidgetBridge.protect(file)
        } catch {
            AppLog.warning("The newest numbers weren't kept: \(error.localizedDescription)", category: "watch")
        }
    }

    private func publish() {
        if let snapshot { WidgetBridge.publish(snapshot) }
    }

    private func combine() {
        followToday()
        guard let new = HeraSnapshot.merged(own: own, phone: phone) else { snapshot = nil; return }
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
        (phone, own) = (phone?.applying([action]), own?.applying([action]))
        combine()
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
    case scores, energy, health, journal, plan, breathe
}

/// WatchConnectivity calls on its own queue; everything is decoded here and handed to the main actor.
private final class Link: NSObject, WCSessionDelegate, @unchecked Sendable {
    var onSnapshot: (@MainActor (HeraSnapshot) -> Void)?
    var onErase: (@MainActor (Date) -> Void)?
    var onReady: (@MainActor () -> Void)?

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
        Task { @MainActor in onReady?() }
        take(session.receivedApplicationContext)
        if session.isReachable { session.sendMessage(WatchAction.refresh.message, replyHandler: nil) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { take(applicationContext) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { take(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { take(message) }

    /// The file is gone as soon as this returns, so it is moved right here.
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let madeAt = file.metadata?[NightFile.madeAt] as? Date, madeAt > StoredNight.madeAt ?? .distantPast,
              madeAt > HeraSnapshot.erasedAt(in: session.receivedApplicationContext) ?? .distantPast, StoredNight.take(file.fileURL, madeAt: madeAt) else { return }
        Task { @MainActor in await NightWatch.shared.contextArrived() }
    }
}
