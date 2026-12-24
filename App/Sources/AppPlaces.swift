import SwiftUI
import HeraCore

enum HeraTab: String, Hashable, CaseIterable {
    case home, journal, fitness, biology, add

    static let pages: [HeraTab] = [.home, .journal, .fitness, .biology]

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

/// Every page and sheet of the app in one place, so any screen, the buddy, a widget and the tour can open any of them with
/// `app.open(…)`. Pages with something to read slide in; forms and choices come up as a sheet.
enum AppPlace: Identifiable, Hashable {
    // Pages
    case metric(MetricID)
    case allMetrics
    case programs
    /// All sessions that can start right away.
    case startSession
    case program(key: String)
    case biomarkers
    case biomarker(String)
    /// A value of the Biological Age, opened from Biology. The chips lead through `among`.
    case contributor(BioPage, among: [BioPage])
    case labReport(UUID)
    case confidence
    case workout(UUID)
    case workouts
    case insights
    case apps
    case guide
    /// One page of the guide, straight from the place it explains.
    case guideTopic(GuideTopic)
    /// One part of the Health Score.
    case healthPart(StandingPartID)
    /// The people this person shares with.
    case circle
    case friend(UUID)
    case profile
    // Sheets
    case create
    /// `isNew`: an empty chat instead of the last one.
    case buddy(question: String?, isNew: Bool = false)
    case importData(ImportStart)
    case settings
    case checkIn
    case dayPicker
    case newMeasurement(MetricID?)
    case journalFactor(id: String?)
    case journalSetup
    case goal(key: String?)
    case experiment(key: String?)
    /// `day` nil = an own session from the library, without a program.
    case session(SessionStart)
    case labScan
    case questionnaire
    case arrangeHome
    case metricGroup(UUID?)
    case welcome
    case invite
    /// `CircleLetter.bytes`
    case letter(Data)
    /// What one person may see.
    case circleChoice(UUID)
    case sleepNote(DayKey)
    #if DEBUG
    /// Only for pictures.
    case demoCharts
    #endif
    #if DEBUG && os(iOS)
    /// Only for pictures.
    case demoWidgets
    #endif

    var id: String { String(describing: self) }

    var isPage: Bool {
        switch self {
        case .metric, .allMetrics, .programs, .program, .biomarkers, .biomarker, .contributor, .labReport, .confidence, .workout, .workouts, .insights, .apps, .guide,
             .guideTopic, .healthPart, .circle, .friend, .profile, .startSession: true
        default: false
        }
    }
}

/// Which session the player opens.
enum SessionStart: Hashable {
    /// `PlannedItem.id` on that day.
    case planned(id: String, day: DayKey)
    /// An own session or one from a program that isn't running.
    case item(ProgramItem)
}

/// What the import page starts with.
enum ImportStart: Hashable {
    case choose
    /// `HeraPrompt.rawValue`
    case prompt(String)
    case text(String)
    case file(URL)
}
