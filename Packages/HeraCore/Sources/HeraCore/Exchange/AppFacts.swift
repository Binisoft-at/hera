import Foundation
import HeraBase

/// The Binisoft apps Hera listens to.
public enum SiblingApp: String, CaseIterable, Codable, Sendable, Identifiable {
    case george, nina, serena, maria, theo, finn, thalia

    public var id: String { rawValue }
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    public var symbol: String {
        switch self {
        case .george: "dumbbell.fill"
        case .nina: "fork.knife"
        case .serena: "moon.zzz.fill"
        case .maria: "leaf.fill"
        case .theo: "checklist"
        case .finn: "eurosign.circle.fill"
        case .thalia: "flag.checkered"
        }
    }

    /// What Hera gets from it.
    public var gives: LocalText {
        switch self {
        case .george: LocalText("Workouts, sets and muscles", "Training, Sätze und Muskeln")
        case .nina: LocalText("Meals, water and weight", "Mahlzeiten, Wasser und Gewicht")
        case .serena: LocalText("Sleep score, sleep, need and debt, evening routine", "Schlafwert, Schlaf, Bedarf und Rückstand, Abendroutine")
        case .maria: LocalText("Meditation, breathing and breaks", "Meditation, Atmung und Pausen")
        case .theo: LocalText("Finished tasks and focused work", "Erledigte Aufgaben und Fokuszeit")
        case .finn: LocalText("Spending by category, only for patterns", "Ausgaben je Kategorie, nur für Muster")
        case .thalia: LocalText("Your big goals", "Deine großen Ziele")
        }
    }
}

/// One day as the other apps see it, already sorted into what Hera uses. nil means "not known", never "zero".
public struct AppFacts: Codable, Hashable, Sendable {
    public struct Workout: Codable, Hashable, Sendable {
        /// Matches `GeorgeSessionID` in Apple Health.
        public var id: UUID?
        public var title: String
        public var end: Date?
        public var hasCardio: Bool
    }

    public struct Calm: Codable, Hashable, Sendable {
        /// "meditation", "breathing", "break", "prayer", "sleep", "routine" …
        public var kind: String
        public var start: Date
    }

    public struct Spending: Codable, Hashable, Sendable {
        public var category: String
        public var title: String
        public var amount: Double
        public var currency: String
    }

    public struct SleepFeeling: Codable, Hashable, Sendable {
        public var hours: Double?
        /// 1…5
        public var quality: Double?
        /// Minutes after midnight.
        public var bedtime: Double?
        public var wakeTime: Double?
        public var habits: [String] = []
    }

    public var day: DayKey
    // Nina
    public var kcal: Double?
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    public var water: Double?
    public var weight: Double?
    /// "logged", "kcal_in_band", "protein_target", "on_plan", "water_target"
    public var foodHabits: [String] = []
    // George
    public var workouts: [Workout] = []
    public var trainingMinutes: Double?
    public var cardioMinutes: Double?
    // Maria
    public var calm: [Calm] = []
    public var mindfulMinutes: Double?
    // Theo
    public var tasksDone: Int?
    /// Tasks finished after 21:00.
    public var lateTasks: Int?
    /// When tasks were finished.
    public var taskTimes: [Date]?
    public var powerHours: Double?
    // Finn
    public var spending: [Spending] = []
    public var isSpendingLogged = false
    // Serena
    public var sleep: SleepFeeling?
    /// Any other figure, by "<app>.<metric>": the newer facts from the orders in docs/SISTER-APPS.md.
    public var extra: [String: Double] = [:]
    /// Apps with a file for this day.
    public var apps: [String] = []

    public init(day: DayKey) { self.day = day }

    /// One hour of focused work is 50 minutes in Theo.
    private static let powerHour = 50.0
    public var focusedMinutes: Double? { powerHours.map { $0 * Self.powerHour } }

