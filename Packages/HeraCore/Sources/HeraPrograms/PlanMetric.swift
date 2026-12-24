import Foundation
import HeraBase

/// Finds metrics by the names people and other programs use, and reads values in the usual units.
enum PlanMetric {
    static func find(_ text: String) -> MetricID? { table[PlanWords.squeeze(text)] }

    /// The id that is probably meant, for the hint in a problem.
    static func suggestion(_ text: String) -> String {
        // The sleep bank counts the other way round: read as the same, "sleep debt > 5h" would mean five hours too many.
        if ["sleepdebt", "sleepdeficit", "schlafschuld", "schlafschulden", "schlafdefizit", "schlafrueckstand"].contains(PlanWords.squeeze(text)) {
            return tr("sleepBank (5 hours of debt are -5)", "sleepBank (5 Stunden Rückstand sind -5)")
        }
        return PlanWords.closest(text, in: Array(table.keys).sorted()).flatMap { table[$0]?.rawValue } ?? ""
    }

    private static let table: [String: MetricID] = {
        var result: [String: MetricID] = [:]
        // Ids first: a title never takes the place of an id.
        // The Health Score is a mean of the others over six weeks, too slow for a program.
        let all = MetricID.allCases.filter(\.canBeGoal)
        for id in all { result[PlanWords.squeeze(id.rawValue)] = id }
        for id in all {
            for title in [id.info.title.en, id.info.title.de] {
                let word = PlanWords.squeeze(title)
                if result[word] == nil { result[word] = id }
            }
        }
        for (word, id) in extra where result[word] == nil { result[word] = id }
        return result
    }()

    private static let extra: [(String, MetricID)] = [
        ("recoveryscore", .recovery), ("readiness", .recovery), ("strainscore", .strain), ("stressscore", .stress), ("energyscore", .energy),
        ("nutritionscore", .nutrition), ("bioage", .biologicalAge), ("sleepquality", .sleepScore), ("schlafscore", .sleepScore),
        ("hrvasleep", .hrv), ("rmssd", .hrv), ("heartratevariability", .hrv), ("herzratenvariabilitaet", .hrv),
        ("rhr", .restingHeartRate), ("restinghr", .restingHeartRate), ("sleepinghr", .sleepingHeartRate),
        ("sleepduration", .timeAsleep), ("totalsleep", .timeAsleep), ("sleephours", .timeAsleep), ("hoursofsleep", .timeAsleep), ("asleep", .timeAsleep),
        ("sleeponset", .bedtime), ("bedtimes", .bedtime), ("waketimes", .wakeTime), ("wakeuptime", .wakeTime), ("wakeup", .wakeTime),
        ("latency", .sleepLatency), ("rem", .remMinutes), ("deep", .deepMinutes), ("deepsleepminutes", .deepMinutes),
        ("efficiency", .sleepEfficiency), ("sleepconsistency", .sleepRegularity), ("nap", .napMinutes),
        ("zone2", .zones23Minutes), ("zone2minutes", .zones23Minutes), ("zones2and3", .zones23Minutes), ("zone23", .zones23Minutes),
        ("zone4", .zones45Minutes), ("zone5", .zones45Minutes), ("zones4and5", .zones45Minutes), ("zone45", .zones45Minutes),
        ("exercise", .exerciseMinutes), ("strengthtime", .strengthMinutes), ("cardiotime", .cardioMinutes),
        ("spo2", .oxygen), ("breathingrate", .respiratoryRate), ("temperature", .wristTemperature), ("hrr", .heartRateRecovery),
        ("mindfulness", .mindfulMinutes), ("meditationminutes", .mindfulMinutes), ("sunlight", .daylight), ("daylightminutes", .daylight),
        ("kcal", .calories), ("eiweiss", .protein), ("fibre", .fiber), ("coffee", .caffeine), ("hydration", .water), ("salt", .sodium),
        ("bodyweight", .weight), ("koerpergewicht", .weight), ("bodyfatpercentage", .bodyFat), ("waistcircumference", .waist),
        ("grip", .gripStrength), ("handgrip", .gripStrength), ("griffkraft", .gripStrength),
        ("bloodpressuresystolic", .systolic), ("bloodpressurediastolic", .diastolic), ("glucose", .glucoseAverage), ("distance", .distanceWalkRun),
    ]

