import Foundation
import HealthKit
import WatchKit
import BinisoftKit
import HeraCore

/// Calculates the night on the watch itself, as soon as watchOS gives Hera a moment, so that it is on the face when somebody wakes up.
/// Without the permission everything comes from the iPhone.
@MainActor
@Observable
final class NightWatch {
    static let shared = NightWatch()

    enum Access {
        case unknown
        /// No Apple Health here, or this build may not ask for it.
        case unavailable
        case notAsked
        /// Nobody can tell what was answered. After a no there is simply no night.
        case asked
    }

    enum Reason: String { case delivery, refresh, context, opened, allowed }

    private(set) var access = Access.unknown

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var observer: HKObserverQuery?
    /// One look after the other.
    @ObservationIgnored private var work: Task<Void, Never>?
    /// The last calculation that came to a result.
    @ObservationIgnored private var last: (started: Date, readAt: Date)?
    /// How often something had to stop. Whoever waited meanwhile only starts while Hera is open.
    @ObservationIgnored private var stops = 0
    @ObservationIgnored private var openedAt: Date?
    /// When the person usually gets up today and tomorrow, and Serena's next alarm. Kept in memory, so the next look can be planned without
    /// unpacking everything again.
    @ObservationIgnored private var habit: (day: DayKey, usual: [DayKey: ClockTime], alarm: Date?)?

    private enum Key {
        static let asked = "hera.night.asked"
        /// The last day whose night was known and over. Only a day.
        static let settled = "hera.night.settled"
    }

    private var settledDay: DayKey? {
        get { defaults.string(forKey: Key.settled).flatMap { DayKey($0) } }
        set { defaults.set(newValue?.text, forKey: Key.settled) }
    }

    // MARK: Permission

    /// At every launch, before it has finished: HealthKit starts Hera for new sleep and expects somebody to listen.
    func start() {
        guard HKHealthStore.isHealthDataAvailable() else { access = .unavailable; return }
        let wasAsked = defaults.bool(forKey: Key.asked)
        if wasAsked { hasAsked() }
        Task {
            do {
                // The answer from the iPhone may count here too. Nobody says so, and then there is nothing to ask.
                switch try await store.statusForAuthorizationRequest(toShare: [], read: HealthTypes.night) {
                case .unnecessary: hasAsked()
                case .shouldRequest where !wasAsked: access = .notAsked
                default: break
                }
            } catch where !wasAsked {
                access = .unavailable
                AppLog.notice("Night: Apple Health isn't there for this build: \(error.localizedDescription)", category: "night")
            } catch {}
        }
    }

    /// Shows Apple's sheet.
    func allow() async {
        do {
            try await store.requestAuthorization(toShare: [], read: HealthTypes.night)
            hasAsked()
            await look(.allowed)
        } catch {
            access = .unavailable
            AppLog.error("Night: permission sheet failed: \(error.localizedDescription)", category: "night")
        }
    }

    private func hasAsked() {
        access = .asked
        defaults.set(true, forKey: Key.asked)
        listen()
    }

    /// Only new sleep: every type would use up the same few moments an hour, and the looks every quarter of an hour bring the rest.
    private func listen() {
        guard observer == nil else { return }
        let sleep = HKCategoryType(.sleepAnalysis)
        let query = Self.observer(sleep) { [weak self] done in
            // After three completions that never come, HealthKit stops waking the app.
            let limit = Task {
                try? await Task.sleep(for: .seconds(10))
                done()
            }
            Task {
                await self?.look(.delivery)
                done()
                limit.cancel()
            }
        }
        observer = query
        store.execute(query)
        store.enableBackgroundDelivery(for: sleep, frequency: .hourly) { success, error in
            guard !success else { return }
            AppLog.warning("Night: background delivery is off: \(error?.localizedDescription ?? "unknown")", category: "night")
        }
    }

