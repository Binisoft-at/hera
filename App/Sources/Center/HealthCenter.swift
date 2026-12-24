import Foundation
import SwiftData
import SwiftUI
import BinisoftKit
import HeraCore

/// Everything calculated, ready to show. Pages only read from here; `DayCalculator` does the work in the background.
@MainActor
@Observable
final class HealthCenter {
    enum Phase: Equatable {
        /// Reading what is stored.
        case starting
        case ready
    }

    private(set) var phase = Phase.starting
    private(set) var isCalculating = false
    /// 0…1 while the whole history is calculated.
    private(set) var progress: Double?
    /// Results by day: the newest six weeks and every day that was looked at.
    private(set) var records: [DayKey: DayRecord] = [:]
    var series: [MetricID: MetricSeries] = [:]
    private(set) var bioAge: [BioAgeResult] = []
    /// The Health Score of the last weeks. nil until it was worked out once.
    var standing: HealthHistory?
    private(set) var tonight = TonightPlan()
    private(set) var insights: InsightRun?
    /// A search for patterns is planned or runs.
    private(set) var isSearchingPatterns = false
    /// It really runs. Before that it only waits for a quiet moment, which is no work and has no sign.
    private(set) var isComparingDays = false
    /// The other Binisoft apps: when each last wrote, and what couldn't be read.
    var apps = AppsState()
    private(set) var span: ClosedRange<DayKey>?
    /// Why earlier scores have changed, until the person has seen it.
    private(set) var changedScores: FullRunReason?
    private static let changedScoresKey = "calculation.changedScores"
    /// The same before everything has been calculated again. Until then nothing has changed yet.
    @ObservationIgnored private var changesScores: FullRunReason?
    /// The last calculation broke off with an error.
    private(set) var hasFailed = false
    /// Counts up with every new result, so pages can animate and caches notice.
    var version = 0
    /// When the person last changed something the scores stand on. The watch calculates the night with it too.
    @ObservationIgnored private(set) var personChangedAt: Date?

    let isDemo: Bool
    /// The Mac shows what the iPhone calculated; it has no Apple Health and never calculates itself.
    let isMirror: Bool
    #if os(iOS)
    /// nil in demos and on the tour's practice page.
    let sync: HealthSync?
    #endif

    @ObservationIgnored let archive: any DayStore
    @ObservationIgnored let store: HeraStore
    @ObservationIgnored let calculator: DayCalculator
    /// nil in demos.
    @ObservationIgnored let realArchive: Archive?
    @ObservationIgnored var onResult: (() -> Void)?
    /// Everything that was wanted has been calculated. In the background Hera waits for this before iOS may stop her again.
    @ObservationIgnored var onSettled: (() async -> Void)?

    // One run at a time; what is asked meanwhile is combined into the next one.
    @ObservationIgnored private var wanted: Wanted?
    @ObservationIgnored private var worker: Task<Void, Never>?
    /// What the worker is calculating right now.
    @ObservationIgnored private var running: Wanted?
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var patternTask: Task<Void, Never>?
    @ObservationIgnored private var patternSearch = 0
    @ObservationIgnored private var loading: Set<DayKey> = []
    @ObservationIgnored var serenaLook: Task<Void, Never>?

    private struct Wanted {
        var from: DayKey?
        var isFull = false
        var corrects = false
    }

    /// Records kept in memory besides the newest ones.
    private static let cacheLimit = 180

    init(container: ModelContainer, store: HeraStore, isDemo: Bool) {
        self.store = store
        self.isDemo = isDemo
        isMirror = PlatformInfo.isMac && !isDemo
        if isDemo {
            let demo = DemoWorld.shared
            archive = MemoryDayStore(days: demo.health.days, files: demo.files)
            realArchive = nil
        } else {
            let real = Archive.inBackground(container)
            archive = real
            realArchive = real
        }
        calculator = DayCalculator(store: archive)
        #if os(iOS)
        sync = realArchive.map { HealthSync(archive: $0) }
        #endif
    }