    // MARK: Values

    struct Value: Equatable {
        var comparison: Comparison?
        var low: Double
        var high: Double?
        /// The number was read as hours, because minutes would make no sense.
        var readAsHours = false
    }

    enum Failure: Error, Equatable { case unreadable, unit(String), implausible }

    /// Reads "≥ 8000", "7h 30m", "23:00", "7-8 h", "82,5". The result is in the metric's own unit.
    static func value(_ text: String, unit: String = "", metric: MetricID) -> Result<Value, Failure> {
        var t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-")
        var comparison: Comparison?
        let operators = t.prefix { "<>=≤≥~≈ ".contains($0) }
        if !operators.isEmpty {
            comparison = Comparison.read(operators.filter { $0 != "~" && $0 != "≈" && $0 != " " })
            t = String(t.dropFirst(operators.count))
        } else {
            let words = t.prefix { $0.isLetter || $0 == " " || $0 == "." }
            if !words.isEmpty {
                guard let read = Comparison.read(String(words)) else { return .failure(.unreadable) }
                comparison = read
                t = String(t.dropFirst(words.count))
            }
        }
        guard !t.isEmpty, t.count <= 60 else { return .failure(.unreadable) }
        var sides = [t]
        for separator in [" to ", " bis ", " and ", " und ", "...", "..", "…", " – ", " - ", "–"] where t.contains(separator) {
            sides = t.components(separatedBy: separator)
            break
        }
        if sides.count == 1 {
            // "7-8": a minus behind a digit or a unit is a range.
            let characters = Array(t)
            if let split = characters.indices.dropFirst().first(where: { characters[$0] == "-" && characters[$0 - 1] != " " && characters[$0 - 1] != "-" }) {
                sides = [String(characters[..<split]), String(characters[(split + 1)...])]
            }
        }
        guard sides.count <= 2 else { return .failure(.unreadable) }
        // In "7-8 h" the unit belongs to both ends.
        let sharedUnit = unit.isEmpty && sides.count == 2 && split(sides[0]).unit.isEmpty ? split(sides[1]).unit : unit
        var values: [Double] = []
        var readAsHours = false
        for side in sides {
            switch single(side.trimmingCharacters(in: .whitespaces), unit: sharedUnit, metric: metric) {
            case .success(let one):
                values.append(one.value)
                readAsHours = readAsHours || one.hours
            case .failure(let failure): return .failure(failure)
            }
        }
        guard values.allSatisfy({ plausible($0, metric) }) else { return .failure(.implausible) }
        if values.count == 2 { return .success(Value(comparison: .between, low: values[0], high: values[1], readAsHours: readAsHours)) }
        return .success(Value(comparison: comparison, low: values[0], high: nil, readAsHours: readAsHours))
    }

    /// "8000 steps" → ("8000", "steps").
    private static func split(_ text: String) -> (number: String, unit: String) {
        let number = text.prefix { !$0.isLetter && !"%°/€µ".contains($0) }
        return (number.trimmingCharacters(in: .whitespaces), text.dropFirst(number.count).trimmingCharacters(in: .whitespaces))
    }

