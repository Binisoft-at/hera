#if os(iOS)
import Foundation
import HealthKit
import UIKit
import BackgroundTasks
import BinisoftKit
import HeraCore

/// Keeps Hera's day archive in step with Apple Health: asks once, reads the newest days first and then the whole history,
/// and listens for new sleep and workouts in the background.
@MainActor
@Observable
final class HealthSync {
    enum Phase: Equatable {
        case unavailable, notAsked, idle, readingNew
        /// Days of history read so far, of how many.
        case readingHistory(done: Int, total: Int)
        /// Apple Health is encrypted while the iPhone is locked.
        case waitingForUnlock
    }

    private(set) var phase: Phase = .notAsked
    /// First day with anything in Apple Health.
    private(set) var firstDay: DayKey?
    /// Everything from here to today is in the archive.
    private(set) var oldestRead: DayKey?
    private(set) var lastRead: Date?
    /// The person shared only the last 30 days (iOS 27).
    private(set) var sharedSince: DayKey?
    private(set) var problems: [String] = []

    /// Called with the days that are new in the archive. Hera calculates them and comes back when done.
    var onNewDays: ((_ first: DayKey, _ last: DayKey, _ isHistory: Bool) async -> Void)?
    var onProfile: ((HealthReader) async -> Void)?

    private let store = HKHealthStore()
    private let archive: Archive
    private let defaults = UserDefaults.standard
    private var isReading = false
    private var wantsAnotherRead = false
    private var observers: [HKObserverQuery] = []
    private var pending: [DeliveryDone] = []

    /// Days read again on every visit: late watch syncs and edited workouts still count.
    private static let freshDays = 3
    /// First look: enough for today's scores with a first baseline.
    private static let firstLookDays = 35
    /// History comes in stretches of this many days; each one is saved, so a stop never loses more than one.
    private static let stretch = 14
    static let refreshTask = (Bundle.main.bundleIdentifier ?? "at.binisoft.hera") + ".refresh"
    static let historyTask = (Bundle.main.bundleIdentifier ?? "at.binisoft.hera") + ".backfill"

    private enum Key {
        static let asked = "hera.health.asked"
        static let oldest = "hera.health.oldestRead"
        static let first = "hera.health.firstDay"
        static let lastRead = "hera.health.lastRead"
    }

    init(archive: Archive) {
        self.archive = archive
        guard HKHealthStore.isHealthDataAvailable() else { phase = .unavailable; return }
        oldestRead = defaults.string(forKey: Key.oldest).flatMap { DayKey($0) }
        firstDay = defaults.string(forKey: Key.first).flatMap { DayKey($0) }
        lastRead = defaults.object(forKey: Key.lastRead) as? Date
        phase = defaults.bool(forKey: Key.asked) ? .idle : .notAsked
    }

    var hasAccessBeenAsked: Bool { phase != .notAsked && phase != .unavailable }
    var isHistoryComplete: Bool {
        guard let oldestRead, let firstDay else { return false }
        return oldestRead <= firstDay
    }

    /// 0…1 for the progress line on Home.
    var historyProgress: Double? {
        guard case .readingHistory(let done, let total) = phase, total > 0 else { return nil }
        return min(1, Double(done) / Double(total))
    }

    // MARK: Permission

    /// Shows Apple's sheet. Afterwards nobody can tell which switches are on; a type without data simply stays empty.
    func requestAccess() async {
        guard phase != .unavailable else { return }
        do {
            try await store.requestAuthorization(toShare: HealthTypes.write, read: HealthTypes.read)
            defaults.set(true, forKey: Key.asked)
            phase = .idle
            AppLog.info("Health: permission sheet answered", category: "health")
            startListening()
            await refresh()
        } catch {
            problems = [error.localizedDescription]
            AppLog.error("Health: permission sheet failed: \(error.localizedDescription)", category: "health")
        }
    }

    /// New types after an update need a new question.
    func needsNewPermission() async -> Bool {
        guard hasAccessBeenAsked else { return false }
        return (try? await store.statusForAuthorizationRequest(toShare: HealthTypes.write, read: HealthTypes.read)) == .shouldRequest
    }

    // MARK: Reading

