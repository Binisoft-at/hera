import Foundation
import HeraBase

/// How much caffeine is left in the body. An estimate from averages: the half-life differs a lot between people.
/// It never enters a score.
public struct CaffeineModel: Codable, Equatable, Sendable {
    /// How the person thinks they handle caffeine. Measured half-lives go from 1.5 to 9.5 hours (NCBI NBK430790).
    public enum Speed: String, Codable, CaseIterable, Sendable, Identifiable {
        case fast, normal, slow

        public var id: String { rawValue }
        var halfLifeHours: Double {
            switch self {
            case .fast: 3.5
            case .normal: 5
            case .slow: 7
            }
        }
    }

    public var speed: Speed
    /// Smoking makes the liver break down caffeine faster (NCBI NBK519490). It ends when the smoking ends.
    public var smokes: Bool

    public init(speed: Speed = .normal, smokes: Bool = false) {
        self.speed = speed
        self.smokes = smokes
    }

    /// Up to half as long in smokers; 0.55 stays a little on the careful side.
    public var halfLifeHours: Double { speed.halfLifeHours * (smokes ? 0.55 : 1) }

    /// Share taken up per hour: 99 percent within 45 minutes (NCBI NBK430790).
    private static let absorption = log(100) / 0.75
    /// mg left at bedtime that studies link with worse sleep: 107 mg 8.8 hours before and 217.5 mg 13.2 hours before
    /// (Gardiner 2023) leave 32 and 36 mg in this model.
    public static let bedtimeLimit = 35.0
    /// Above this it likely matters: 400 mg twelve hours before bed, which clearly disturbed sleep, leave about 77 mg.
    public static let likelyLimit = 75.0
    /// EFSA: safe for healthy adults per day, and at once.
    public static let dailyLimit = 400.0
    public static let singleLimit = 200.0

    /// Half-lives between a strong coffee and bedtime: nine hours at normal speed (Gardiner 2023). Nobody weighs a coffee, so the
    /// time for another one is never later than that, even when a small one would still fit.
    static let safeHalfLives = 1.8

    private var elimination: Double { log(2) / halfLifeHours }
    /// Makes up for what is already broken down while the dose is still being taken up.
    private var factor: Double { Self.absorption / (Self.absorption - elimination) }

    /// mg in the body at a moment. Doses after it don't count.
    public func remaining(_ doses: [TimedSample], at date: Date) -> Double {
        doses.reduce(0) { sum, dose in
            let hours = date.timeIntervalSince(dose.start) / 3_600
            guard dose.value.isFinite, dose.value > 0, hours.isFinite, hours > 0 else { return sum }
            return sum + dose.value * factor * (exp(-elimination * hours) - exp(-Self.absorption * hours))
        }
    }

    /// The most that will be in the body from a moment on without another drink. A drink just before it is still being taken up,
    /// so this can be more than `remaining`.
    public func peak(_ doses: [TimedSample], from date: Date) -> Double {
        let taken = doses.filter { $0.start <= date }
        // Every dose is at its highest within 45 minutes; from then on it only gets less.
        return (0...45).reduce(0) { max($0, remaining(taken, at: date.addingTimeInterval(Double($1) * 60))) }
    }

    /// The latest moment for another dose, so that at most `bedtimeLimit` is left at bedtime.
    public func cutOff(for milligrams: Double, bedtime: Date, doses: [TimedSample]) -> CaffeineCutOff {
        let room = Self.bedtimeLimit - peak(doses, from: bedtime)
        guard room > 0 else { return .notToday }
        guard milligrams.isFinite, milligrams > room else { return .until(bedtime) }
        let hours = halfLifeHours * log2(milligrams * factor / room)
        // Down to the full minute, so the shown time never leaves more than the limit.
        let moment = bedtime.timeIntervalSince1970 - hours * 3_600
        return .until(Date(timeIntervalSince1970: (moment / 60).rounded(.down) * 60))
    }

    /// The latest time for another coffee as every page shows it: for this dose, and never later than a strong one would allow.
    private func lastCoffee(_ milligrams: Double, bedtime: Date, doses: [TimedSample]) -> CaffeineCutOff {
        let exact = cutOff(for: milligrams, bedtime: bedtime, doses: doses)
        guard case .until(let date) = exact, date < bedtime else { return exact }
        return .until(min(date, bedtime.addingTimeInterval(-(Self.safeHalfLives * halfLifeHours * 60).rounded() * 60)))
    }