    // MARK: Start

    /// Shows what is stored, then brings it up to date.
    func start() async {
        await open()
        #if os(iOS)
        await sync?.refresh()
        #endif
    }

    /// iOS can start Hera for new values from Apple Health, for work in the background or because somebody opens her, and all of them
    /// need what is stored. Whoever comes first opens it, the others wait.
    private func open() async {
        if opening == nil { opening = Task { await readAndShow() } }
        await opening?.value
    }

    private func readAndShow() async {
        if usesDemoCache, let demo = DemoCache.load(today: DayKey(Date())) { return show(demo) }
        await readStored()
        // A run follows in every case, so nobody reads "no data" in the moment before it.
        isCalculating = !isMirror
        phase = .ready
        version += 1
        onResult?()
        guard !isMirror else { return }
        await scanApps()
        guard !isDemo else {
            try? await DemoWorld.shared.deliver(to: archive)
            return recalculate(from: nil)
        }
        let today = DayKey(Date())
        if let reason = try? await calculator.fullRunReason(store.inputs(sources: apps.sources)) {
            changesScores = reason
            try? await calculator.postpone(from: nil)
        }
        // The newest days first would put new numbers next to old ones that were calculated differently.
        if changesScores == .update, canCalculateAll { return recalculate(from: nil) }
        // Together with what was changed while the stored values were still being read.
        recalculate(from: min(wanted?.from ?? today, today - 1))
        await makeUp()
    }

    /// Launched with `-Demo` for screenshots. The tour's practice page always calculates by itself.
    private var usesDemoCache: Bool { isDemo && LaunchOptions.current.isDemo }

    private func show(_ demo: DemoCache) {
        for record in demo.records { records[record.day] = record }
        (series, bioAge, standing, tonight, insights) = (demo.series, demo.bioAge, demo.standing, demo.tonight, demo.insights)
        phase = .ready
        version += 1
        onResult?()
    }

    private func saveDemo() {
        guard usesDemoCache else { return }
        let today = DayKey(Date())
        let demo = DemoCache(stamp: DemoCache.stamp(today: today), records: Array(records.values), series: series, bioAge: bioAge, standing: standing,
                             tonight: tonight, insights: insights)
        Task.detached(priority: .utility) { demo.save() }
    }

    /// Nothing can be shown yet, because the values are still being read or worked out for the first time.
    var isPreparing: Bool { phase == .starting || isFirstLook || (isCalculating && series.isEmpty) }

    /// Apple Health is being read for the first time, so an empty page says nothing yet. Whoever has everything read again keeps the numbers.
    var isFirstLook: Bool {
        #if os(iOS)
        sync?.isFirstLook == true && records.values.allSatisfy(\.isEmpty)
        #else
        false
        #endif
    }

    /// Earlier days are still coming in, and with them values that seem to be missing.
    var isReadingPast: Bool {
        #if os(iOS)
        sync?.past != nil
        #else
        false
        #endif
    }

    func setChangedScores(_ reason: FullRunReason?) {
        changedScores = reason
        UserDefaults.standard.set(reason?.rawValue, forKey: Self.changedScoresKey)
    }

    func hasSeenChangedScores() { setChangedScores(nil) }

    private func readStored() async {
        let today = DayKey(Date())
        #if DEBUG
        if let realArchive, await !realArchive.isInBackground { AppLog.warning("The archive works on the main thread", category: "store") }
        #endif
        if let stored = try? await archive.records(from: today - DayCalculator.keptRecords, to: today) {
            for record in stored { records[record.day] = record }
        }
        series = (try? await archive.allSeries()) ?? [:]
        bioAge = (try? await archive.bioAge()) ?? []
        standing = (try? await archive.cached(HealthHistory.key)).flatMap { try? JSONDecoder().decode(HealthHistory.self, from: $0) }
        insights = await calculator.lastInsights()
        span = try? await archive.healthSpan()
        guard !isDemo else { return }
        apps.load()
        rememberApps()
        changedScores = UserDefaults.standard.string(forKey: Self.changedScoresKey).flatMap { FullRunReason(rawValue: $0) }
    }