    private static func single(_ text: String, unit: String, metric: MetricID) -> Result<(value: Double, hours: Bool), Failure> {
        let info = metric.info
        let parts = split(text)
        let unit = parts.unit.isEmpty ? unit : parts.unit
        switch info.format {
        case .clock:
            let number = PlanNumber.parse(parts.number)
            if let clock = TimeRule(code: text), case .clock(let time) = clock { return .success((Double(time.aroundMidnight), false)) }
            // "23" or "7 h" as a clock time.
            if let number, number == number.rounded(), (0...24).contains(number) {
                return .success((Double(ClockTime(minutes: Int(number) * 60).aroundMidnight), false))
            }
            return .failure(.unreadable)
        case .duration:
            if text.contains(":"), let time = ClockTime(text) { return .success((Double(time.minutes), false)) }
            // "7h 30m"
            if unit.contains(where: \.isNumber), let parsed = PlanDuration.parse(text, bare: .minutes) { return .success((parsed.seconds / 60, false)) }
            if let number = PlanNumber.parse(parts.number) {
                if unit.isEmpty {
                    // "7.5" for time asleep is hours: nobody aims for seven minutes of sleep. 300 = lowest gauge of the night metrics.
                    let hours = info.gauge.lowerBound >= 300 && number > 0 && number <= 24
                    return .success((hours ? number * 60 : number, hours))
                }
                guard let factor = factor(unit, to: "min") else { return .failure(.unit(unit)) }
                return .success((number * factor, false))
            }
            guard let parsed = PlanDuration.parse(text, bare: .minutes) else { return .failure(.unreadable) }
            return .success((parsed.seconds / 60, false))
        case .number(let decimals), .signed(let decimals):
            guard let number = PlanNumber.parse(parts.number, thousands: decimals == 0 && info.gauge.upperBound >= 1_000) else { return .failure(.unreadable) }
            guard !unit.isEmpty else { return .success((number, false)) }
            guard let factor = factor(unit, to: info.unit.en) else { return .failure(.unit(unit)) }
            return .success((number * factor, false))
        }
    }

    /// Far outside what the metric's gauge shows, so a decimal point is probably missing (825 kg instead of 82.5).
    /// Day sums may be ten times the gauge: an ultramarathon has more than 100,000 steps.
    static func plausible(_ value: Double, _ metric: MetricID) -> Bool {
        guard value.isFinite else { return false }
        let info = metric.info
        if case .clock = info.format { return abs(value) <= 720 }
        let width = info.gauge.upperBound - info.gauge.lowerBound
        let room: Double = if case .sum = info.daily { 10 } else { 1 }
        return value >= info.gauge.lowerBound - width && value <= info.gauge.upperBound + width * room
    }

    /// What to multiply with to get from `unit` to the metric's unit; nil when the units don't fit together.
    private static func factor(_ unit: String, to target: String) -> Double? {
        let from = simple(unit), to = simple(target)
        if from == to { return 1 }
        if let same = sameUnits[to], same.contains(from) { return 1 }
        return conversions["\(from)>\(to)"]
    }

    private static func simple(_ unit: String) -> String {
        unit.lowercased().filter { !" .()".contains($0) }.replacingOccurrences(of: "μ", with: "µ").replacingOccurrences(of: "°", with: "")
    }

    private static let sameUnits: [String: Set<String>] = [
        "": ["steps", "schritte", "count", "times", "mal", "x", "points", "punkte", "score", "sets", "sätze", "floors", "flights", "stockwerke",
             "tasks", "aufgaben", "%", "/5", "of5", "von5"],
        "%": ["percent", "prozent", "points", "punkte", "score"],
        "bpm": ["/min", "1/min", "beats/min", "beatsperminute", "schläge/min", "hr"],
        "/min": ["1/min", "breaths/min", "brpm", "atemzüge/min"],
        "/h": ["1/h", "events/h"],
        "min": ["m", "mins", "minute", "minutes", "minuten"],
        "h": ["hr", "hrs", "hour", "hours", "std", "stunde", "stunden"],
        "kcal": ["cal", "calories", "kalorien"],
        "kg": ["kilo", "kilos", "kilogram", "kilogramm"],
        "g": ["gram", "grams", "gramm"],
        "mg": ["milligram", "milligrams", "milligramm"],
        "ml": ["milliliter", "millilitre"],
        "km": ["kilometer", "kilometre", "kilometers"],
        "m": ["meter", "metre", "meters"],
        "cm": ["centimeter", "zentimeter"],
        "c": ["celsius"],
        "db": ["dba"],
        "€": ["eur", "euro"],
        "years": ["y", "yr", "year", "jahre", "jahr"],
        "ml/kg/min": ["ml/min/kg", "mlkgmin"],
    ]

