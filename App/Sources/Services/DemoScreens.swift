import SwiftUI
import BinisoftKit
import HeraCore

/// The names behind `-DemoScreen`, for the pictures CI takes. "settings:claude" and "metric:weight" open a page further down.
extension AppModel {
    func openDemoScreen(_ name: String) {
        if let place = circle.demoPlace(name) { return open(place) }
        let parts = name.split(separator: ":", maxSplits: 1).map(String.init)
        let detail = parts.count > 1 ? parts[1] : nil
        switch parts.first ?? name {
        case "journal": show(.journal)
        case "fitness": show(.fitness)
        case "biology": show(.biology)
        case "create": sheet = .create
        case "metrics": open(.allMetrics)
        case "metric": if let metric = detail.flatMap(MetricID.init(rawValue:)) { open(.metric(metric)) }
        case "strain": open(.metric(.strain))
        case "recovery": open(.metric(.recovery))
        case "sleep": open(.metric(.sleepScore))
        case "stress": open(.metric(.stress))
        case "energy": open(.metric(.energy))
        case "healthscore": open(.metric(.healthScore))
        case "healthpart": open(.healthPart(detail.flatMap(StandingPartID.init(rawValue:)) ?? .fitness))
        case "soulscore": open(.metric(.soulScore))
        case "nutrition": open(.metric(.nutrition))
        case "hrv": open(.metric(.hrv))
        case "bioage": show(.biology); open(.metric(.biologicalAge))
        case "confidence": show(.biology); open(.confidence)
        case "contributor": openDemoContributor(detail ?? "sleepDuration")
        case "smoking": openDemoContributor("smoking")
        case "biomarkers": show(.biology); open(.biomarkers)
        case "biomarker": show(.biology); open(.biomarker(detail ?? "ldl"))
        case "labreport": show(.biology); if let report = store.labReports.first { open(.labReport(report.id)) }
        case "programs": show(.fitness); open(.programs)
        case "program": openDemoProgram(isGoingOn: true)
        case "newprogram": openDemoProgram(isGoingOn: false)
        case "workouts": show(.fitness); open(.workouts)
        case "workout": openDemoWorkout()
        case "session": openDemoSession(detail)
        case "goal": sheet = .goal(key: nil)
        case "insights": show(.journal); open(.insights)
        case "experiment": show(.journal); sheet = .experiment(key: detail == "new" ? nil : store.experiments.first?.key)
        case "factor": show(.journal); sheet = .journalFactor(id: detail)
        case "journalsetup": show(.journal); sheet = .journalSetup
        case "apps": open(.apps)
        case "guide": open(detail == "bloodtest" ? .guideTopic(.bloodTest) : .guide)
        case "buddy": sheet = .buddy(question: detail == "why" ? tr("Why is my recovery like this?", "Warum ist meine Erholung so?") : nil)
        case "import": sheet = .importData(detail.map { ImportStart.prompt($0) } ?? .choose)
        case "settings": sheet = .settings
        case "profile": open(.profile)
        case "sleepnote": sheet = .sleepNote(day)
        case "questionnaire": sheet = .questionnaire
        case "welcome": sheet = .welcome
        case "checkin": sheet = .checkIn
        case "daypicker": sheet = .dayPicker
        case "arrange": sheet = .arrangeHome
        case "measurement": sheet = .newMeasurement(detail.flatMap(MetricID.init(rawValue:)))
        case "labscan": sheet = .labScan
        case "work": showDemoWork(detail ?? "")
        #if DEBUG
        case "charts": sheet = .demoCharts
        #endif
        #if DEBUG && os(iOS)
        case "widgets": sheet = .demoWidgets
        #endif
        default: break
        }
    }

    /// The sign in the bar, which nothing brings up in the demo. "work:history-open" shows what is behind it too.
    private func showDemoWork(_ name: String) {
        let parts = name.split(separator: "-")
        let work: HeraWork? = switch parts.first {
        case "reading": .reading
        case "history": .history(done: 42, total: 100)
        case "calculating": .calculating(0.3)
        case "lock": .waitingForUnlock
        case "failed": .readingFailed
        case "news": .news(.update)
        default: nil
        }
        if let work { workSignal.show(demo: work, opens: parts.last == "open") }
    }

    private func openDemoProgram(isGoingOn: Bool) {
        show(.fitness)
        if let stored = store.programs.first(where: { $0.isGoingOn == isGoingOn }) { open(.program(key: stored.id)) }
    }

    /// A quiet session, or with "training" one with rounds.
    private func openDemoSession(_ kind: String?) {
        let items = store.programs.flatMap(\.program.items).filter { $0.kind == .session && !$0.steps.isEmpty }
        if let item = items.first(where: { $0.isCalm == (kind != "training") }) { sheet = .session(.item(item)) }
    }

    /// Workouts are only known once the values are worked out.
    private func openDemoWorkout() {
        show(.fitness)
        Task {
            for _ in 0..<100 where health.isPreparing { try? await Task.sleep(for: .milliseconds(200)) }
            let last = health.records.values.sorted { $0.day > $1.day }.lazy.compactMap(\.workouts.last).first
            if let last { open(.workout(last.id)) }
        }
    }