    /// Mac: the iPhone sent something new.
    func reloadCopies(startedOver: Bool) async {
        if startedOver { records = [:] }
        loading = []
        await readStored()
        version += 1
        onResult?()
    }

    /// Coming back to the app: new values from Apple Health and the other apps, and "now" has moved on.
    func refresh() async {
        guard !isDemo, !isMirror else { return }
        if phase == .ready {
            await scanApps()
            recalculate(from: DayKey(Date()) - 1)
        } else {
            // Opening does the same.
            await open()
        }
        #if os(iOS)
        // Right after the launch the first reading is still running, and one is enough.
        await sync?.refresh(since: Date(timeIntervalSinceNow: -3))
        #endif
        await makeUp()
    }

    /// True once the person has decided about Apple Health (or there is none on this device).
    var hasBeenAsked: Bool {
        #if os(iOS)
        guard let sync else { return true }
        return sync.phase == .unavailable || sync.hasAccessBeenAsked
        #else
        return true
        #endif
    }

    #if os(iOS)
    /// Before the app has finished launching: Apple Health starts Hera in the background and expects her to listen right away.
    func listen() {
        guard let sync else { return }
        sync.isNightOpen = { [weak self] in
            guard let self else { return false }
            guard let night = records[DayKey(Date())]?.night else { return true }
            return Date().timeIntervalSince(night.wokeUp) < 3 * 3_600
        }
        sync.onNewDays = { [weak self] first in
            guard let self else { return }
            await open()
            span = try? await archive.healthSpan()
            recalculate(from: first)
            // The whole past takes minutes, and nobody has to wait for that.
            if running?.isFull != true, wanted?.isFull != true { await worker?.value }
        }
        sync.onPast = { [weak self] isComplete in
            guard let self else { return }
            // This note survives when Hera is closed before everything is there and calculated.
            guard isComplete else { try? await calculator.postpone(from: nil); return }
            await open()
            span = try? await archive.healthSpan()
            await makeUp()
            await worker?.value
        }
        sync.onProfile = { [weak self] reader in
            guard let self else { return }
            let health = await reader.profile(merging: Profile())
            store.updatePerson { $0.take(fromHealth: health) }
            await reader.followGlucoseUnit()
        }
        sync.startListening()
        SerenaSignal.start()
        NotificationCenter.default.addObserver(forName: SerenaSignal.arrived, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.readSerena()
                // Her alarm may have been stopped without anything to calculate yet.
                if self.worker == nil { await self.onSettled?() }
            }
        }
        SisterSignal.start { [weak self] in await self?.readSisters() }
    }

    /// Asks iOS for time while nobody uses Hera.
    func planBackgroundWork() {
        guard let sync, sync.hasAccessBeenAsked else { return }
        HealthSync.scheduleBackgroundTasks(needsLong: sync.hasOpenHistory || isCalculating,
                                           next: WakeHabit.nextLook(self[.wakeTime], alarm: MorningCenter.wake?.nextAlarm,
                                                                    isNightKnown: records[DayKey(Date())]?.night != nil, now: Date()))
    }

    /// iOS gives Hera time while nobody uses her: seconds, or with `isLong` minutes on the charger.
    func workInBackground(isLong: Bool) async {
        sync?.isResting = isLong
        await withTaskCancellationHandler {
            await refresh()
            guard isLong else { return }
            await sync?.finishHistory()
            await worker?.value
        } onCancel: {
            Task { @MainActor in self.sync?.isResting = false }
        }
        sync?.isResting = false
    }
    #endif

    /// Calculates what was left open: Hera was closed in the middle, or the past has only arrived now.
    private func makeUp() async {
        // Perhaps it is just being done.
        if running != nil { await worker?.value }
        guard canCalculateAll, let open = await calculator.openWork() else { return }
        recalculate(from: open.from)
    }

    /// The whole past takes minutes, and it only makes sense once all of it has been read.
    private var canCalculateAll: Bool {
        #if os(iOS)
        if let sync { return !sync.hasOpenHistory && sync.hasTime }
        #endif
        return true
    }

    // MARK: Reading

    var today: DayRecord? { records[DayKey(Date())] ?? records.values.max { $0.day < $1.day } }

    /// The results of a day. nil while they are read from the archive; the page updates by itself.
    func record(_ day: DayKey) -> DayRecord? {
        if let known = records[day] { return known }
        guard phase == .ready, !loading.contains(day), day <= DayKey(Date()) else { return nil }
        loading.insert(day)
        Task {
            var found: [DayRecord] = [], asked: Int
            // A run that ended in the meantime has changed them.
            repeat {
                asked = version
                found = (try? await archive.records(from: day - 7, to: day + 7)) ?? []
            } while asked != version
            if records.count > Self.cacheLimit {
                let keep = DayKey(Date()) - DayCalculator.keptRecords
                records = records.filter { $0.key >= keep }
            }
            for record in found where records[record.day] == nil { records[record.day] = record }
            // A day without anything stays in the list, so it isn't asked again with every redraw.
            if records[day] != nil { loading.remove(day) }
        }
        return nil
    }

    /// The minutes of a day, for the charts on detail pages.
    /// Waits until the day is read, for callers that can't redraw.
    func loadedRecord(_ day: DayKey) async -> DayRecord? {
        if let known = records[day] { return known }
        return try? await archive.records(from: day, to: day).first
    }

    func healthDay(_ day: DayKey) async -> HealthDay? { try? await archive.healthDays(from: day, to: day).first }

    subscript(metric: MetricID) -> MetricSeries { series[metric] ?? MetricSeries() }

    var currentBioAge: BioAgeResult? { bioAge.last }

    /// The newest way of calculating the sleep score among the nights from Serena. nil when none of them is hers. The Mac knows it too.
    var serenasFormula: Int? { records.values.compactMap { $0.night?.serena?.formula }.max() }

    // MARK: Calculating

    /// Called for everything the person changes.
    func personChanged(_ change: DataChange) {
        guard !isMirror else { onResult?(); return }
        if change.isFull || change.from != nil { personChangedAt = Date() }
        if change.isFull {
            recalculate(from: nil)
        } else if let from = change.from {
            recalculate(from: from, corrects: true)
        } else if change.touchesStanding {
            // With the days it is worked out anyway.
            refreshStanding()
        }
        if change.touchesPatterns { searchPatterns(after: .seconds(4)) }
        if change == .display || change == .plans { onResult?() }
    }

    /// nil = the whole history.
    func recalculate(from day: DayKey?, corrects: Bool = false) {
        guard !isMirror else { return }
        var next = wanted ?? Wanted(from: day)
        if let day { next.from = min(next.from ?? day, day) } else { next.isFull = true }
        next.corrects = next.corrects || corrects
        wanted = next
        guard phase == .ready, worker == nil else { return }
        isCalculating = true
        worker = Task { [weak self] in
            // Several quick taps become one run.
            try? await Task.sleep(for: .milliseconds(250))
            repeat {
                while let self, self.wanted != nil {
                    self.isCalculating = true
                    // Also in the background: what Serena has written since then belongs to the same run.
                    await self.readSerena()
                    await self.readSisters()
                    guard let job = self.wanted else { break }
                    self.wanted = nil
                    self.running = job
                    await self.run(job)
                    self.running = nil
                }
                self?.isCalculating = false
                await self?.onSettled?()
                // Whoever waits for this task also waits for what has come in the meantime.
            } while self?.wanted != nil && !Task.isCancelled
            self?.worker = nil
            if self?.wanted != nil { self?.recalculate(from: self?.wanted?.from) }
        }
    }

    private func run(_ job: Wanted) async {
        defer { progress = nil }
        if job.isFull { progress = 0 }
        let inputs = store.inputs(sources: apps.sources), started = Date()
        do {
            let result = try await calculator.run(from: job.isFull ? nil : job.from, inputs: inputs, corrects: job.corrects) { [weak self] share in
                guard job.isFull else { return }
                Task { @MainActor in
                    // One that comes late must not bring the bar back.
                    guard let self, self.progress != nil else { return }
                    self.progress = share
                }
            }
            let earlier = await lookedAt(result)
            guard !Task.isCancelled else { return }
            records = records.filter { !result.isFull && !result.range.contains($0.key) }
            for record in earlier + result.records { records[record.day] = record }
            loading = result.isFull ? [] : loading.filter { !result.range.contains($0) }
            series = result.series
            bioAge = result.bioAge
            standing = result.health
            tonight = result.tonight
            hasFailed = false
            version += 1
            let seconds = Date().timeIntervalSince(started)
            AppLog.info("Calculated \(result.range.upperBound - result.range.lowerBound + 1) days in \(String(format: "%.1f", seconds)) s", category: "scores")
            if job.isFull, let reason = changesScores {
                changesScores = nil
                if reason.notice != nil { setChangedScores(reason) }
            }
            onResult?()
            saveDemo()
            // Patterns found with the earlier scores don't fit to the new ones.
            if job.isFull || insights?.today != inputs.today { searchPatterns(after: .seconds(2)) }
        } catch is CancellationError {
            AppLog.notice("A calculation was interrupted", category: "scores")
        } catch {
            hasFailed = true
            AppLog.error("The scores couldn't be calculated: \(error.localizedDescription)", category: "scores")
        }
    }

    /// A run only hands back the newest days. Older ones that are in memory have changed as well.
    private func lookedAt(_ result: CalculationResult) async -> [DayRecord] {
        let fresh = Set(result.records.map(\.day))
        var found: [DayRecord] = []
        for stretch in records.keys.filter({ result.range.contains($0) && !fresh.contains($0) }).stretches(longest: 31) {
            found += (try? await archive.records(from: stretch.lowerBound, to: stretch.upperBound)) ?? []
        }
        return found
    }

    /// Links between habits and results, once things have been quiet for a moment.
    func searchPatterns(after delay: Duration) {
        guard !isMirror else { return }
        patternTask?.cancel()
        patternSearch += 1
        let number = patternSearch
        isSearchingPatterns = true
        isComparingDays = false
        patternTask = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            // A newer search that is already waiting says itself when it is done.
            defer {
                if number == patternSearch {
                    isSearchingPatterns = false
                    isComparingDays = false
                }
            }
            isComparingDays = true
            let settings = isDemo ? InsightSettings(shuffles: 299) : InsightSettings()
            if let run = try? await calculator.insights(store.inputs(sources: apps.sources), factors: store.patternFactors, series: series, settings: settings),
               !Task.isCancelled {
                insights = isDemo ? DemoWorld.known(run) : run
                onResult?()
                saveDemo()
            }
        }
    }

    // MARK: Other Binisoft apps

    /// Reads what the other apps wrote into the shared folder since the last look.
    func scanApps() async {
        guard !isDemo, let realArchive, let root = AppsState.folder else { return }
        await readSerena()
        await readSisters()
        let known = (try? await realArchive.hasFiles()) == false ? [:] : apps.seen
        let scan = await Task.detached(priority: .utility) { ExchangeFolders.scan(root: root, known: known, ownFolder: AppInfo.name) }.value
        defer { rememberApps() }
        guard !scan.files.isEmpty else { return apps.take(scan) }
        do {
            try await realArchive.store(files: scan.files)
            // Only now: what couldn't be saved has to be read again.
            apps.take(scan)
            AppLog.info("Other apps: \(scan.files.count) new day files", category: "apps")
            if let first = scan.files.compactMap({ DayKey($0.day) }).min() { recalculate(from: first) }
        } catch {
            AppLog.error("Day files couldn't be saved: \(error.localizedDescription)", category: "apps")
        }
    }

    /// From now on Hera may name them. Some only leave their scores. On the Mac only Serena's nights tell that she is there.
    func rememberApps() {
        var known = Set(SiblingApp.allCases.filter { apps.isConnected($0) || SisterInbox.shared.looks[$0]?.writtenAt != nil })
        if serenasFormula != nil { known.insert(.serena) }
        SiblingApps.remember(known)
    }

    /// Takes over Serena's sleep numbers when her file has changed, and asks for the calculation they need. One look after the other.
    func readSerena() async {
        guard !isDemo, !isMirror, let root = AppsState.folder else { return }
        let before = serenaLook
        let look = Task {
            await before?.value
            await takeSerena(from: root)
        }
        serenaLook = look
        await look.value
    }

    private func takeSerena(from root: URL) async {
        guard !isSerenaPaused, let look = try? await calculator.readSerena(in: root) else { return }
        apps.take(look)
        rememberApps()
        guard let first = look.changedFrom else { return }
        AppLog.info("Serena's sleep numbers have changed", category: "apps")
        // The newest days don't wait until the whole past can be calculated.
        recalculate(from: first)
        guard look.isNewSource, let reason = try? await calculator.fullRunReason(store.inputs(sources: apps.sources)) else { return }
        changesScores = changesScores ?? reason
        try? await calculator.postpone(from: nil)
        if canCalculateAll { recalculate(from: nil) }
    }

    private static let serenaPausedKey = "hera.serena.paused"

    /// After "Delete health data" Serena's nights would be back at once. They wait until Hera may read Apple Health again.
    var isSerenaPaused: Bool {
        guard UserDefaults.standard.bool(forKey: Self.serenaPausedKey) else { return false }
        guard hasBeenAsked else { return true }
        UserDefaults.standard.removeObject(forKey: Self.serenaPausedKey)
        return false
    }

    /// Forgets what the other apps wrote. Their own data aren't touched, so the files that are still there come back with the next look.
    func eraseAppFiles() async -> Bool {
        do {
            try await realArchive?.eraseAppFiles()
            apps.reset()
            return true
        } catch {
            AppLog.error("Deleting the copies of the other apps failed: \(error.localizedDescription)", category: "store")
            return false
        }
    }

    // MARK: Settings

    /// Settings → "Calculate everything again".
    func recalculateEverything() { recalculate(from: nil) }

    /// Deletes everything read from Apple Health and calculated from it. Apple Health itself isn't touched. Hera doesn't read it again
    /// until the person asks her to. False when that failed.
    func eraseHealthData() async -> Bool {
        // Whatever is still reading or calculating would bring it back.
        #if os(iOS)
        await sync?.forget()
        #endif
        if !isMirror { UserDefaults.standard.set(true, forKey: Self.serenaPausedKey) }
        await serenaLook?.value
        await SisterInbox.shared.reading?.value
        apps.forgetSerena()
        SisterInbox.shared.forget()
        wanted = nil
        worker?.cancel()
        patternTask?.cancel()
        await worker?.value
        await patternTask?.value
        do {
            try await realArchive?.eraseHealthData()
            records = [:]
            loading = []
            series = [:]
            bioAge = []
            standing = nil
            insights = nil
            tonight = TonightPlan()
            span = nil
            hasFailed = false
            changesScores = nil
            setChangedScores(nil)
            version += 1
            WidgetBridge.erase()
            // The buddy and the watch know these numbers too.
            onResult?()
            AppLog.notice("Calculated data was deleted by the person", category: "store")
            return true
        } catch {
            AppLog.error("Deleting failed: \(error.localizedDescription)", category: "store")
            return false
        }
    }
}