    /// Exact by definition, except glucose: 180.16 g/mol, so 1 mmol/l is 18.016 mg/dl.
    private static let conversions: [String: Double] = {
        var result = [
            "h>min": 60, "s>min": 1.0 / 60, "min>h": 1.0 / 60, "lb>kg": 0.453_592_37, "kj>kcal": 1 / 4.184, "mg>g": 0.001, "g>mg": 1_000,
            "µg>mg": 0.001, "l>ml": 1_000, "cl>ml": 10, "dl>ml": 100, "m>km": 0.001, "km>m": 1_000, "mi>km": 1.609_344, "m>cm": 100, "in>cm": 2.54,
            "mmol/l>mg/dl": 18.016, "m/s>km/h": 3.6,
        ]
        for (word, same) in [("hours", "h>min"), ("hour", "h>min"), ("hr", "h>min"), ("hrs", "h>min"), ("std", "h>min"), ("stunden", "h>min"),
                             ("sec", "s>min"), ("lbs", "lb>kg"), ("minutes", "min>h"), ("minuten", "min>h"), ("liter", "l>ml"), ("litre", "l>ml"),
                             ("liters", "l>ml"), ("litres", "l>ml"), ("miles", "mi>km")] {
            if let factor = result[same], let target = same.split(separator: ">").last { result["\(word)>\(target)"] = factor }
        }
        return result
    }()

    /// The value as it is written in the file. `value(_:unit:metric:)` reads exactly this number again.
    static func code(_ value: Double, _ metric: MetricID) -> String {
        guard value.isFinite else { return "" }
        switch metric.info.format {
        case .clock: return ClockTime(minutes: Int(value.rounded())).text
        case .duration:
            if value > 0, value == value.rounded(), value <= 1_440 { return PlanDuration.code(value * 60) }
            return PlanNumber.code(value) + (value == 0 ? "" : " min")
        case .number, .signed: return PlanNumber.code(value)
        }
    }
}

/// A value to reach: "at least 8,000", "between 7 h and 8 h".
public struct ValueGoal: Codable, Hashable, Sendable {
    public var comparison: Comparison
    public var value: Double
    /// Upper end of `between`.
    public var upper: Double?

    public init(_ comparison: Comparison, _ value: Double, upper: Double? = nil) {
        self.comparison = comparison
        self.value = value
        self.upper = upper
    }

    public func isMet(by number: Double) -> Bool { number.isFinite && comparison.holds(number, value, upper) }

    /// "at least 8,000", "until 23:00", "between 7h and 8h".
    public func text(_ metric: MetricID) -> String {
        let low = metric.text(value)
        if case .clock = metric.info.format {
            switch comparison {
            case .atMost, .below: return tr("by \(low)", "bis \(low)")
            case .atLeast, .above: return tr("from \(low)", "ab \(low)")
            case .equal: return tr("at \(low)", "um \(low)")
            case .between: return tr("between \(low) and \(metric.text(upper))", "zwischen \(low) und \(metric.text(upper))")
            }
        }
        switch comparison {
        case .atLeast: return tr("at least \(low)", "mindestens \(low)")
        case .atMost: return tr("at most \(low)", "höchstens \(low)")
        case .above: return tr("more than \(low)", "mehr als \(low)")
        case .below: return tr("less than \(low)", "weniger als \(low)")
        case .equal: return low
        case .between: return tr("between \(metric.text(value, withUnit: false)) and \(metric.text(upper))",
                                 "zwischen \(metric.text(value, withUnit: false)) und \(metric.text(upper))")
        }
    }

    /// For labels: "≥ 8,000", "≤ 23:00", "7h – 8h". The space doesn't break, so the sign never stands alone at the end of a line.
    public func shortText(_ metric: MetricID) -> String {
        let low = metric.text(value)
        return switch comparison {
        case .atLeast: "≥\u{00A0}\(low)"
        case .atMost: "≤\u{00A0}\(low)"
        case .above: ">\u{00A0}\(low)"
        case .below: "<\u{00A0}\(low)"
        case .equal: low
        case .between: HeraFormat.span(low, metric.text(upper))
        }
    }
}