    /// Reads what's new, then continues with the history if it isn't complete.
    func refresh() async {
        guard hasAccessBeenAsked else { return }
        guard !isReading else { wantsAnotherRead = true; return }
        guard UIApplication.shared.isProtectedDataAvailable else { phase = .waitingForUnlock; return }
        isReading = true
        defer { isReading = false }
        repeat {
            wantsAnotherRead = false
            await readNew()
        } while wantsAnotherRead
        await readHistory()
        if phase != .waitingForUnlock { phase = .idle }
    }

    private var reader: HealthReader { HealthReader(store: store) }

    private func readNew() async {
        phase = .readingNew
        let today = DayKey(Date())
        await checkSharedHistory()
        var from = today - (Self.freshDays - 1)
        if oldestRead == nil {
            from = today - (Self.firstLookDays - 1)
        } else if let lastRead {
            // After a break of a week, the week is read too.
            from = min(from, DayKey(lastRead) - 1)
        }
        if let limit = sharedSince { from = max(from, limit) }
        await onProfile?(reader)
        // On a flight to the west the phone may have seen tomorrow already. It begins again where the person is now.
        let newest = (try? await archive.healthSpan())?.upperBound ?? today
        guard await read(from, newest > today ? today + 1 : today, isHistory: false) else { return }
        if oldestRead == nil { keep(oldest: from) }
        lastRead = Date()
        defaults.set(lastRead, forKey: Key.lastRead)
    }

    private func readHistory() async {
        guard var oldest = oldestRead, phase != .waitingForUnlock else { return }
        if firstDay == nil || lastRead == nil {
            firstDay = await reader.firstDay()
            defaults.set(firstDay?.text, forKey: Key.first)
        }
        guard var first = firstDay else { return }
        if let limit = sharedSince { first = max(first, limit) }
        let today = DayKey(Date())
        let total = today - first
        guard total > 0, oldest > first else { return }
        AppLog.info("Health: reading history, \(oldest - first) days to go", category: "health")
        while oldest > first, !Task.isCancelled {
            phase = .readingHistory(done: today - oldest, total: total)
            let last = oldest - 1
            let from = max(first, last - (Self.stretch - 1))
            guard await read(from, last, isHistory: true) else { return }
            oldest = from
            keep(oldest: oldest)
            if wantsAnotherRead { wantsAnotherRead = false; await readNew() }
        }
        guard oldest <= first else { return }
        AppLog.info("Health: history complete, \(total) days", category: "health")
        await onNewDays?(first, today, false)
    }

    /// One stretch. False when Apple Health was locked or gave nothing but errors, so nothing gets overwritten.
    private func read(_ first: DayKey, _ last: DayKey, isHistory: Bool) async -> Bool {
        // Days that were read before keep their time zone, so a flight doesn't move the nights at home.
        let stored = (try? await archive.healthDays(from: first - 1, to: last + 1)) ?? []
        let known = Dictionary(stored.map { ($0.day, $0.timeZone) }, uniquingKeysWith: { _, new in new })
        let (days, failed) = await reader.read(first, last, known: known)
        guard UIApplication.shared.isProtectedDataAvailable else {
            phase = .waitingForUnlock
            return false
        }
        problems = failed
        if !failed.isEmpty { AppLog.warning("Health: \(failed.count) kinds of data couldn't be read", category: "health") }
        guard failed.count < 7 else { return false }
        do {
            try await archive.store(days)
        } catch {
            AppLog.error("Health: days couldn't be saved: \(error.localizedDescription)", category: "health")
            return false
        }
        await onNewDays?(first, last, isHistory)
        return true
    }

    private func keep(oldest day: DayKey) {
        oldestRead = day
        defaults.set(day.text, forKey: Key.oldest)
    }

    /// iOS 27 can limit access to the last 30 days. Everything before is "not shared", not "no data".
    private func checkSharedHistory() async {
        guard let earliest = await SharedHistory.earliest(store, HealthTypes.read) else { sharedSince = nil; return }
        let day = DayKey(earliest)
        if let before = sharedSince, day < before { oldestRead = max(oldestRead ?? before, before) }
        sharedSince = day
    }

    /// Settings → "Read everything again".
    func startOver() async {
        for key in [Key.oldest, Key.first, Key.lastRead] { defaults.removeObject(forKey: key) }
        oldestRead = nil
        firstDay = nil
        lastRead = nil
        await refresh()
    }