    /// Built outside the main actor: HealthKit calls the handler on a queue of its own.
    nonisolated private static func observer(_ type: HKSampleType, _ deliver: @escaping @MainActor (OnceOnly) -> Void) -> HKObserverQuery {
        HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
            let done = OnceOnly { _ in completion() }, hasFailed = error != nil
            Task { @MainActor in
                if hasFailed { done() } else { deliver(done) }
            }
        }
    }

    // MARK: Looking

    func look(_ reason: Reason) async {
        guard access == .asked else { return }
        let asked = Date(), before = stops
        if reason == .opened { openedAt = asked }
        // First, in case watchOS ends the app in the middle.
        planNext()
        while let work { await work.value }
        guard before == stops || WKApplication.shared().applicationState == .active, !isAnswered(reason, asked) else { return }
        let look = Task {
            await calculate(reason)
            work = nil
        }
        work = look
        await look.value
        guard before == stops else { return }
        if habit?.day != DayKey(Date()) { _ = await context() }
        planNext()
    }

    /// A start gives several reasons to look within a moment, and one calculation answers all of them. Later there may be new sleep.
    private func isAnswered(_ reason: Reason, _ asked: Date) -> Bool {
        guard reason != .context, reason != .allowed, let last else { return false }
        return last.readAt >= asked && asked.timeIntervalSince(last.started) < 5
    }

    /// The iPhone has sent what the coming night is calculated with.
    func contextArrived() async {
        habit = nil
        await look(.context)
    }

    /// Waits for what is being calculated, so that watchOS doesn't stop it.
    func finish() async { await work?.value }

    /// A background task ran out of time.
    func stop() {
        stops += 1
        work?.cancel()
    }

    /// The health data were deleted on the iPhone.
    func forget() {
        stop()
        settledDay = nil
        habit = nil
    }

    /// Only one can be planned at a time, and a new one takes its place.
    private func planNext() {
        let now = Date()
        let next = NightLook.next(isSettled: settledDay == DayKey(now), usualWake: { habit?.usual[$0] }, alarm: habit?.alarm, now: now)
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: next, userInfo: nil) { error in
            if let error { AppLog.notice("Night: the next look wasn't planned: \(error.localizedDescription)", category: "night") }
        }
    }

    /// Unpacked for one calculation and then let go: it is large for a watch.
    private func context() async -> NightContext? {
        let context = await Task.detached(priority: .userInitiated) { StoredNight.read() }.value
        let today = DayKey(Date())
        habit = (today, Dictionary(uniqueKeysWithValues: [today, today + 1].compactMap { day in context?.usualWake(on: day).map { (day, $0) } }), context?.words.alarm)
        return context
    }

    private func calculate(_ reason: Reason) async {
        let model = WatchModel.shared, started = Date(), today = DayKey(started), wasSettled = settledDay == today, reader = HealthReader(store: store)
        if reason == .opened {
            guard !model.isFresh(at: started, isSettled: wasSettled) else { return }
        } else if reason != .allowed, StoredNight.madeAt != nil {
            // The cheap look: has anybody slept at all, and did a night that was over go on after all?
            let look = await reader.read(today - 1, today, known: [:], scope: [.sleep])
            guard NightLook.isWorthIt(look.days.flatMap(\.sleep), after: wasSettled ? model.nightEnd : nil, now: started) else { return }
        }
        guard let context = await context(), context.isUsable(now: started) else {
            if WKApplication.shared().applicationState == .active { model.askForNight() }
            return
        }
        let days = context.daysToRead(now: started)
        let read = await reader.read(days.lowerBound, days.upperBound, known: context.timeZones, scope: HealthPart.night)
        // Off the wrist the watch is locked. The next look tries again.
        guard !read.isLocked, read.isUsable, !Task.isCancelled else { return }
        let readAt = Date(), openedAt = openedAt
        let result = await Task.detached(priority: .userInitiated) { context.today(own: read.days, now: readAt, openedAt: openedAt) }.value
        guard !Task.isCancelled, let result else { return }
        // Without the permission, or without a night, the iPhone's numbers say more.
        guard result.snapshot.nightEnd != nil || (model.hasToday && read.days.contains { !$0.heartRate.isEmpty }) else { return }
        model.take(own: result.snapshot)
        last = (started, readAt)
        let isSettled = result.wake.isSettled(at: readAt)
        settledDay = isSettled ? today : nil
        let seconds = [readAt.timeIntervalSince(started), Date().timeIntervalSince(readAt)].map { String(format: "%.1f s", $0) }
        AppLog.info("Night: \(reason.rawValue), read \(seconds[0]), calculated \(seconds[1])\(result.snapshot.isNightOnTime ? ", on time" : "")\(isSettled ? ", settled" : "")", category: "night")
    }
}

/// The `NightFile` from the iPhone in the watch app's own folder. Used from WatchConnectivity's queue too.
enum StoredNight {
    private static let madeAtKey = "hera.night.madeAt"
    private static let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("night.hera")

    static var madeAt: Date? { FileManager.default.fileExists(atPath: url.path) ? UserDefaults.standard.object(forKey: madeAtKey) as? Date : nil }

    static func read() -> NightContext? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do { return try NightFile.unpack(data) } catch {
            // From another version of Hera. The iPhone sends a new one.
            AppLog.notice("Night: what the iPhone sent can't be read", category: "night")
            return nil
        }
    }

    /// Takes over a file that WatchConnectivity deletes in a moment. False when it couldn't be kept.
    static func take(_ file: URL, madeAt date: Date) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: file, to: url)
            WidgetBridge.protect(url)
            UserDefaults.standard.set(date, forKey: madeAtKey)
            return true
        } catch {
            AppLog.warning("Night: what the iPhone sent wasn't kept: \(error.localizedDescription)", category: "night")
            return false
        }
    }

    static func remove() {
        try? FileManager.default.removeItem(at: url)
        UserDefaults.standard.removeObject(forKey: madeAtKey)
    }
}
