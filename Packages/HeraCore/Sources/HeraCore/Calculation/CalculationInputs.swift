import Foundation
import HeraBase
import HeraBio
import HeraJournal
import HeraReadiness
import HeraSleep

/// What the person entered, as plain values: collected on the main thread, calculated in the background.
public struct CalculationInputs: Sendable {
    public var person: Person
    /// Own answers only; the measured ones come from the calculation itself.
    public var answers: [JournalAnswer]
    public var customFactors: [JournalFactor]
    public var modes: [DayKey: DayMode]
    public var checkIns: [DayKey: CheckIn]
    /// Values typed in or imported.
    public var measurements: [DayKey: [MetricID: Double]]
    public var strength: [StrengthSession]
    /// When each Binisoft app last wrote something.
    public var sources: [String: Date]
    public var blood: [BioBloodValue]
    public var now: Date
    public var timeZone: TimeZone

    public init(person: Person, answers: [JournalAnswer] = [], customFactors: [JournalFactor] = [], modes: [DayKey: DayMode] = [:],
                checkIns: [DayKey: CheckIn] = [:], measurements: [DayKey: [MetricID: Double]] = [:], strength: [StrengthSession] = [],
                sources: [String: Date] = [:], blood: [BioBloodValue] = [], now: Date = Date(), timeZone: TimeZone = .current) {
        self.person = person
        self.answers = answers
        self.customFactors = customFactors
        self.modes = modes
        self.checkIns = checkIns
        self.measurements = measurements
        self.strength = strength
        self.sources = sources
        self.blood = blood
        self.now = now
        self.timeZone = timeZone
    }

    public var today: DayKey { DayKey(now, timeZone: timeZone) }

    /// The first check-in or gym session. Without Apple Health there would be no day before today otherwise. A wrong year in an
    /// imported file must not make thousands of empty days.
    var firstOwnDay: DayKey? {
        let session = strength.map(\.start).filter(\.timeIntervalSinceReferenceDate.isFinite).min().map { DayKey($0, timeZone: timeZone) }
        return [checkIns.keys.min(), session].compactMap { $0 }.min().map { max($0, today - 15 * 366) }
    }

    /// Numbers of one factor from the person's own answers.
    func numbers(_ factorID: String) -> [DayKey: Double] {
        guard let factor = JournalCatalog.factor(factorID) else { return [:] }
        let book = JournalBook(answers.filter { $0.factorID == factorID })
        return Dictionary(Set(answers.filter { $0.factorID == factorID }.map(\.day)).compactMap { day in
            book.ownAnswer(factorID, on: day).flatMap { factor.number($0.value) }.map { (day, $0) }
        }) { _, new in new }
    }

    /// The answers that are part of a score or of Biological Age. All others are only for the patterns.
    public static let scoredAnswers: Set<String> = ["alcohol", "caffeine", "cigarettes", "vaccination", JournalCatalog.sickID]

    /// Cigarettes per day. "Other nicotine" is counted in times and says nothing about smoking.
    var cigarettes: [DayKey: Double] { numbers("cigarettes") }

    func context(facts: [DayKey: AppFacts], fileDays: [FileDay], frozen: [DayKey: RecoveryDay], nightEnds: [DayKey: Date] = [:],
                 serena: [DayKey: SerenaNight] = [:]) -> DayContext {
        let drinks = numbers("alcohol"), caffeine = numbers("caffeine")
        var measurements = measurements
        // What the person says they drank counts more than what another app wrote to Apple Health.
        for (day, count) in drinks { measurements[day, default: [:]][.alcohol] = count * person.gramsPerDrink }
        for (day, amount) in caffeine { measurements[day, default: [:]][.caffeine] = amount }
        var night: [DayKey: Set<BodyContext>] = [:]
        for (day, count) in drinks where count > 0 { night[day + 1, default: []].insert(.alcohol) }
        for (id, reason) in [("vaccination", BodyContext.vaccination)] {
            for (day, value) in numbers(id) where value > 0 { night[day + 1, default: []].insert(reason) }
        }
        let seen = sources.map { (source: $0.key, generatedAt: $0.value) }
        return DayContext(
            profile: person.profile, sleepSettings: person.sleepSettings(on: today), sleepNotes: byDay(person.sleepNotes), serena: serena,
            strength: strength, facts: facts,
            coverage: AppCoverage(files: fileDays.map { ($0.source, $0.day) }, sources: seen, timeZone: timeZone), checkIns: checkIns, modes: modes,
            nutritionTargets: person.nutrition, switchedOffNutrition: person.switchedOffNutrition, foodDays: byDay(person.foodDays),
            nightContext: night, measurements: measurements, caffeine: person.caffeine, gramsPerDrink: person.gramsPerDrink,
            frozenRecovery: frozen, frozenNightEnds: nightEnds, startedOn: person.startedOn, now: now, timeZone: timeZone)
    }

    private func byDay<Value>(_ values: [String: Value]) -> [DayKey: Value] {
        Dictionary(values.compactMap { key, value in DayKey(key).map { ($0, value) } }) { _, new in new }
    }
}

/// Bedtime, caffeine and the rest of the day's energy, worked out for "now".
public struct TonightPlan: Codable, Equatable, Sendable {
    public var bedtime: BedtimePlan?
    public var caffeine: CaffeineDay?
    public var forecast: EnergyForecast?

    public init(bedtime: BedtimePlan? = nil, caffeine: CaffeineDay? = nil, forecast: EnergyForecast? = nil) {
        self.bedtime = bedtime
        self.caffeine = caffeine
        self.forecast = forecast
    }
}