    /// Puts the day files of all apps together. Only facts an app recorded itself are used; a number that app got from
    /// Apple Health is skipped, because Hera reads Apple Health directly.
    public static func combine(day: DayKey, files: [ExchangeDayFile], timeZone: TimeZone = .current) -> AppFacts {
        var facts = AppFacts(day: day)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var taken: Set<String> = []
        for file in files where file.day == day.text {
            guard let app = SiblingApp(rawValue: file.source.lowercased()) else { continue }
            if !facts.apps.contains(app.rawValue) { facts.apps.append(app.rawValue) }
            // In the order of the day, so "the latest counts" doesn't depend on how the file is sorted. An id counts once.
            let own = file.facts.filter { $0.isFromApp && taken.insert("\(app.rawValue)|\($0.id)").inserted }.map { (fact: $0, at: $0.date ?? .distantPast) }
                .enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element.fact)
            if app == .theo {
                facts.tasksDone = own.filter { $0.knownKind == .taskDone }.count
                facts.lateTasks = own.filter { fact in
                    guard fact.knownKind == .taskDone, let date = fact.date else { return false }
                    let hour = calendar.component(.hour, from: date)
                    return hour >= 21 || hour < 4
                }.count
                facts.taskTimes = own.filter { $0.knownKind == .taskDone }.compactMap(\.date)
                facts.powerHours = own.filter { $0.knownKind == .powerHours }.compactMap { fact in
                    fact.value.map { fact.unit?.lowercased() == "min" ? $0 / Self.powerHour : $0 }
                }.reduce(0, +)
            }
            for fact in own { facts.take(fact, from: app) }
        }
        facts.markCardio(files.filter { $0.source.lowercased() == SiblingApp.george.rawValue }.flatMap(\.facts))
        return facts
    }

    private mutating func take(_ fact: ExchangeFact, from app: SiblingApp) {
        switch fact.knownKind {
        case .workoutDone where app == .george:
            workouts.append(.init(id: Self.recordID(fact.id), title: fact.title ?? fact.refTitle, end: fact.date, hasCardio: false))
        case .habitDone:
            switch app {
            case .nina: foodHabits.append(fact.ref)
            case .finn: if fact.ref == "logged" { isSpendingLogged = true }
            case .maria: if let start = fact.date { calm.append(.init(kind: fact.ref.replacingOccurrences(of: "kind-", with: ""), start: start)) }
            case .serena: sleep = sleep ?? .init(); sleep?.habits.append(fact.ref)
            default: break
            }
        case .spending where app == .finn:
            if let amount = fact.value { spending.append(.init(category: fact.ref, title: fact.refTitle, amount: amount, currency: fact.currency ?? "EUR")) }
        case .value:
            guard let value = fact.value, value.isFinite, let metric = fact.metric?.lowercased() else { return }
            take(metric, value, from: app)
        default: break
        }
    }

    /// Amounts add up, for everything else the latest value of the day counts.
    private mutating func take(_ metric: String, _ value: Double, from app: SiblingApp) {
        switch (app, metric) {
        case (.nina, "kcal"): kcal = (kcal ?? 0) + value
        case (.nina, "protein_g"): protein = (protein ?? 0) + value
        case (.nina, "carbs_g"): carbs = (carbs ?? 0) + value
        case (.nina, "fat_g"): fat = (fat ?? 0) + value
        case (.nina, "water_ml"): water = (water ?? 0) + value
        case (.nina, "body_weight_kg"): weight = value
        case (.george, "training_min"): trainingMinutes = (trainingMinutes ?? 0) + value
        case (.george, "cardio_min"): cardioMinutes = (cardioMinutes ?? 0) + value
        case (.maria, "mindful_min"): mindfulMinutes = (mindfulMinutes ?? 0) + value
        case (.serena, "sleep_h"): let hours = (sleep?.hours ?? 0) + value; sleep = sleep ?? .init(); sleep?.hours = hours
        case (.serena, "sleep_quality"): sleep = sleep ?? .init(); sleep?.quality = value
        case (.serena, "bedtime"): sleep = sleep ?? .init(); sleep?.bedtime = value
        case (.serena, "wake_time"): sleep = sleep ?? .init(); sleep?.wakeTime = value
        // Money in the bank says nothing about health, so it isn't even kept.
        case (.finn, _): break
        default:
            let key = "\(app.rawValue).\(metric)"
            // Details per record ("session_effort" of two workouts): sums add up, the rest keeps the last one.
            extra[key] = Self.summed.contains(metric) ? (extra[key] ?? 0) + value : value
        }
    }

    private static let summed: Set<String> = ["hard_sets", "volume_kg", "muscle_load", "fiber_g", "sugar_g", "saturated_fat_g",
                                              "sodium_mg", "caffeine_mg", "alcohol_g", "nap_min"]

    private mutating func markCardio(_ facts: [ExchangeFact]) {
        let cardio = Set(facts.filter { $0.isFromApp && $0.knownKind == .cardioDone }.compactMap { Self.recordID($0.id) })
        for index in workouts.indices { if let id = workouts[index].id, cardio.contains(id) { workouts[index].hasCardio = true } }
    }

    /// "wo-<UUID>" → the UUID. Apps write them in upper or lower case.
    static func recordID(_ text: String) -> UUID? {
        guard let dash = text.firstIndex(of: "-") else { return UUID(uuidString: text) }
        return UUID(uuidString: String(text[text.index(after: dash)...].prefix(36)))
    }
}

/// When a missing fact really means zero.
public struct AppCoverage: Sendable {
    private var firstDay: [String: String] = [:]
    private var lastSeen: [String: DayKey] = [:]

    public init(files: [(source: String, day: String)], sources: [(source: String, generatedAt: Date)], timeZone: TimeZone = .current) {
        for file in files {
            let source = file.source.lowercased()
            firstDay[source] = min(firstDay[source] ?? file.day, file.day)
        }
        for item in sources {
            let day = DayKey(item.generatedAt, timeZone: timeZone)
            let source = item.source.lowercased()
            lastSeen[source] = max(lastSeen[source] ?? day, day)
        }
    }

    /// True when the app was in use before that day and has been opened since: then "no fact" means "nothing happened".
    /// Otherwise the day is unknown and stays out of every pattern.
    public func isZeroKnown(_ app: SiblingApp, on day: DayKey) -> Bool {
        guard let first = firstDay[app.rawValue], let last = lastSeen[app.rawValue] else { return false }
        return first <= day.text && last >= day
    }
}