    // MARK: Background

    private static let listened: [(HKSampleType, HKUpdateFrequency)] = [
        (HKCategoryType(.sleepAnalysis), .immediate), (HKObjectType.workoutType(), .immediate),
        (HKQuantityType(.heartRateVariabilitySDNN), .hourly), (HKQuantityType(.restingHeartRate), .hourly),
        (HKQuantityType(.activeEnergyBurned), .hourly),
    ]

    /// Has to run at every launch: HealthKit wakes Hera and expects the observers right away.
    func startListening() {
        guard hasAccessBeenAsked, observers.isEmpty else { return }
        for (type, frequency) in Self.listened {
            let query = Self.observer(type) { [weak self] done in
                guard let self else { done(); return }
                delivered(done)
            }
            observers.append(query)
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: frequency) { success, error in
                guard !success else { return }
                AppLog.warning("Health: background delivery is off for one type: \(error?.localizedDescription ?? "unknown")", category: "health")
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.phase == .waitingForUnlock else { return }
                Task { await self.refresh() }
            }
        }
    }

    /// Built outside the main actor: HealthKit calls the handler on a queue of its own.
    nonisolated private static func observer(_ type: HKSampleType, _ deliver: @escaping @MainActor (DeliveryDone) -> Void) -> HKObserverQuery {
        HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
            let done = DeliveryDone(completion)
            let failed = error != nil
            Task { @MainActor in
                if failed { done() } else { deliver(done) }
            }
        }
    }

    /// Several types often arrive together, so they are answered with one read. The completion handler is always called:
    /// after three missed ones HealthKit stops waking the app.
    private func delivered(_ done: DeliveryDone) {
        pending.append(done)
        guard pending.count == 1 else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            await refresh()
            let answered = pending
            pending = []
            answered.forEach { $0() }
        }
    }

    /// Registered in the app's `init`; the system runs it when the phone rests.
    static func registerBackgroundTasks(_ run: @escaping @MainActor () async -> Void) {
        for id in [refreshTask, historyTask] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
                MainActor.assumeIsolated {
                    let work = Task { @MainActor in
                        await run()
                        task.setTaskCompleted(success: !Task.isCancelled)
                    }
                    task.expirationHandler = { work.cancel() }
                    scheduleBackgroundTasks(historyIsComplete: false)
                }
            }
        }
    }

    static func scheduleBackgroundTasks(historyIsComplete: Bool) {
        let refresh = BGAppRefreshTaskRequest(identifier: refreshTask)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(refresh)
        guard !historyIsComplete else { return }
        let history = BGProcessingTaskRequest(identifier: historyTask)
        history.requiresExternalPower = true
        history.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(history)
    }

    // MARK: Writing what is logged in Hera

    /// A finished breathing or meditation session. Shows up in Apple Health as mindful minutes.
    func saveMindfulSession(_ interval: DateInterval) async {
        guard hasAccessBeenAsked, interval.duration >= 30 else { return }
        let sample = HKCategorySample(type: HKCategoryType(.mindfulSession), value: HKCategoryValue.notApplicable.rawValue,
                                      start: interval.start, end: interval.end)
        do { try await store.save(sample) } catch {
            AppLog.notice("Health: a mindful session wasn't saved: \(error.localizedDescription)", category: "health")
        }
    }
}

/// HealthKit's completion handler, callable from any thread and only once.
final class DeliveryDone: @unchecked Sendable {
    private var handler: HKObserverQueryCompletionHandler?
    private let lock = NSLock()

    init(_ handler: @escaping HKObserverQueryCompletionHandler) { self.handler = handler }

    func callAsFunction() {
        lock.lock()
        let call = handler
        handler = nil
        lock.unlock()
        call?()
    }
}

/// `earliestAuthorizedSampleDate` exists from the iOS 27 SDK on; older compilers don't know it.
enum SharedHistory {
    static func earliest(_ store: HKHealthStore, _ types: Set<HKObjectType>) async -> Date? {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            return try? await store.earliestAuthorizedSampleDate(for: types).values.max()
        }
        #endif
        return nil
    }
}
#endif
