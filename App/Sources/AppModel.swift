import SwiftUI
import SwiftData
import BinisoftKit
import HeraCore

enum HeraTab: String, Hashable, CaseIterable {
    case home, journal, fitness, biology, add

    var title: String {
        switch self {
        case .home: tr("Home", "Start")
        case .journal: "Journal"
        case .fitness: "Fitness"
        case .biology: tr("Biology", "Biologie")
        case .add: tr("Add", "Neu")
        }
    }

    var symbol: String {
        switch self {
        case .home: "heart.fill"
        case .journal: "book.fill"
        case .fitness: "figure.run"
        case .biology: "leaf.fill"
        case .add: "plus"
        }
    }
}

/// Mac and iPad sidebar.
enum SidebarItem: Hashable {
    case tab(HeraTab)
    case programs, metrics, labs, buddy, apps
}

/// Every sheet the app can show, in one place, so any screen, the buddy, a widget link and the tour can open any of them.
enum AppSheet: Identifiable, Hashable {
    case create
    case metric(MetricID)
    case allMetrics
    case buddy(question: String?)
    case importData(ImportStart)
    case settings
    case checkIn
    case dayPicker
    case newMeasurement(MetricID?)
    case journalFactor(id: String?)
    case newGoal
    case newExperiment
    case programs
    case program(key: String)
    case session(program: String, item: String)
    case labScan
    case labReport(UUID)
    case biomarkers
    case biomarker(String)
    case questionnaire
    case confidence
    case workout(UUID)
    case insights
    case apps
    case welcome

    var id: String { String(describing: self) }
}

/// What the import page starts with.
enum ImportStart: Hashable {
    case choose
    case prompt(String)
    case text(String)
    case file(URL)
}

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

    var tab: HeraTab = .home {
        didSet {
            // "+" is a tab only by its looks: it opens the create page and the tab stays where it was.
            guard tab == .add else { return }
            tab = oldValue == .add ? .home : oldValue
            sheet = .create
        }
    }
    var sidebar: SidebarItem? = .tab(.home)
    /// The day every screen shows. Changed by the day picker or by swiping the rings.
    var day = DayKey(Date())
    var sheet: AppSheet?
    /// A second sheet on top of the first, for example "How is this calculated?" from a metric.
    var tour: TourRequest?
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
        health = HealthCenter(container: container, isDemo: isSandbox || mode == .demo)
        store.onChange = { [weak health] change in health?.personChanged(change) }
        guard !isSandbox else { return }
        applyLaunchOptions()
        if !launch.isDemo { store.purgeExpired() }
    }

    /// Where menu commands act: the practice page during the tour, otherwise this model.
    var commandTarget: AppModel { tourModel ?? self }

    var isToday: Bool { day == DayKey(Date()) }

    /// Opens a page from any other page. A sheet that is open closes first.
    func open(_ next: AppSheet) {
        guard sheet != nil else { sheet = next; return }
        sheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            sheet = next
        }
    }

    func show(_ tab: HeraTab) {
        self.tab = tab
        sidebar = .tab(tab)
    }

    /// After midnight "today" is a new day.
    func followToday() {
        if day >= DayKey(Date()) - 1 { day = DayKey(Date()) }
    }

    // MARK: Tour

    /// Opens the tour once after install, and the What's new steps after an update that added some.
    func offerTourIfNeeded() {
        guard !isSandbox, !launch.isDemo, tour == nil, sheet == nil else { return }
        guard !TourSchedule().stepsToOffer(HeraTour.catalog()).isEmpty else { return }
        tour = TourRequest(startAt: nil)
    }

    /// Replay from Settings or Help → Hera Tour.
    func startTour(at step: String? = nil) {
        guard sheet != nil else { tour = TourRequest(startAt: step); return }
        sheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            tour = TourRequest(startAt: step)
        }
    }

    func finishTour() {
        TourSchedule().markSeen(HeraTour.catalog())
        tour = nil
        tourModel = nil
        if !health.hasBeenAsked { sheet = .welcome }
    }

    // MARK: Links

    /// `hera://…` from widgets and other apps, or a file from "Open in".
    func open(_ url: URL) {
        if url.isFileURL {
            AppLog.info("A file was opened with Hera", category: "import")
            open(AppSheet.importData(.file(url)))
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
        case "import": open(.importData(.choose))
        default: break
        }
    }

    // MARK: Launch arguments (screenshots in CI)

    /// `-Demo -DemoScreen <name>` opens a screen; `-Tour` / `-TourStep <id>` open the tour.
    private func applyLaunchOptions() {
        if launch.resetTour { TourSchedule().reset() }
        switch launch.screen {
        case "journal": show(.journal)
        case "fitness": show(.fitness)
        case "biology": show(.biology)
        case "create": sheet = .create
        case "metrics": sheet = .allMetrics
        case "strain": sheet = .metric(.strain)
        case "recovery": sheet = .metric(.recovery)
        case "sleep": sheet = .metric(.sleepScore)
        case "stress": sheet = .metric(.stress)
        case "energy": sheet = .metric(.energy)
        case "nutrition": sheet = .metric(.nutrition)
        case "hrv": sheet = .metric(.hrv)
        case "bioage": sheet = .metric(.biologicalAge)
        case "buddy": sheet = .buddy(question: nil)
        case "import": sheet = .importData(.choose)
        case "settings": sheet = .settings
        case "programs": sheet = .programs
        case "biomarkers": sheet = .biomarkers
        case "confidence": sheet = .confidence
        case "questionnaire": sheet = .questionnaire
        case "insights": sheet = .insights
        case "apps": sheet = .apps
        case "welcome": sheet = .welcome
        case "checkin": sheet = .checkIn
        default: break
        }
        if case .tab(let shown) = sidebar, shown != tab { sidebar = .tab(tab) }
        if launch.startTour { startTour(at: launch.tourStep) }
    }
}
