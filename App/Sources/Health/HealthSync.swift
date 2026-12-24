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
    private var progress = ReadingProgress()
    private(set) var lastRead: Date?
    /// The last night alone was read then, before everything else.
    private var nightReadAt: Date?
    struct PastReading: Equatable { var done, total: Int }
    /// Days of the past read so far, also while newer ones come in between. nil while none are read.
    private(set) var past: PastReading?
    /// The last weeks are being read for the first time and aren't calculated yet.
    private(set) var isFirstLook = false
    /// The person shared only the last 30 days (iOS 27).
    private(set) var sharedSince: DayKey?
    private(set) var problems: [String] = []
    /// The newest days couldn't be read, although the iPhone is unlocked.
    private(set) var hasFailed = false

    /// Values from this day on are new in the archive. Hera calculates them and comes back when done.
    var onNewDays: ((_ first: DayKey) async -> Void)?
    /// Another part of the past is in the archive, and with `isComplete` all of it. Then it's calculated in one go.
    var onPast: ((_ isComplete: Bool) async -> Void)?
    var onProfile: ((HealthReader) async -> Void)?
    /// Today's night isn't there yet, or it ended only a moment ago and may still change. Then it goes before everything else.
    @ObservationIgnored var isNightOpen: () -> Bool = { false }

    private let store = HKHealthStore()
    private let archive: Archive
    private let defaults = UserDefaults.standard
    /// Reads the last days. Everyone who wants new values waits for the same reading.
    @ObservationIgnored private var newest: Task<Void, Never>?
    /// Reads the past, after the last days and next to them.
    @ObservationIgnored private var history: Task<Void, Never>?
    /// When the last complete reading of the last days began, and what the callers want it to be.
    @ObservationIgnored private var begun = Date.distantPast
    @ObservationIgnored private var wanted = Date.distantPast
    /// The first of the days that were just read.
    @ObservationIgnored private var freshSince: DayKey?
    @ObservationIgnored private var lookedBack: DayKey?
    /// Types with a hole in days that aren't read again by themselves.
    @ObservationIgnored private var missed: Set<String> = []
    /// The phone rests on its charger, and iOS lets Hera work for minutes although nobody looks.
    @ObservationIgnored var isResting = false

    @ObservationIgnored private var observers: [HKObserverQuery] = []
    @ObservationIgnored private var unlocked: (any NSObjectProtocol)?
    @ObservationIgnored private var listeningSince = Date.distantPast
    @ObservationIgnored private var heard: Set<String> = []
    @ObservationIgnored private var pending: [(done: OnceOnly, moment: Date)] = []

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
        static let progress = "hera.health.progress"
        static let first = "hera.health.firstDay"
        static let lastRead = "hera.health.lastRead"
        /// Types that had values before. In the archive, because even that is personal. "local.": not for the Mac.
        static let kinds = "local.health.kinds"
    }

    init(archive: Archive) {
        self.archive = archive
        guard HKHealthStore.isHealthDataAvailable() else { phase = .unavailable; return }
        progress = defaults.data(forKey: Key.progress).flatMap { try? JSONDecoder().decode(ReadingProgress.self, from: $0) } ?? ReadingProgress()
        firstDay = defaults.string(forKey: Key.first).flatMap { DayKey($0) }
        lastRead = defaults.object(forKey: Key.lastRead) as? Date
        phase = defaults.bool(forKey: Key.asked) ? .idle : .notAsked
        let wrong = HealthTypes.selfCheck()
        if !wrong.isEmpty { AppLog.error("Health: wrong unit for \(wrong.joined(separator: ", "))", category: "health") }
    }

    var hasAccessBeenAsked: Bool { phase != .notAsked && phase != .unavailable }
    /// Everything from here to today is in the archive.
    var oldestRead: DayKey? { progress.oldest }
    /// The first day with something that Hera may read.
    private var historyStart: DayKey? { firstDay.map { max($0, sharedSince ?? $0) } }
    /// A part of the past still has to be read.
    var hasOpenHistory: Bool {
        guard let oldestRead, let historyStart else { return false }
        return oldestRead > historyStart
    }
    /// Nobody waits for a reading of years in the background, and iOS would stop it after seconds.
    var hasTime: Bool { isResting || UIApplication.shared.applicationState != .background }

    /// When Apple Health was read for the numbers of the night.
    var freshAt: Date? { [nightReadAt, lastRead].compactMap { $0 }.max() }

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
            // Something may be allowed now that wasn't before.
            lookedBack = nil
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

    /// Makes sure that everything Apple Health had at `moment` is read and calculated, then goes on with the past without waiting for it.
    /// The reading is a task of its own, so a page that closes doesn't stop it.
    func refresh(since moment: Date = Date()) async {
        guard hasAccessBeenAsked else { return }
        wanted = max(wanted, moment)
        if newest == nil, begun < wanted {
            newest = Task {
                await checkArchive()
                while begun < wanted, !Task.isCancelled {
                    begun = Date()
                    let isRead = await readNew()
                    // Only what the person can't explain is a problem: not a locked iPhone, and not a single kind that couldn't be read.
                    hasFailed = !isRead && phase != .waitingForUnlock && !Task.isCancelled
                    guard isRead else { begun = .distantPast; break }
                }
                newest = nil
            }
        }
        await newest?.value
        continueHistory()
    }

    /// A restored iPhone knows how far Hera has read, but the archive is in no backup. Then everything is read again.
    private func checkArchive() async {
        guard oldestRead != nil else { return }
        do {
            guard try await archive.healthSpan() == nil else { return }
            AppLog.notice("Health: the archive is empty, reading everything again", category: "health")
            forgetProgress()
        } catch {
            AppLog.warning("Health: the archive couldn't be checked: \(error.localizedDescription)", category: "health")
        }
    }

    private var reader: HealthReader { HealthReader(store: store) }

    /// The last days, and older ones that have changed. False when Apple Health couldn't be read.
    private func readNew() async -> Bool {
        guard UIApplication.shared.isProtectedDataAvailable else { phase = .waitingForUnlock; return false }
        phase = .readingNew
        isFirstLook = oldestRead == nil
        defer { isFirstLook = false }
        let started = Date(), today = DayKey(started)
        let knowsNight = await readNight(today, started)
        guard phase != .waitingForUnlock, !Task.isCancelled else { return false }
        await checkSharedHistory()
        await onProfile?(reader)
        var due = today - (Self.firstLookDays - 1)
        if oldestRead != nil, let lastRead {
            // After a break of a week, the week is read too.
            due = min(today - (Self.freshDays - 1), DayKey(lastRead) - 1)
        }
        // A break of months would be too much at once. The older part of it is read like the past.
        var from = max(due, today - (ReadingPlan.mostAtOnce - 1))
        if let limit = sharedSince { from = max(from, limit) }
        let changes = HealthChanges(store: store, archive: archive), found = await changes.look()
        // On a flight to the west the phone may have seen tomorrow already. It begins again where the person is now.
        let newest = (try? await archive.healthSpan())?.upperBound ?? today
        guard let changed = await read(from, newest > today ? today + 1 : today) else { return false }
        keep { if $0.oldest == nil { $0.reached(from) } else { $0.readAgain(from: due, upToDate: from) } }
        freshSince = from
        lastRead = started
        defaults.set(started, forKey: Key.lastRead)
        // After the night only what else is new has to be calculated.
        if let first = knowsNight ? changed.first : from { await onNewDays?(first) }
        if let found, await readChanged(found.changes, before: from) { await changes.finish(found) }
        return true
    }

    /// The night on its own: a few questions for two days, so it is calculated and on the watch while the rest is still being read.
    /// True when it was read.
    private func readNight(_ today: DayKey, _ started: Date) async -> Bool {
        // After a break the days in between are missing, and a night without them would get another score a moment later.
        guard oldestRead != nil, let lastRead, DayKey(lastRead) >= today - 1, isNightOpen() else { return false }
        guard await read(today - 1, today, scope: HealthPart.night) != nil else { return false }
        nightReadAt = started
        AppLog.info("Health: the night read in \(String(format: "%.1f", Date().timeIntervalSince(started))) s", category: "health")
        await onNewDays?(today - 1)
        return true
    }

    /// Days before the last ones to which something was added, or from which something was deleted.
    private func readChanged(_ changes: [HealthChange], before fresh: DayKey) async -> Bool {
        let today = DayKey(Date())
        let days = ReadingPlan.days(changes, today: today).filter { $0 < fresh && $0 >= sharedSince ?? $0 && progress.hasRead($0) }
        guard let first = days.min() else { return true }
        AppLog.info("Health: \(days.count) earlier days have changed", category: "health")
        guard days.count <= ReadingPlan.mostAtOnce else {
            keep { $0.readAgain(from: first, upToDate: fresh) }
            return true
        }
        for stretch in days.stretches(longest: Self.stretch) {
            guard await read(stretch.lowerBound, stretch.upperBound) != nil else { return false }
        }
        await onNewDays?(first)
        return true
    }

    /// Goes on with the past when there is time for it. Otherwise Hera rests.
    private func continueHistory() {
        guard newest == nil, history == nil, hasAccessBeenAsked, phase != .waitingForUnlock else { return }
        guard begun > .distantPast, hasTime else { phase = .idle; return }
        history = Task {
            let isComplete = await readHistory()
            history = nil
            // Before the calculation begins, which has a ring of its own.
            past = nil
            if newest == nil, phase != .waitingForUnlock { phase = .idle }
            // Calculating all of it takes a while too, and new values can be read in the meantime.
            if isComplete { await onPast?(true) }
        }
    }

    /// Waits until the past has been read and calculated, or can't go on.
    func finishHistory() async { await history?.value }

    /// True when the rest of the past has been read now, false when nothing was missing or it stopped on the way.
    private func readHistory() async -> Bool {
        await lookBack()
        showHistory()
        await HealthChanges(store: store, archive: archive).prepare()
        var hasRead = false
        while hasOpenHistory, let first = historyStart, let oldest = oldestRead {
            guard !Task.isCancelled, hasTime else { return false }
            showHistory()
            // New values go first.
            if let newest {
                await newest.value
                continue
            }
            guard phase != .waitingForUnlock else { return false }
            let last = oldest - 1, from = max(first, last - (Self.stretch - 1))
            guard await read(from, last) != nil else { return false }
            await onPast?(false)
            // Something that was read before has changed in the meantime: then it goes on from there.
            guard oldestRead == oldest else { continue }
            keep { $0.reached(from) }
            hasRead = true
        }
        guard hasRead, !Task.isCancelled else { return false }
        AppLog.info("Health: history complete", category: "health")
        return true
    }

    private func showHistory() {
        guard hasOpenHistory, let first = historyStart, let oldest = oldestRead else { return }
        let today = DayKey(Date()), now = PastReading(done: today - oldest, total: today - first)
        past = now
        if newest == nil, phase != .waitingForUnlock { phase = .readingHistory(done: now.done, total: now.total) }
    }

    /// Finds out how far the values go back, and whether there is a kind that wasn't there before, because the person allowed it later
    /// or another app has brought its past along. Once a day is enough.
    private func lookBack() async {
        let today = DayKey(Date())
        guard lookedBack != today, let freshSince else { return }
        let oldest = await reader.oldest(HealthTypes.kinds)
        // Nothing at all is allowed, or the iPhone was locked in the meantime.
        guard !Task.isCancelled, !oldest.isEmpty, UIApplication.shared.isProtectedDataAvailable else { return }
        let start = HealthTypes.everyday.compactMap { oldest[$0.identifier] }.min() ?? oldest.values.min()
        firstDay = [firstDay, start].compactMap { $0 }.min()
        defaults.set(firstDay?.text, forKey: Key.first)
        let seen = await seenKinds()
        if let late = ReadingPlan.lateKinds(oldest, seen: seen, read: freshSince) {
            keep { $0.readAgain(from: max(late, firstDay ?? late), upToDate: freshSince) }
        }
        await keep(kinds: seen.union(oldest.keys).subtracting(missed))
        missed = []
        lookedBack = today
    }

    private func seenKinds() async -> Set<String> {
        guard let data = try? await archive.cached(Key.kinds) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    private func keep(kinds: Set<String>) async { try? await archive.cache(try? JSONEncoder().encode(kinds), for: Key.kinds) }

    private func keep(_ change: (inout ReadingProgress) -> Void) {
        change(&progress)
        defaults.set(try? JSONEncoder().encode(progress), forKey: Key.progress)
    }

    /// The first day that has something new. nil when Hera knew all of it.
    private struct Changed { var first: DayKey? }

    /// Reads a stretch into the archive. What can't be read, or isn't in `scope`, keeps its earlier values. nil when nothing was stored.
    private func read(_ first: DayKey, _ last: DayKey, scope: Set<HealthPart>? = nil) async -> Changed? {
        // Days that were read before keep their time zone, so a flight doesn't move the nights at home.
        let stored = Dictionary(((try? await archive.healthDays(from: first - 1, to: last + 1)) ?? []).map { ($0.day, $0) }) { _, new in new }
        var result = await reader.read(first, last, known: stored.mapValues(\.timeZone), scope: scope)
        guard !Task.isCancelled else { return nil }
        guard !result.isLocked, UIApplication.shared.isProtectedDataAvailable else {
            phase = .waitingForUnlock
            return nil
        }
        problems = Dictionary(grouping: result.missing.keys) { result.missing[$0] ?? "" }.map { reason, parts in
            "\(Set(parts.map(\.title)).sorted().joined(separator: ", ")): \(reason)"
        }.sorted()
        if !result.missing.isEmpty { AppLog.warning("Health: \(result.missing.count) kinds of data couldn't be read", category: "health") }
        guard result.isUsable else { return nil }
        let kept = result.skipped.union(result.missing.keys)
        var changed = Changed()
        for index in result.days.indices {
            // A new day has nothing to keep, but what was made without a missing part goes.
            let day = result.days[index], earlier = stored[day.day] ?? HealthDay(day: day.day, timeZoneID: day.timeZoneID)
            result.days[index].keep(kept, from: earlier)
            if changed.first == nil, stored[day.day]?.saysTheSame(as: result.days[index]) != true { changed.first = day.day }
        }
        do {
            try await archive.store(result.days)
        } catch {
            AppLog.error("Health: days couldn't be saved: \(error.localizedDescription)", category: "health")
            return nil
        }
        // Older days aren't read again by themselves. Forgotten types are looked for again on the next day.
        if !result.missingTypes.isEmpty, first <= DayKey(Date()) - Self.freshDays {
            missed.formUnion(result.missingTypes)
            await keep(kinds: await seenKinds().subtracting(missed))
        }
        return changed
    }

    /// iOS 27 can limit access to the last 30 days. Everything before is "not shared", not "no data".
    private func checkSharedHistory() async {
        let day = await SharedHistory.earliest(store, HealthTypes.read).map { DayKey($0) }
        if day != sharedSince { lookedBack = nil }
        sharedSince = day
    }

    /// Settings → "Read everything again".
    func startOver() async {
        forgetProgress()
        await refresh()
    }

    private func forgetProgress() {
        for key in [Key.progress, Key.first, Key.lastRead] { defaults.removeObject(forKey: key) }
        progress = ReadingProgress()
        firstDay = nil
        (lastRead, nightReadAt) = (nil, nil)
        freshSince = nil
        lookedBack = nil
    }

    /// The person deletes everything that came from Apple Health. Stops all reading; Hera reads nothing until she is asked to again.
    func forget() async {
        guard hasAccessBeenAsked else { return }
        observers.forEach(store.stop)
        observers = []
        heard = []
        Task { [store] in try? await store.disableAllBackgroundDelivery() }
        if let unlocked { NotificationCenter.default.removeObserver(unlocked) }
        unlocked = nil
        defaults.removeObject(forKey: Key.asked)
        phase = .notAsked
        while let task = newest ?? history {
            task.cancel()
            await task.value
        }
        forgetProgress()
        begun = .distantPast
        missed = []
        problems = []
        (past, hasFailed) = (nil, false)
        phase = .notAsked
    }

    // MARK: Background

    private static let listened: [(HKSampleType, HKUpdateFrequency)] = [
        (HKCategoryType(.sleepAnalysis), .immediate), (HKObjectType.workoutType(), .immediate),
        (HKQuantityType(.heartRateVariabilitySDNN), .hourly), (HKQuantityType(.restingHeartRate), .hourly),
        (HKQuantityType(.activeEnergyBurned), .hourly),
        // The first steps of the day, and a value that only comes once, after the night.
        (HKQuantityType(.stepCount), .hourly), (HKQuantityType(.appleSleepingWristTemperature), .hourly),
    ]

    /// Has to run at every launch, before it has finished: HealthKit wakes Hera and expects the observers right away.
    func startListening() {
        guard hasAccessBeenAsked, observers.isEmpty else { return }
        listeningSince = Date()
        for (type, frequency) in Self.listened {
            let query = Self.observer(type) { [weak self] done in
                guard let self else { done(); return }
                delivered(done, since: moment(of: type))
            }
            observers.append(query)
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: frequency) { success, error in
                guard !success else { return }
                AppLog.warning("Health: background delivery is off for one type: \(error?.localizedDescription ?? "unknown")", category: "health")
            }
        }
        unlocked = NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Whoever just got up unlocks the iPhone for the first time. What was read while the night went on is old then.
                let isStale = self.isNightOpen() && self.freshAt.map { $0.timeIntervalSinceNow < -120 } ?? true
                guard self.phase == .waitingForUnlock || isStale else { return }
                Task { await self.refresh() }
            }
        }
    }

    /// From when on a reading must have begun to know what an observer reports.
    private func moment(of type: HKSampleType) -> Date {
        // Every observer reports once when it starts.
        if heard.insert(type.identifier).inserted { return listeningSince }
        // Energy and steps arrive all day long. A few minutes more or less don't matter there.
        return type == HKQuantityType(.activeEnergyBurned) || type == HKQuantityType(.stepCount) ? Date(timeIntervalSinceNow: -10 * 60) : Date()
    }

    /// Built outside the main actor: HealthKit calls the handler on a queue of its own.
    nonisolated private static func observer(_ type: HKSampleType, _ deliver: @escaping @MainActor (OnceOnly) -> Void) -> HKObserverQuery {
        HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
            let done = OnceOnly { _ in completion() }
            let failed = error != nil
            Task { @MainActor in
                if failed { done() } else { deliver(done) }
            }
        }
    }

    /// Several types often arrive together, so they are answered with one reading. The completion handler is always called:
    /// after three missed ones HealthKit stops waking the app.
    private func delivered(_ done: OnceOnly, since moment: Date) {
        pending.append((done, moment))
        guard pending.count == 1 else { return }
        // Reading, calculating and the message of the morning belong together, so iOS is asked for the time all of it needs.
        let time = BackgroundTime("hera.health")
        Task {
            defer { time.end() }
            // New sleep in the morning is waited for.
            try? await Task.sleep(for: .seconds(isNightOpen() ? 0.5 : 2))
            let batch = pending
            pending = []
            // iOS only gives Hera a short time in the background.
            let limit = Task {
                try? await Task.sleep(for: .seconds(20))
                batch.forEach { $0.done() }
            }
            await refresh(since: batch.map { $0.moment }.max() ?? Date())
            batch.forEach { $0.done() }
            limit.cancel()
            // Somebody who has just got up often picks up the iPhone a moment later, and then the night is read at once.
            while phase == .waitingForUnlock, isNightOpen(), !time.isOver {
                try? await Task.sleep(for: .seconds(1))
                if newest == nil, UIApplication.shared.isProtectedDataAvailable { await refresh() }
            }
            await newest?.value
        }
    }

    /// Registered in the app's `init`; the system runs it when the phone rests. `isLong`: on the charger, for minutes.
    static func registerBackgroundTasks(_ run: @escaping @MainActor (_ isLong: Bool) async -> Void) {
        for id in [refreshTask, historyTask] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
                let finish = OnceOnly { task.setTaskCompleted(success: $0) }
                MainActor.assumeIsolated {
                    let work = Task { @MainActor in
                        await run(id == historyTask)
                        finish()
                    }
                    // Whoever doesn't answer in time is closed by iOS. What was reached is saved.
                    task.expirationHandler = {
                        work.cancel()
                        finish(false)
                    }
                }
            }
        }
    }

    /// Has to be asked for again each time. `needsLong`: a part of the past still has to be read or calculated.
    static func scheduleBackgroundTasks(needsLong: Bool, next: Date) {
        let refresh = BGAppRefreshTaskRequest(identifier: refreshTask)
        refresh.earliestBeginDate = next
        submit(refresh)
        guard needsLong else { return BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: historyTask) }
        let history = BGProcessingTaskRequest(identifier: historyTask)
        history.requiresExternalPower = true
        history.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        submit(history)
    }

    private static func submit(_ request: BGTaskRequest) {
        do { try BGTaskScheduler.shared.submit(request) } catch {
            AppLog.notice("Background work isn't possible: \(error.localizedDescription)", category: "health")
        }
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

/// Keeps Hera running for a few more seconds after iOS would have stopped her.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    /// iOS wants it back, or never gave any.
    var isOver: Bool { id == .invalid }

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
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