    /// A value of the Biological Age with the chips of its group, by the id of its row.
    private func openDemoContributor(_ id: String) {
        show(.biology)
        Task {
            for _ in 0..<100 where health.isPreparing { try? await Task.sleep(for: .milliseconds(200)) }
            guard let result = health.bioAge.result(on: day), let row = result.allRows.first(where: { $0.id == id }) else { return }
            open(row.place(in: result))
        }
    }

    /// "claude" of "settings:claude".
    static var demoSettingsPage: String? {
        let launch = LaunchOptions.current
        guard launch.isDemo, let screen = launch.screen, screen.hasPrefix("settings:") else { return nil }
        return String(screen.dropFirst("settings:".count))
    }
}

extension AppModel {
    /// "biology:share" shows the picture of the Biological Age as it is before sharing.
    static var opensBioAgePicture: Bool { LaunchOptions.current.isDemo && LaunchOptions.current.screen == "biology:share" }

    /// "labscan:review" reads a made-up report with a name Hera has to match, one she doesn't know and one doubtful number.
    static var demoLabText: String? {
        guard LaunchOptions.current.isDemo, LaunchOptions.current.screen == "labscan:review" else { return nil }
        let day = DayKey(Date()) - 3
        return """
            Abnahme: \(day.text)
            Leukozyten 6,1 G/l 4,0-10,0
            Hämoglobin 14,8 g/dl 13,5-17,5
            Kalium i.S. 4,2 mmol/l 3,5-5,1
            Vit. D3 (25-OH) 31 ng/ml 30-100
            Transferrinsätt. 28 % 16-45
            Kreatinin 0.9l mg/dl 0,7-1,2
            Musterase 30 U/l <53
            """
    }
}

/// One page of the settings, opened directly for a picture.
struct DemoSettingsPage: View {
    let name: String

    var body: some View {
        switch name {
        case "claude": ClaudeSettingsView()
        case "consent": ClaudeConsentView()
        case "sent": SentDataView()
        case "buddy": BuddySettingsView()
        case "voice": VoiceSettingsView()
        case "health": HealthSettingsView()
        case "person": PersonSettingsView()
        case "sleep": SleepSettingsView()
        case "food": FoodSettingsView()
        case "link": LinkSettingsView()
        case "export": ExportSettingsView()
        case "erase": EraseSettingsView()
        case "reminders": ReminderSettingsView()
        #if os(iOS)
        case "morning": MorningSettingsView()
        #endif
        case "devices": DeviceTipsView()
        case "places": DataPlacesView()
        default: TrashView()
        }
    }
}

/// Pushes the page named in `-DemoScreen settings:<page>`.
struct DemoSettingsOpener: ViewModifier {
    @State private var isOpen = false

    func body(content: Content) -> some View {
        if let page = AppModel.demoSettingsPage {
            content
                .navigationDestination(isPresented: $isOpen) { DemoSettingsPage(name: page) }
                .task { isOpen = true }
        } else {
            content
        }
    }
}

/// `-DemoScroll 2` shows a page two screens further down. Does nothing without that argument.
struct DemoScroll: ViewModifier {
    private static let screens = LaunchOptions.current.isDemo ? UserDefaults.standard.double(forKey: "DemoScroll") : 0
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        if Self.screens > 0 {
            content
                .scrollPosition($position)
                .task {
                    // Twice, because lazy rows only get their real height on the way down.
                    for wait in [2.5, 1.0] {
                        try? await Task.sleep(for: .seconds(wait))
                        position.scrollTo(y: Self.screens * 600)
                    }
                }
        } else {
            content
        }
    }
}

/// The same for a form, which only scrolls to one of its rows: `-DemoScroll 1` goes to the first of `stops`, and so on.
struct DemoFormScroll: ViewModifier {
    let stops: [String]

    func body(content: Content) -> some View {
        let screens = LaunchOptions.current.isDemo ? UserDefaults.standard.integer(forKey: "DemoScroll") : 0
        if screens > 0, let stop = stops.prefix(screens).last {
            ScrollViewReader { form in
                content.task {
                    try? await Task.sleep(for: .seconds(2.5))
                    form.scrollTo(stop, anchor: .top)
                }
            }
        } else {
            content
        }
    }
}

/// `-Demo -DemoAppearance dark` (or `light`), for the pictures of the Mac: a script can't switch the whole Mac over. It counts as if it
/// had been chosen in the settings, but only for this run. Nothing is stored, and a choice made in the settings of this device comes first.
enum DemoAppearance {
    static func apply() {
        let stored = UserDefaults.standard
        guard LaunchOptions.current.isDemo, let look = stored.string(forKey: "DemoAppearance").flatMap(Appearance.init(rawValue:)) else { return }
        stored.register(defaults: [Appearance.storageKey: look.rawValue])
    }
}
