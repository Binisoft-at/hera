import SwiftUI
import SwiftData
import BinisoftKit
import HeraCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct TourRequest: Identifiable {
    let id = UUID()
    let startAt: String?
}

/// App-wide state shared by all windows. The tour's practice page gets its own instance on its own store in memory
/// (`isSandbox`), so nothing done there touches real data.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let mode: StorageMode
    let sync: SyncMonitor
    let toasts: ToastCenter
    let launch: LaunchOptions
    let isSandbox: Bool
    /// Scores, history and everything calculated.
    let health: HealthCenter
    /// The only place that changes what the person entered.
    let store: HeraStore
    let buddy: BuddyCenter
    /// The sign in the bar while Hera is reading or calculating.
    let workSignal = WorkSignal()
    /// The people this person shares with.
    let circle: CircleCenter
    /// What somebody writes down while trying Hera out.
    let testNotes: TestNoteShelf
    let noteSender: TestNoteSender
    /// iPhone ↔ Mac on the local network. nil in demos and on the tour's practice page.
    let macLink: MacLink?
    #if os(iOS)
    @ObservationIgnored let watch = WatchLink()
    /// Notices when somebody is up, and says how the night was.
    let morning: MorningCenter
    #endif
    /// A model is looking up lab tests without a marker (see LabNamer).
    @ObservationIgnored var namingTask: Task<Void, Never>?

    var tab: HeraTab = .home {
        didSet {
            // "+" is a tab only by its looks: it opens the create page and the tab stays where it was.
            guard tab == .add else { return }
            tab = oldValue == .add ? .home : oldValue
            open(.create)
        }
    }
    /// Pages that were opened on top of each tab.
    var paths: [HeraTab: [AppPlace]] = [:]
    /// The day every screen shows. Changed by the day picker or by swiping the rings.
    var day = DayKey(Date())
    var sheet: AppPlace? { didSet { if oldValue != nil, sheet == nil { freeAt = .now + .milliseconds(450) } } }
    /// What the buddy, the widgets and the watch know right now.
    var moment: HeraMoment?
    var tour: TourRequest? { didSet { if oldValue != nil, tour == nil { freeAt = .now + .milliseconds(600) } } }
    /// From when on something new can come up: SwiftUI forgets a sheet while another one is still leaving.
    @ObservationIgnored private var freeAt = ContinuousClock.now
    /// What comes up as soon as the last sheet has gone.
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// Fetching and sending after a calculation.
    @ObservationIgnored private var sharing: Task<Void, Never>?
    /// A link or file that waits until somebody new has been shown around.
    @ObservationIgnored private var waitingLink: Task<Void, Never>?
    /// The practice page's model while the tour is open: menu commands act there.
    var tourModel: AppModel?

    init(container: ModelContainer, mode: StorageMode, launch: LaunchOptions = .current, isSandbox: Bool = false) {
        self.container = container
        self.mode = mode
        self.launch = launch
        self.isSandbox = isSandbox
        sync = SyncMonitor(mode: isSandbox ? .demo : mode, appName: AppInfo.name)
        toasts = ToastCenter()
        store = HeraStore(context: container.mainContext, toasts: toasts)
        let isDemo = isSandbox || mode == .demo
        health = HealthCenter(container: container, store: store, isDemo: isDemo)
        buddy = BuddyCenter(isDemo: isDemo, chats: health.realArchive)
        circle = CircleCenter(isDemo: isDemo)
        testNotes = TestNoteShelf(isDemo: isDemo)
        noteSender = TestNoteSender(isDemo: isDemo)
        macLink = health.realArchive.map { MacLink(archive: $0) }
        #if os(iOS)
        morning = MorningCenter(isDemo: isDemo)
        #endif
        buddy.app = self
        store.onChange = { [weak self] change in self?.changed(change) }
        health.onResult = { [weak self] in
            self?.takeWaitingTicks()
            self?.refreshMoment()
        }
        macLink?.onReceived = { [weak self] startedOver in
            guard let self else { return }
            store.loadPerson()
            store.reload()
            await health.reloadCopies(startedOver: startedOver)
        }
        #if os(iOS)
        morning.app = self
        health.onSettled = { [weak self] in
            await self?.morning.look()
            await self?.sendNight()
            // Weak reception must not hold up the next calculation. In the background iOS stops Hera as soon as this returns.
            self?.sharing = Task { [weak self] in
                await self?.circle.look()
                await self?.circle.send()
                self?.sharing = nil
            }
            while self?.sharing != nil, !Task.isCancelled, UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .milliseconds(300)) }
        }
        #endif
        circle.onFarewell = { [weak self] in
            Task {
                // A page that waits for this person says it itself.
                try? await Task.sleep(for: .seconds(1))
                self?.sayFarewell()
            }
        }
        guard !isSandbox else { return }
        #if os(iOS)
        NotificationDelegate.onMorning = { [weak self] in self?.showToday() }
        endWithoutStore()
        #endif
        followTheClock()
        store.applyGlucoseUnit()
        applyLaunchOptions()
        if !launch.isDemo {
            store.purgeExpired()
            OpenedFiles.tidy()
        }
    }

    /// The database couldn't be opened, and an empty one in memory stands in for it.
    private var isWithoutStore: Bool { if case .memory = mode { true } else { false } }

    #if os(iOS)
    /// iOS may start Hera after a restart before the first unlock, and then the database is still locked. Such a Hera ends as soon as the
    /// device is unlocked and while nobody is looking, so that the next start finds everything.
    private func endWithoutStore() {
        guard isWithoutStore else { return }
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard UIApplication.shared.applicationState == .background else { return }
                AppLog.notice("Ended after the first unlock, because the database couldn't be opened before it", category: "store")
                exit(0)
            }
        }
    }
    #endif

    /// Reads what is stored and brings it up to date. Called once per launch.
    func start() async {
        // First: Hera may have been started by a file somebody sent.
        // Without the real database nobody is loaded, or people would get numbers made from an empty one.
        circle.start(archive: isWithoutStore ? nil : health.realArchive) { [weak self] in self?.circleCard(for: $0) }
        #if os(iOS)
        if !isSandbox, !launch.isDemo {
            WidgetBridge.makeFolder()
            watch.onAction = { [weak self] action in self?.take(action) }
            watch.onNight = { [weak self] night in self?.takeNight(night) }
            watch.onNightNeeded = { [weak self] in Task { await self?.sendNight() } }
            watch.start()
        }
        #endif
        await health.start()
        lookAgainAtLabs()
        if !isSandbox, !launch.isDemo { macLink?.start() }
        await buddy.loadChats()
    }

    /// The app came to the front.
    func becameActive() async {
        guard !isSandbox else { return }
        #if os(iOS)
        morning.opened()
        #endif
        followToday()
        await health.refresh()
        #if os(macOS)
        // Nothing is calculated here, so nobody else notices that time has gone on.
        refreshMoment()
        #endif
        macLink?.start()
        sayFarewell()
        await circle.look()
        await circle.send()
    }

    /// Somebody no longer shares, perhaps since Hera ran in the background. Said once, and only when somebody is looking.
    private func sayFarewell() {
        #if os(iOS)
        guard UIApplication.shared.applicationState == .active else { return }
        #else
        guard NSApplication.shared.isActive else { return }
        #endif
        // The tour covers the whole screen. It says so afterwards.
        guard !isIntroducing else { return }
        let texts = circle.takeFarewells().map(\.text)
        Task {
            for (index, text) in texts.enumerated() {
                // Each one has to be read before the next takes its place.
                if index > 0 { try? await Task.sleep(for: .seconds(2.5)) }
                toasts.show(text, symbol: "person.2.slash")
            }
        }
    }

    /// Midnight or another time zone while Hera is open: "today" is another day then.
    private func followTheClock() {
        var changes = [Notification.Name.NSCalendarDayChanged]
        #if os(iOS)
        changes.append(UIApplication.significantTimeChangeNotification)
        #endif
        for change in changes {
            NotificationCenter.default.addObserver(forName: change, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.becameActive() }
            }
        }
    }

    // MARK: Keeping everything in step

    private func changed(_ change: DataChange) {
        if !isSandbox { store.applyGlucoseUnit() }
        agendas = [:]
        health.personChanged(change)
        refreshMoment()
    }

    @ObservationIgnored private var agendas: [DayKey: Agenda] = [:]
    @ObservationIgnored private var agendaVersion = -1

    /// What the running programs plan for a day.
    func agenda(on day: DayKey) -> Agenda {
        // Read first, so a page that shows the plan follows both.
        let version = health.version, programs = store.runningPrograms
        if version != agendaVersion {
            agendas = [:]
            agendaVersion = version
        }
        if let known = agendas[day] { return known }
        let today = DayKey(Date()), zone = TimeZone.current
        let clock = Agenda.clock(wake: health.series[.wakeTime], bed: health.series[.bedtime], tonight: health.tonight.bedtime, caffeine: health.tonight.caffeine,
                                 workouts: (health.records[day]?.workouts ?? []) + (health.records[today]?.workouts ?? []), today: today, timeZone: zone)
        let values = programs.isEmpty ? [:] : health.series.mapValues { $0.dictionary(from: today - 45, to: today) }
        let agenda = Agenda(programs, on: day, today: today, values: values, modes: store.dayModes.marked(through: today), clock: clock)
        agendas[day] = agenda
        return agenda
    }

    func openQuestions(on day: DayKey) -> Int {
        let progress = journalDay(day).progress
        return progress.asked - progress.answered
    }

    /// Hera's moment, worked out once more. Also when only something the watch shows has changed, such as how much of her the person wants to see.
    func refreshMoment() {
        guard let record = health.today else {
            moment = nil
            buddy.momentChanged()
            #if os(iOS)
            watch.erase()
            #endif
            return
        }
        let today = record.day, agenda = agenda(on: today), zone = TimeZone.current
        let latest = store.labReports.first.map { report -> HeraMoment.Labs in
            let count = store.labHistory.count(in: report.id)
            return HeraMoment.Labs(total: count.compared, outside: count.compared - count.inRange, day: report.day)
        }
        let names = Dictionary(record.workouts.map { ($0.id, workoutName($0)) }) { first, _ in first }
        var new = HeraMoment(record: record, series: health.series, profile: store.person.profile, bedtime: health.tonight.bedtime, caffeine: health.tonight.caffeine,
                             forecast: health.tonight.forecast, plan: agenda.plan(timeZone: zone), questions: watchQuestions(on: journalToday), questionsDay: journalToday,
                             planItems: agenda.snapshotItems(timeZone: zone), openQuestions: openQuestions(on: journalToday), bioAge: health.currentBioAge, labs: latest,
                             health: health.standing, workoutNames: names, now: Date())
        #if os(iOS)
        // Without it "≈" would never go, and the watch couldn't tell whose numbers are newer.
        new.wake = WakeState(record, health: nil, signs: morning.signs(now: new.now))
        new.readAt = health.sync?.freshAt
        #endif
        moment = new
        buddy.momentChanged()
        #if os(iOS)
        guard !isSandbox, !launch.isDemo else { return }
        let snapshot = new.snapshot(persona: buddy.persona, presence: buddy.presence)
        // The watch may know the night while this iPhone hasn't read it yet.
        let before = WidgetBridge.publish(HeraSnapshot.merged(own: WidgetBridge.nightFromWatch, phone: snapshot) ?? snapshot)
        WidgetBridge.publishDay(SisterScoresOut.days(health.records.values, today: today))
        watch.send(snapshot, news: snapshot.news(since: before))
        macLink?.start()
        #endif
    }

    /// George's name for a session he recorded, otherwise the kind of workout.
    func workoutName(_ workout: WorkoutRecord) -> String {
        if let id = workout.georgeSessionID, let session = store.strength.first(where: { $0.id == id }), !session.title.isEmpty { return session.title }
        return workout.title ?? workout.kind.title
    }

    // MARK: Watch

    /// The first questions of the day in a form a watch can ask: yes and no, or one tap more.
    func watchQuestions(on day: DayKey) -> [HeraSnapshot.Question] {
        store.activeFactors.compactMap { factor -> HeraSnapshot.Question? in
            // Somebody who is marked as sick isn't asked again on the wrist.
            let isSick = factor.id == JournalCatalog.sickID && store.dayModes.mode(on: day) == .sick
            let answer = store.journal.answer(factor.id, on: day)?.value ?? (isSick ? JournalValue.yes : nil)
            switch factor.answer {
            case .yesNo:
                return .init(id: factor.id, title: factor.title.text, symbol: factor.symbol, answer: answer.flatMap(factor.stored))
            case .amount(let unit, let step, let start, _, _):
                return .init(id: factor.id, title: factor.title.text, symbol: factor.symbol, step: step, start: start, unit: unit.plural.text, answer: answer.flatMap(factor.stored))
            case .scale, .time: return nil
            }
        }.prefix(8).map { $0 }
    }

    /// Ticks that woke Hera up. Rules can change the plan of a day, so they wait until the values are read; before that, the item may not be found.
    @ObservationIgnored private var waitingTicks: [WatchAction] = []

    private func takeWaitingTicks() {
        guard !waitingTicks.isEmpty, health.phase == .ready else { return }
        let ticks = waitingTicks
        waitingTicks = []
        ticks.forEach(take)
    }

    private func take(_ action: WatchAction) {
        switch action {
        case .answer(let day, let factor, let value, let date):
            guard let factor = store.factors[factor] else { return }
            // An answer given later on the iPhone is newer than one that took hours to arrive.
            if let known = store.journal.ownAnswer(factor.id, on: day), known.changedAt > date { return }
            let said = value.flatMap { factor.value(stored: $0) }
            // So is a kind of day chosen on Home since then.
            if factor.id == JournalCatalog.sickID, store.notes[day]?.overrules(said, from: date) == true { return }
            store.answer(factor, said, on: day, at: date)
        case .mark(let day, let program, let item, let isDone, let date):
            guard health.phase == .ready else { waitingTicks.append(action); return }
            guard let planned = agenda(on: day).item(program: program, snapshotKey: item), planned.takesTick(isDone: isDone, at: date) else { return }
            store.mark(planned, isDone ? planned.ticked(at: date) : nil)
        case .mindful(let start, let end):
            #if os(iOS)
            Task { await health.sync?.saveMindfulSession(DateInterval(start: start, end: end)) }
            #endif
        case .refresh:
            // Whoever looks at the watch wants the numbers of now, not of the last time the iPhone was open.
            guard let known = moment?.now, Date().timeIntervalSince(known) > 300 else { return }
            Task { await health.refresh() }
        }
    }

    /// Where menu commands act: the practice page during the tour, otherwise this model.
    var commandTarget: AppModel { tourModel ?? self }

    var isToday: Bool { day == DayKey(Date()) }

    /// Opens any page or sheet from anywhere. A sheet that is open closes first.
    func open(_ place: AppPlace) {
        guard sheet == nil, place.isPage else { afterSheet { [weak self] in self?.present(place) }; return }
        // A page doesn't have to wait: it comes up behind a sheet that is still leaving.
        opening?.cancel()
        opening = nil
        present(place)
    }

    /// Closes the sheet that is open and goes on once it has left. The last wish counts.
    private func afterSheet(_ extra: Duration = .zero, _ next: @escaping @MainActor () -> Void) {
        opening?.cancel()
        opening = nil
        if sheet != nil { sheet = nil }
        let start = freeAt + extra
        guard start > .now else { next(); return }
        opening = Task { [weak self] in
            try? await Task.sleep(until: start, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.opening = nil
            next()
        }
    }

    private func present(_ place: AppPlace) {
        guard place.isPage else { sheet = place; return }
        guard paths[tab]?.last != place else { return }
        paths[tab, default: []].append(place)
    }

    func path(of tab: HeraTab) -> Binding<[AppPlace]> {
        Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 }
    }

    func move(byDays days: Int) {
        let next = day + days
        guard next <= DayKey(Date()) else { return }
        day = next
    }

    /// Goes to the first page of a tab. An open sheet closes, otherwise the page would come up behind it.
    func show(_ tab: HeraTab) {
        opening?.cancel()
        opening = nil
        if sheet != nil { sheet = nil }
        self.tab = tab
        paths[tab] = []
    }

    /// The message about the night leads to the rings of today.
    private func showToday() {
        day = DayKey(Date())
        show(.home)
    }

    /// The day the journal is about: until 04:00 still the evening before.
    var journalToday: DayKey { JournalAutomatic.day(of: Date()) }

    /// After midnight "today" is a new day. Whoever is writing about the evening stays there.
    func followToday() {
        if tab == .journal, day == journalToday { return }
        if day >= DayKey(Date()) - 1 { day = DayKey(Date()) }
    }

    // MARK: Welcome and tour

    /// Somebody new is being shown around, or is about to be.
    var isIntroducing: Bool { tour != nil || sheet == .welcome || needsWelcome }

    /// The Welcome once after install, the tour at the next start, and the What's new steps after an update that added some.
    func offerIntroduction() async {
        guard !isSandbox, !launch.isDemo else { return }
        if needsWelcome {
            // Links and files wait for it, so it can't be left out: it comes as soon as nothing else is open.
            while tour != nil || sheet != nil || opening != nil {
                guard sheet != .welcome, !Task.isCancelled else { return }
                try? await Task.sleep(for: .milliseconds(400))
            }
            if needsWelcome { open(.welcome) }
            return
        }
        guard tour == nil, sheet == nil, opening == nil, !TourSchedule().stepsToOffer(HeraTour.catalog()).isEmpty else { return }
        tour = TourRequest(startAt: nil)
    }

    /// Replay from Settings or Help → Hera Tour.
    func startTour(at step: String? = nil) {
        // The tour covers the whole screen, which needs a little longer after a sheet.
        afterSheet(.milliseconds(150)) { [weak self] in self?.tour = TourRequest(startAt: step) }
    }

    func finishTour() {
        TourSchedule().markSeen(HeraTour.catalog())
        tour = nil
        tourModel = nil
        sayFarewell()
    }

    // MARK: Links

    /// `hera://…` from widgets and other apps, or a file from "Open in".
    func open(_ url: URL) {
        if openCircle(url) { return }
        waitingLink?.cancel()
        guard isIntroducing else { follow(url); return }
        waitingLink = Task { [weak self] in
            while self?.isIntroducing == true, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            self?.follow(url)
        }
    }

    private func follow(_ url: URL) {
        if url.isFileURL {
            AppLog.info("A file was opened with Hera", category: "import")
            open(AppPlace.importData(.file(url)))
            return
        }
        let parts = [url.host()].compactMap { $0 } + url.pathComponents.filter { $0 != "/" }
        switch parts.first {
        case "home": show(.home)
        case "score": if let kind = parts.dropFirst().first.flatMap(ScoreKind.init(rawValue:)) { open(.metric(kind.metric)) }
        case "metric": if let metric = parts.dropFirst().first.flatMap(MetricID.init(rawValue:)) { open(.metric(metric)) }
        case "journal": show(.journal)
        case "fitness": show(.fitness)
        case "biology": show(.biology)
        case "ask": open(.buddy(question: nil))
        case "programs": open(.programs)
        case "people": open(.circle)
        case "health": open(.metric(.healthScore))
        case "import": open(.importData(.choose))
        default: break
        }
    }

    // MARK: Launch arguments (screenshots in CI)

    /// `-Demo -DemoScreen <name>` opens a screen; `-Tour` / `-TourStep <id>` open the tour.
    private func applyLaunchOptions() {
        if launch.resetTour { TourSchedule().reset() }
        if launch.isDemo, let screen = launch.screen { openDemoScreen(screen) }
        if launch.startTour { startTour(at: launch.tourStep) }
    }
}