    /// Points for a chart, every `minutes`.
    public func curve(_ doses: [TimedSample], from start: Date, to end: Date, everyMinutes minutes: Int = 15) -> [TimedSample] {
        let step = Double(max(1, minutes)) * 60, length = end.timeIntervalSince(start)
        // Two weeks at most; a chart needs a day.
        guard length.isFinite, length >= 0, length <= 14 * 86_400 else { return [] }
        return stride(from: 0, through: length, by: step).map { offset in
            let date = start.addingTimeInterval(offset)
            return TimedSample(start: date, value: remaining(doses, at: date))
        }
    }

    /// Everything the caffeine card shows.
    /// - Parameters:
    ///   - doses: today's and yesterday's drinks in mg, in any order.
    ///   - bedtime: `BedtimePlan.lightsOut`, or the usual bedtime.
    ///   - nextDose: mg the cut-off is worked out for; 80 is an espresso (EFSA).
    public func day(doses: [TimedSample], now: Date, bedtime: Date, nextDose: Double = 80, timeZone: TimeZone) -> CaffeineDay {
        let today = DayKey(now, timeZone: timeZone)
        // After a week nothing is left, and a date far away is a broken entry.
        let usable = doses.filter { $0.value.isFinite && $0.value > 0 && abs($0.start.timeIntervalSince(now)) < 7 * 86_400 }
        let taken = usable.filter { $0.start <= now && DayKey($0.start, timeZone: timeZone) == today }
        return CaffeineDay(day: today, timeZoneID: timeZone.identifier, total: taken.reduce(0) { $0 + $1.value },
                           largestDose: taken.map(\.value).max(), lastDose: taken.map(\.start).max(),
                           remaining: remaining(usable, at: now), atBedtime: peak(usable, from: max(bedtime, now)), bedtime: bedtime,
                           nextDose: nextDose, cutOff: lastCoffee(nextDose, bedtime: bedtime, doses: usable))
    }
}

public enum CaffeineCutOff: Codable, Equatable, Sendable {
    /// Up to this moment. It can already be over.
    case until(Date)
    /// Even without another drink, more than the limit is left at bedtime.
    case notToday
}

/// What the caffeine left at bedtime means for the night.
public enum CaffeineLevel: String, Codable, CaseIterable, Sendable {
    case unlikely, possible, likely

    public init(milligrams: Double) {
        self = milligrams <= CaffeineModel.bedtimeLimit ? .unlikely : milligrams <= CaffeineModel.likelyLimit ? .possible : .likely
    }

    public var title: String {
        switch self {
        case .unlikely: tr("Unlikely to matter", "Dürfte kaum stören")
        case .possible: tr("May matter", "Kann den Schlaf stören")
        case .likely: tr("Likely to matter", "Stört wahrscheinlich")
        }
    }
}

/// The caffeine of a day at one moment. All amounts in mg.
public struct CaffeineDay: Codable, Equatable, Sendable {
    public var day: DayKey
    public var timeZoneID: String
    /// Drunk today, up to now.
    public var total: Double
    public var largestDose: Double?
    public var lastDose: Date?
    /// Left in the body now.
    public var remaining: Double
    /// The most in the body from bedtime on without another drink; once bedtime has passed, from now on.
    public var atBedtime: Double
    public var bedtime: Date
    public var nextDose: Double
    public var cutOff: CaffeineCutOff

    public init(day: DayKey, timeZoneID: String, total: Double, largestDose: Double? = nil, lastDose: Date? = nil,
                remaining: Double, atBedtime: Double, bedtime: Date, nextDose: Double, cutOff: CaffeineCutOff) {
        self.day = day
        self.timeZoneID = timeZoneID
        self.total = total
        self.largestDose = largestDose
        self.lastDose = lastDose
        self.remaining = remaining
        self.atBedtime = atBedtime
        self.bedtime = bedtime
        self.nextDose = nextDose
        self.cutOff = cutOff
    }

    /// The one time for the last coffee of the day, for Home, the plan and Hera's words. It can already be over.
    /// nil = enough for today: after what was drunk, no later time is left for another one.
    public var lastCoffee: Date? {
        guard case .until(let date) = cutOff, DayKey(date, timeZone: timeZone) == day, date > lastDose ?? .distantPast else { return nil }
        return date
    }

    /// "by 13:45", "by 13:45, already over", "no more today".
    public func lastCoffeeText(now: Date) -> String {
        guard let lastCoffee else { return LocalText.noMoreToday.text }
        let time = ClockTime(lastCoffee, timeZone: timeZone).text
        return lastCoffee > now ? tr("by \(time)", "bis \(time)") : tr("by \(time), already over", "bis \(time), schon vorbei")
    }

    public var level: CaffeineLevel { CaffeineLevel(milligrams: atBedtime) }
    public var isAboveDailyLimit: Bool { total > CaffeineModel.dailyLimit }
    public var isAboveSingleLimit: Bool { (largestDose ?? 0) > CaffeineModel.singleLimit }
    private var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    /// The day total for the daily history. Left out without a drink: Hera can't tell "none" from "not logged".
    public var metrics: [MetricID: Double] { total > 0 ? [.caffeine: total] : [:] }

    /// "About 41 mg of caffeine will be left at 23:00. May matter." After bedtime it's about the night that is running.
    public func bedtimeText(now: Date) -> String {
        let amount = MetricID.caffeine.text(atBedtime)
        guard now < bedtime else {
            guard atBedtime >= 0.5 else { return tr("There is no caffeine left in your body.", "In deinem Körper ist kein Koffein mehr.") }
            return tr("About \(amount) of caffeine will still be in your body tonight. \(level.title).",
                      "Heute Nacht sind noch etwa \(amount) Koffein in deinem Körper. \(level.title).")
        }
        let time = ClockTime(bedtime, timeZone: timeZone).text
        guard atBedtime >= 0.5 else { return tr("No caffeine will be left at \(time).", "Um \(time) ist kein Koffein mehr übrig.") }
        return tr("About \(amount) of caffeine will be left at \(time). \(level.title).", "Um \(time) sind noch etwa \(amount) Koffein übrig. \(level.title).")
    }

    /// Whether another drink still fits.
    public func cutOffText(now: Date) -> String {
        let amount = MetricID.caffeine.text(nextDose)
        switch cutOff {
        case .notToday:
            return tr("For a calm night, no more caffeine today.", "Für eine ruhige Nacht heute kein Koffein mehr.")
        case .until(let date) where date <= now:
            return tr("For a calm night, the time for another \(amount) has passed.",
                      "Für eine ruhige Nacht ist es für weitere \(amount) heute schon zu spät.")
        case .until(let date) where date >= bedtime:
            return tr("Another \(amount) should be fine until bedtime.", "Weitere \(amount) dürften bis zum Schlafengehen kaum stören.")
        case .until(let date):
            let time = ClockTime(date, timeZone: timeZone).text
            return tr("For a calm night, have another \(amount) by \(time) at the latest.",
                      "Für eine ruhige Nacht trink weitere \(amount) spätestens um \(time).")
        }
    }

    /// A calm note above EFSA's amounts. nil below them.
    public var limitText: String? {
        if isAboveDailyLimit {
            return tr("That's more than \(MetricID.caffeine.text(CaffeineModel.dailyLimit)) today, the amount considered safe for healthy adults.",
                      "Das sind heute mehr als \(MetricID.caffeine.text(CaffeineModel.dailyLimit)). Bis dahin gilt Koffein für gesunde Erwachsene als unbedenklich.")
        }
        guard isAboveSingleLimit else { return nil }
        return tr("One drink had more than \(MetricID.caffeine.text(CaffeineModel.singleLimit)), the amount considered safe at once for healthy adults.",
                  "Ein Getränk hatte mehr als \(MetricID.caffeine.text(CaffeineModel.singleLimit)). Bis dahin gilt Koffein auf einmal für gesunde Erwachsene als unbedenklich.")
    }
}

public extension CaffeineModel.Speed {
    var title: String {
        switch self {
        case .fast: tr("Fast", "Schnell")
        case .normal: tr("Normal", "Normal")
        case .slow: tr("Slow", "Langsam")
        }
    }
}

public extension CaffeineModel {
    /// For the info sheet. The study is Gardiner 2023, a review of 24 trials.
    static var about: String {
        tr("After about five hours half of the caffeine is still in your body. This differs from person to person, so take the curve as an estimate. In studies, caffeine before bed was linked with 45 minutes less sleep on average, 11 minutes less deep sleep and 9 minutes more to fall asleep. Caffeine never changes a score.",
           "Nach etwa fünf Stunden ist noch die Hälfte des Koffeins im Körper. Das ist von Mensch zu Mensch verschieden, die Kurve ist also eine Schätzung. In Studien ging Koffein vor dem Schlafen im Schnitt mit 45 Minuten weniger Schlaf, 11 Minuten weniger Tiefschlaf und 9 Minuten längerem Einschlafen einher. Koffein ändert nie einen Wert.")
    }
}

/// Alcohol in drinks and grams, and what it usually means for the night. Hera never estimates blood alcohol and never
/// says when someone is sober: that would be wrong often enough to be dangerous.
public enum Alcohol {
    /// Grams of ethanol in one drink. 14 is the US size; an Austrian "Standardglas" has 20. The person picks theirs.
    public static let defaultGramsPerDrink = 14.0

    /// Expected effect on the night. Grams per kg of body weight and lines from Pietilä 2018 (4,098 people): recovery in the
    /// first three hours of sleep was 9, 24 and 39 points lower.
    public enum Effect: String, Codable, CaseIterable, Sendable {
        case none, low, moderate, high

        public var title: String {
            switch self {
            case .none: tr("None", "Keine")
            case .low: tr("Low", "Gering")
            case .moderate: tr("Moderate", "Mittel")
            case .high: tr("High", "Hoch")
            }
        }

        public var explanation: String {
            switch self {
            case .none:
                tr("No alcohol logged.", "Kein Alkohol eingetragen.")
            case .low:
                tr("Nights after this amount usually look a little less restful.",
                   "Nächte nach dieser Menge sind meist etwas weniger erholsam.")
            case .moderate:
                tr("After this amount the heart rate at night is often higher, and there is less REM sleep.",
                   "Nach dieser Menge ist der Puls in der Nacht oft höher, und es gibt weniger REM-Schlaf.")
            case .high:
                tr("After this amount recovery at night is usually much lower. A calm day tomorrow is a good plan.",
                   "Nach dieser Menge ist die Erholung in der Nacht meist deutlich geringer. Ein ruhiger Tag morgen ist ein guter Plan.")
            }
        }
    }

    /// nil when the amount or the weight is unknown.
    public static func effect(grams: Double?, weightKg: Double?) -> Effect? {
        guard let grams, grams.isFinite, grams >= 0 else { return nil }
        guard grams > 0 else { return Effect.none }
        guard let weightKg, weightKg.isFinite, weightKg > 0 else { return nil }
        let perKilogram = grams / weightKg
        return perKilogram <= 0.25 ? .low : perKilogram <= 0.75 ? .moderate : .high
    }

    /// Apple Health counts drinks, Hera counts grams.
    public static func grams(drinks: Double, gramsPerDrink: Double = defaultGramsPerDrink) -> Double? {
        guard drinks.isFinite, drinks >= 0, gramsPerDrink.isFinite, gramsPerDrink > 0 else { return nil }
        return drinks * gramsPerDrink
    }

    public static func drinks(grams: Double, gramsPerDrink: Double = defaultGramsPerDrink) -> Double? {
        guard grams.isFinite, grams >= 0, gramsPerDrink.isFinite, gramsPerDrink > 0 else { return nil }
        return grams / gramsPerDrink
    }

    // MARK: Words

    /// "1 drink", "2.5 drinks".
    public static func text(drinks: Double) -> String {
        let count = shown(drinks)
        return count == "1" ? tr("1 drink", "1 Getränk") : tr("\(count) drinks", "\(count) Getränke")
    }

    /// "5 drinks a week".
    public static func weekText(drinks: Double) -> String {
        drinks > 0 ? tr("\(text(drinks: drinks)) a week", "\(text(drinks: drinks)) pro Woche") : tr("No alcohol", "Kein Alkohol")
    }

    /// "5 instead of 10 drinks a week".
    public static func weekText(drinks: Double, insteadOf before: Double) -> String {
        tr("\(shown(drinks)) instead of \(weekText(drinks: before))", "\(shown(drinks)) statt \(weekText(drinks: before))")
    }

    /// Half drinks matter while there are few of them; from ten on nobody counts them.
    private static func shown(_ drinks: Double) -> String {
        HeraFormat.number(drinks, decimals: drinks >= 10 || abs(drinks - drinks.rounded()) < 0.05 ? 0 : 1)
    }
}
