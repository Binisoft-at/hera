import Foundation

/// Every number Hera keeps a daily history of. One case = one series = one detail page.
public enum MetricID: String, Codable, CaseIterable, Sendable, Identifiable, CodingKeyRepresentable {
    // Scores
    case strain, recovery, sleepScore, stress, energy, nutrition, biologicalAge
    // Six weeks in one number, and its three parts
    case healthScore, bodyScore, mindScore, soulScore
    // Activity
    case steps, exerciseMinutes, activeEnergy, basalEnergy, totalEnergy, standHours, flights
    case distanceWalkRun, distanceCycling, distanceSwimming, daytimeHeartRate
    case strengthMinutes, cardioMinutes, zones23Minutes, zones45Minutes
    // Training load
    case cardioPoints, muscularPoints, cardioLoad, muscularLoad, hardSets, liftedVolume
    // Fitness
    case vo2Max, heartRateRecovery, walkingHeartRate, walkingSteadiness, walkingSpeed, sixMinuteWalk
    // Body signals
    case hrv, sleepingHeartRate, restingHeartRate, respiratoryRate, oxygen, wristTemperature, breathingDisturbances
    // Sleep
    case timeAsleep, timeInBed, sleepLatency, remMinutes, deepMinutes, coreMinutes, awakeMinutes, awakenings
    case sleepEfficiency, heartRateDip, bedtime, wakeTime, sleepNeed, sleepBank, sleepRegularity, napMinutes
    // Stress and mind
    case daytimeStress, sleepStress, mindfulMinutes, mood, daylight, nightNoise
    // Food
    case calories, protein, carbs, fat, saturatedFat, fiber, sugar, sodium, potassium, water, caffeine, alcohol
    case macroBalance, netEnergy
    case glucoseAverage, glucoseFasting, glucoseVariability, glucoseInRange
    // Body
    case weight, bodyFat, leanMass, bodyMassIndex, waist, gripStrength, systolic, diastolic, bodyTemperature
    // From the other Binisoft apps
    case tasksDone, focusUnits, spending

    public var id: String { rawValue }
}

public enum MetricGroup: String, Codable, CaseIterable, Sendable, Identifiable {
    case scores, activity, load, fitness, signals, sleep, mind, food, body, life

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .scores: tr("Main", "Wichtigste")
        case .activity: tr("Activity", "Aktivität")
        case .load: tr("Training load", "Trainingsbelastung")
        case .fitness: tr("Fitness", "Fitness")
        case .signals: tr("Body signals", "Körpersignale")
        case .sleep: tr("Sleep", "Schlaf")
        case .mind: tr("Stress and mind", "Stress und Kopf")
        case .food: tr("Nutrition", "Ernährung")
        case .body: tr("Body", "Körper")
        case .life: tr("Your day", "Dein Tag")
        }
    }
}

public struct MetricInfo: Sendable {
    public enum Format: Sendable {
        /// A plain number with a fixed count of decimals.
        case number(decimals: Int)
        /// Minutes, shown as "7h 32m".
        case duration
        /// Minutes around midnight (−30 = 23:30), shown as a clock time.
        case clock
        /// A difference that always shows its sign.
        case signed(decimals: Int)
    }

    /// How several days become one point in a chart.
    public enum Daily: Sendable { case sum, average, latest }

    public enum Direction: Sendable {
        case higherIsBetter, lowerIsBetter
        /// Good is in the middle, or it depends on the person.
        case neutral
    }

    public let id: MetricID
    public let group: MetricGroup
    public let title: LocalText
    /// Shown after the value. Empty for durations and clock times.
    public let unit: LocalText
    public let symbol: String
    public let format: Format
    public let daily: Daily
    public let direction: Direction
    /// Smallest height of a chart's axis, so a change of 1 bpm doesn't look dramatic.
    public let minimumSpan: Double
    /// Ends of the tick gauge on the detail page.
    public let gauge: ClosedRange<Double>
    /// Has a personal usual range ("Normal", "Higher", "Lower").
    public let hasUsualRange: Bool

    /// Where plus and minus meet. Only for values that can be both; charts draw a line there.
    public var zero: Double? { if case .signed = format { 0 } else { nil } }

    /// Weight, blood pressure, VO₂max: weeks can pass between two values, so the last one stays valid for a while and lines
    /// leave out the days in between. Biological Age belongs here because it is worked out once a week.
    public var isMeasuredNowAndThen: Bool { group == .body || (group == .fitness && daily == .latest) || id == .biologicalAge }

    /// Still changes while the day goes on. Next to whole days it would look low, or calm, in the morning.
    public var movesAllDay: Bool {
        switch id {
        case .strain, .nutrition, .energy, .stress, .daytimeStress, .daytimeHeartRate, .netEnergy: true
        default: daily == .sum
        }
    }
}

public extension MetricID {
    var info: MetricInfo { MetricCatalog.info(self) }
    var title: String { info.title.text }
    var symbol: String { info.symbol }
    /// For tiles and chips with little room. VoiceOver, lists and search use `title`.
    var shortTitle: String { MetricCatalog.short[self]?.text ?? title }
    /// For the bar of a page while the text is very large. The buttons beside it leave room for about fifteen letters; a name that fits
    /// stays whole.
    var barTitle: String {
        switch self {
        case .biologicalAge: tr("Bio age", "Bio-Alter")
        // On a tile the degrees stand next to "Wrist". As the title of a page the word alone says nothing.
        case .wristTemperature: tr("Wrist temp.", "Handgelenktemp.")
        default: title.count <= 15 ? title : shortTitle
        }
    }
    /// The Health Score is a mean of all the others and slow. Goals and programs are about one of those.
    var canBeGoal: Bool {
        switch self {
        case .healthScore, .bodyScore, .mindScore, .soulScore: false
        default: true
        }
    }
    /// The sleep bank is kept in hours, but read like every other length of sleep: "−1h 48m", not "−1.8 h".
    var isHoursAsTime: Bool { self == .sleepBank }

    /// "62 bpm", "7h 32m", "23:14".
    func text(_ value: Double?, withUnit: Bool = true) -> String {
        guard let value, value.isFinite, abs(value) < 1e12 else { return "–" }
        if isHoursAsTime { return (value * 60 >= 0.5 ? "+" : "") + HeraFormat.duration(minutes: value * 60) }
        let number: String
        switch info.format {
        case .number: number = HeraFormat.number(value * shownFactor, decimals: shownDecimals)
        case .signed: number = HeraFormat.signed(value * shownFactor, decimals: shownDecimals)
        case .duration: return HeraFormat.duration(minutes: value)
        case .clock: return ClockTime(minutes: Int(value.rounded().truncatingRemainder(dividingBy: 1_440))).text
        }
        let unit = shownUnit
        guard withUnit, !unit.isEmpty else { return number }
        return unit == "%" && !HeraLanguage.isGerman ? number + "%" : number + "\u{00A0}" + unit
    }
}

public enum MetricCatalog {
    public static func info(_ id: MetricID) -> MetricInfo { table[id]! }

    public static func metrics(in group: MetricGroup) -> [MetricID] {
        MetricID.allCases.filter { info($0).group == group }
    }

    private static let table: [MetricID: MetricInfo] = {
        var result: [MetricID: MetricInfo] = [:]
        for info in all { result[info.id] = info }
        return result
    }()

    private static func m(_ id: MetricID, _ group: MetricGroup, _ en: String, _ de: String, _ unit: String = "",
                          de unitDE: String? = nil, _ symbol: String, _ format: MetricInfo.Format = .number(decimals: 0),
                          _ daily: MetricInfo.Daily = .average, _ direction: MetricInfo.Direction = .neutral,
                          span: Double, _ gauge: ClosedRange<Double>, usual: Bool = false) -> MetricInfo {
        MetricInfo(id: id, group: group, title: LocalText(en, de), unit: LocalText(unit, unitDE ?? unit), symbol: symbol,
                   format: format, daily: daily, direction: direction, minimumSpan: span, gauge: gauge, hasUsualRange: usual)
    }

    static let short: [MetricID: LocalText] = [
        .wristTemperature: LocalText("Wrist", "Handgelenk"), .sleepingHeartRate: LocalText("Sleeping HR", "Schlafpuls"),
        .daytimeHeartRate: LocalText("Daytime HR", "Tagespuls"), .heartRateRecovery: LocalText("HR recovery", "Puls-Erholung"),
        .glucoseAverage: LocalText("Ø glucose", "Ø Glukose"), .glucoseVariability: LocalText("Glucose ±", "Glukose ±"),
        .systolic: LocalText("BP upper", "Blutdruck oben"), .diastolic: LocalText("BP lower", "Blutdruck unten"),
        .sixMinuteWalk: LocalText("6-min walk", "6-min-Gehtest"), .bodyTemperature: LocalText("Body temp.", "Körpertemp."),
        .distanceWalkRun: LocalText("Walk + run", "Gehen + Laufen"),
    ]

    static let all: [MetricInfo] = [
        m(.strain, .scores, "Strain", "Belastung", "%", "flame.fill", span: 100, 0...100),
        m(.recovery, .scores, "Recovery", "Erholung", "%", "heart.fill", .number(decimals: 0), .average, .higherIsBetter, span: 100, 0...100),
        m(.sleepScore, .scores, "Sleep", "Schlaf", "%", "moon.fill", .number(decimals: 0), .average, .higherIsBetter, span: 100, 0...100),
        m(.stress, .scores, "Stress", "Stress", "", "waveform.path.ecg", .number(decimals: 0), .average, .lowerIsBetter, span: 100, 0...100),
        m(.energy, .scores, "Energy", "Energie", "%", "bolt.fill", .number(decimals: 0), .average, .higherIsBetter, span: 100, 0...100),
        m(.nutrition, .scores, "Nutrition", "Ernährung", "", "leaf.fill", .number(decimals: 0), .average, .higherIsBetter, span: 100, 0...100),
        m(.biologicalAge, .scores, "Biological Age", "Biologisches Alter", "years", de: "Jahre", "hourglass", .number(decimals: 0), .latest, .lowerIsBetter, span: 4, 18...90),
        m(.healthScore, .scores, "Health Score", "Health Score", "", "heart.circle.fill", .number(decimals: 0), .average, .higherIsBetter, span: 20, 0...100),
        m(.bodyScore, .scores, "Body", "Körper", "", "figure.arms.open", .number(decimals: 0), .average, .higherIsBetter, span: 20, 0...100),
        m(.mindScore, .scores, "Mind", "Geist", "", "brain.head.profile", .number(decimals: 0), .average, .higherIsBetter, span: 20, 0...100),
        m(.soulScore, .scores, "Soul", "Seele", "", "sparkles", .number(decimals: 0), .average, .higherIsBetter, span: 20, 0...100),

        m(.steps, .activity, "Steps", "Schritte", "", "figure.walk", .number(decimals: 0), .sum, .higherIsBetter, span: 2_000, 0...16_000),
        m(.exerciseMinutes, .activity, "Exercise time", "Trainingszeit", "", "figure.run", .duration, .sum, .higherIsBetter, span: 30, 0...120),
        m(.activeEnergy, .activity, "Active energy", "Aktive Energie", "kcal", "flame", .number(decimals: 0), .sum, .higherIsBetter, span: 200, 0...1_500),
        m(.basalEnergy, .activity, "Resting energy", "Ruheenergie", "kcal", "powersleep", .number(decimals: 0), .sum, .neutral, span: 200, 1_000...2_600),
        m(.totalEnergy, .activity, "Total energy", "Gesamtenergie", "kcal", "flame.circle", .number(decimals: 0), .sum, .neutral, span: 400, 1_200...4_000),
        m(.standHours, .activity, "Stand hours", "Stehstunden", "h", "figure.stand", .number(decimals: 0), .sum, .higherIsBetter, span: 6, 0...18),
        m(.flights, .activity, "Flights climbed", "Stockwerke", "", "figure.stairs", .number(decimals: 0), .sum, .higherIsBetter, span: 5, 0...40),
        m(.distanceWalkRun, .activity, "Walking and running", "Gehen und Laufen", "km", "point.topleft.down.to.point.bottomright.curvepath", .number(decimals: 1), .sum, .higherIsBetter, span: 2, 0...20),
        m(.distanceCycling, .activity, "Cycling distance", "Radstrecke", "km", "figure.outdoor.cycle", .number(decimals: 1), .sum, .higherIsBetter, span: 5, 0...80),
        m(.distanceSwimming, .activity, "Swimming distance", "Schwimmstrecke", "m", "figure.pool.swim", .number(decimals: 0), .sum, .higherIsBetter, span: 500, 0...4_000),
        m(.daytimeHeartRate, .activity, "Daytime heart rate", "Puls am Tag", "bpm", "heart.text.square", .number(decimals: 0), .average, .lowerIsBetter, span: 10, 45...110, usual: true),
        m(.strengthMinutes, .activity, "Strength training", "Krafttraining", "", "figure.strengthtraining.traditional", .duration, .sum, .higherIsBetter, span: 30, 0...120),
        m(.cardioMinutes, .activity, "Cardio", "Cardio", "", "figure.mixed.cardio", .duration, .sum, .higherIsBetter, span: 30, 0...120),
        m(.zones23Minutes, .activity, "Zones 2 and 3", "Zonen 2 und 3", "", "heart.circle", .duration, .sum, .higherIsBetter, span: 30, 0...300),
        m(.zones45Minutes, .activity, "Zones 4 and 5", "Zonen 4 und 5", "", "heart.circle.fill", .duration, .sum, .higherIsBetter, span: 15, 0...60),

        m(.cardioPoints, .load, "Cardio points", "Cardio-Punkte", "", "heart.square", .number(decimals: 0), .sum, .neutral, span: 40, 0...250),
        m(.muscularPoints, .load, "Muscle points", "Muskelpunkte", "", "dumbbell", .number(decimals: 0), .sum, .neutral, span: 40, 0...250),
        m(.cardioLoad, .load, "Cardio load", "Cardio-Belastung", "", "gauge.with.dots.needle.50percent", .number(decimals: 0), .average, .neutral, span: 100, 0...900),
        m(.muscularLoad, .load, "Muscular load", "Muskelbelastung", "", "gauge.with.dots.needle.67percent", .number(decimals: 0), .average, .neutral, span: 100, 0...900),
        m(.hardSets, .load, "Hard sets", "Harte Sätze", "", "square.stack.3d.up", .number(decimals: 0), .sum, .neutral, span: 10, 0...40),
        m(.liftedVolume, .load, "Lifted weight", "Bewegtes Gewicht", "kg", "scalemass", .number(decimals: 0), .sum, .neutral, span: 2_000, 0...20_000),

        m(.vo2Max, .fitness, "VO₂max", "VO₂max", "ml/kg/min", "lungs.fill", .number(decimals: 1), .latest, .higherIsBetter, span: 4, 15...65),
        m(.heartRateRecovery, .fitness, "Heart rate recovery", "Puls-Erholung", "bpm", "arrow.down.heart", .number(decimals: 0), .latest, .higherIsBetter, span: 10, 0...60),
        m(.walkingHeartRate, .fitness, "Walking heart rate", "Puls beim Gehen", "bpm", "figure.walk.motion", .number(decimals: 0), .average, .lowerIsBetter, span: 10, 60...140, usual: true),
        m(.walkingSteadiness, .fitness, "Walking steadiness", "Gangstabilität", "%", "figure.walk.circle", .number(decimals: 0), .latest, .higherIsBetter, span: 20, 0...100),
        m(.walkingSpeed, .fitness, "Walking speed", "Gehtempo", "km/h", "speedometer", .number(decimals: 1), .average, .higherIsBetter, span: 1, 2...8),
        m(.sixMinuteWalk, .fitness, "Six-minute walk", "Sechs-Minuten-Gehtest", "m", "ruler", .number(decimals: 0), .latest, .higherIsBetter, span: 50, 300...900),

        m(.hrv, .signals, "HRV asleep", "HRV im Schlaf", "ms", "waveform.path.ecg.rectangle", .number(decimals: 0), .average, .higherIsBetter, span: 20, 10...150, usual: true),
        m(.sleepingHeartRate, .signals, "Heart rate asleep", "Puls im Schlaf", "bpm", "bed.double", .number(decimals: 0), .average, .lowerIsBetter, span: 10, 35...90, usual: true),
        m(.restingHeartRate, .signals, "Resting heart rate", "Ruhepuls", "bpm", "heart", .number(decimals: 0), .average, .lowerIsBetter, span: 10, 40...100, usual: true),
        m(.respiratoryRate, .signals, "Breathing rate", "Atemfrequenz", "/min", "wind", .number(decimals: 1), .average, .neutral, span: 3, 8...24, usual: true),
        m(.oxygen, .signals, "Blood oxygen", "Blutsauerstoff", "%", "drop.fill", .number(decimals: 0), .average, .higherIsBetter, span: 5, 88...100, usual: true),
        m(.wristTemperature, .signals, "Wrist temperature", "Handgelenktemperatur", "°C", "thermometer.medium", .number(decimals: 1), .average, .neutral, span: 1, 33...38, usual: true),
        m(.breathingDisturbances, .signals, "Breathing disturbances", "Atemunregelmäßigkeiten", "/h", "lungs", .number(decimals: 1), .average, .lowerIsBetter, span: 5, 0...30),

        m(.timeAsleep, .sleep, "Time asleep", "Schlafdauer", "", "bed.double.fill", .duration, .average, .higherIsBetter, span: 120, 300...660, usual: true),
        m(.timeInBed, .sleep, "Time in bed", "Zeit im Bett", "", "bed.double.circle", .duration, .average, .neutral, span: 120, 300...720),
        m(.sleepLatency, .sleep, "Time to fall asleep", "Einschlafdauer", "", "hourglass.bottomhalf.filled", .duration, .average, .lowerIsBetter, span: 15, 0...60, usual: true),
        m(.remMinutes, .sleep, "REM sleep", "REM-Schlaf", "", "brain", .duration, .average, .neutral, span: 60, 0...180, usual: true),
        m(.deepMinutes, .sleep, "Deep sleep", "Tiefschlaf", "", "moon.zzz.fill", .duration, .average, .neutral, span: 60, 0...150, usual: true),
        m(.coreMinutes, .sleep, "Core sleep", "Leichter Schlaf", "", "moon", .duration, .average, .neutral, span: 60, 0...420),
        m(.awakeMinutes, .sleep, "Awake in the night", "Nachts wach", "", "eye", .duration, .average, .lowerIsBetter, span: 30, 0...120),
        m(.awakenings, .sleep, "Awakenings", "Aufgewacht", "", "eye.circle", .number(decimals: 0), .average, .lowerIsBetter, span: 5, 0...20),
        m(.sleepEfficiency, .sleep, "Sleep efficiency", "Schlafeffizienz", "%", "percent", .number(decimals: 0), .average, .higherIsBetter, span: 20, 60...100),
        m(.heartRateDip, .sleep, "Heart rate dip", "Puls-Absenkung", "%", "arrow.down.right", .number(decimals: 0), .average, .higherIsBetter, span: 10, 0...35),
        m(.bedtime, .sleep, "Fell asleep", "Einschlafzeit", "", "moon.stars", .clock, .average, .neutral, span: 60, -240...240, usual: true),
        m(.wakeTime, .sleep, "Woke up", "Aufwachzeit", "", "sunrise", .clock, .average, .neutral, span: 60, 240...660, usual: true),
        m(.sleepNeed, .sleep, "Sleep need", "Schlafbedarf", "", "target", .duration, .average, .neutral, span: 60, 360...660),
        m(.sleepBank, .sleep, "Sleep bank", "Schlafkonto", "h", "banknote", .signed(decimals: 1), .latest, .higherIsBetter, span: 4, -12...4),
        m(.sleepRegularity, .sleep, "Sleep regularity", "Schlafrhythmus", "%", "calendar.badge.clock", .number(decimals: 0), .latest, .higherIsBetter, span: 20, 30...100),
        m(.napMinutes, .sleep, "Naps", "Nickerchen", "", "zzz", .duration, .sum, .neutral, span: 30, 0...120),

        m(.daytimeStress, .mind, "Daytime stress", "Stress am Tag", "", "sun.max", .number(decimals: 0), .average, .lowerIsBetter, span: 100, 0...100),
        m(.sleepStress, .mind, "Stress asleep", "Stress im Schlaf", "", "moon.circle", .number(decimals: 0), .average, .lowerIsBetter, span: 100, 0...100),
        m(.mindfulMinutes, .mind, "Mindful minutes", "Achtsame Minuten", "", "brain.head.profile", .duration, .sum, .higherIsBetter, span: 10, 0...60),
        m(.mood, .mind, "Mood", "Stimmung", "", "face.smiling", .number(decimals: 1), .average, .higherIsBetter, span: 4, 1...5),
        m(.daylight, .mind, "Daylight", "Tageslicht", "", "sun.max.fill", .duration, .sum, .higherIsBetter, span: 30, 0...240),
        m(.nightNoise, .mind, "Noise at night", "Lärm in der Nacht", "dB", "ear", .number(decimals: 0), .average, .lowerIsBetter, span: 20, 20...80),

        m(.calories, .food, "Calories", "Kalorien", "kcal", "fork.knife", .number(decimals: 0), .sum, .neutral, span: 500, 0...4_000),
        m(.protein, .food, "Protein", "Eiweiß", "g", "fish", .number(decimals: 0), .sum, .higherIsBetter, span: 40, 0...220),
        m(.carbs, .food, "Carbs", "Kohlenhydrate", "g", "birthday.cake", .number(decimals: 0), .sum, .neutral, span: 80, 0...500),
        m(.fat, .food, "Fat", "Fett", "g", "drop", .number(decimals: 0), .sum, .neutral, span: 30, 0...180),
        m(.saturatedFat, .food, "Saturated fat", "Gesättigte Fette", "g", "drop.circle", .number(decimals: 0), .sum, .lowerIsBetter, span: 15, 0...60),
        m(.fiber, .food, "Fibre", "Ballaststoffe", "g", "carrot", .number(decimals: 0), .sum, .higherIsBetter, span: 15, 0...60),
        m(.sugar, .food, "Sugar", "Zucker", "g", "cube", .number(decimals: 0), .sum, .lowerIsBetter, span: 40, 0...200),
        m(.sodium, .food, "Sodium", "Natrium", "mg", "circle.grid.cross", .number(decimals: 0), .sum, .lowerIsBetter, span: 1_000, 0...6_000),
        m(.potassium, .food, "Potassium", "Kalium", "mg", "circle.grid.2x2", .number(decimals: 0), .sum, .higherIsBetter, span: 1_000, 0...6_000),
        m(.water, .food, "Water", "Wasser", "ml", "waterbottle", .number(decimals: 0), .sum, .higherIsBetter, span: 1_000, 0...4_000),
        m(.caffeine, .food, "Caffeine", "Koffein", "mg", "cup.and.saucer.fill", .number(decimals: 0), .sum, .lowerIsBetter, span: 100, 0...600),
        m(.alcohol, .food, "Alcohol", "Alkohol", "g", "wineglass", .number(decimals: 0), .sum, .lowerIsBetter, span: 20, 0...80),
        m(.macroBalance, .food, "Macro balance", "Makro-Balance", "%", "chart.pie", .number(decimals: 0), .average, .higherIsBetter, span: 100, 0...100),
        m(.netEnergy, .food, "Net energy", "Energiebilanz", "kcal", "plusminus", .signed(decimals: 0), .average, .neutral, span: 500, -1_500...1_500),
        m(.glucoseAverage, .food, "Average glucose", "Glukose im Schnitt", "mg/dl", "drop.halffull", .number(decimals: 0), .average, .neutral, span: 20, 60...180),
        m(.glucoseFasting, .food, "Fasting glucose", "Glukose nüchtern", "mg/dl", "sunrise.fill", .number(decimals: 0), .average, .neutral, span: 20, 60...140),
        m(.glucoseVariability, .food, "Glucose variability", "Glukose-Schwankung", "%", "waveform", .number(decimals: 0), .average, .lowerIsBetter, span: 10, 0...50),
        m(.glucoseInRange, .food, "Glucose in range", "Glukose im Bereich", "%", "checkmark.circle", .number(decimals: 0), .average, .higherIsBetter, span: 20, 0...100),

        m(.weight, .body, "Weight", "Gewicht", "kg", "scalemass.fill", .number(decimals: 1), .latest, .neutral, span: 3, 40...150),
        m(.bodyFat, .body, "Body fat", "Körperfett", "%", "figure.arms.open", .number(decimals: 1), .latest, .neutral, span: 4, 5...50),
        m(.leanMass, .body, "Lean mass", "Fettfreie Masse", "kg", "figure.strengthtraining.functional", .number(decimals: 1), .latest, .higherIsBetter, span: 3, 30...110),
        m(.bodyMassIndex, .body, "BMI", "BMI", "", "ruler.fill", .number(decimals: 1), .latest, .neutral, span: 2, 15...45),
        m(.waist, .body, "Waist", "Taille", "cm", "ruler", .number(decimals: 1), .latest, .lowerIsBetter, span: 6, 55...140),
        m(.gripStrength, .body, "Grip strength", "Griffkraft", "kg", "hand.raised.fill", .number(decimals: 1), .latest, .higherIsBetter, span: 6, 5...80),
        m(.systolic, .body, "Blood pressure, upper", "Blutdruck, oberer Wert", "mmHg", "heart.text.clipboard", .number(decimals: 0), .average, .lowerIsBetter, span: 20, 90...180),
        m(.diastolic, .body, "Blood pressure, lower", "Blutdruck, unterer Wert", "mmHg", "heart.text.clipboard.fill", .number(decimals: 0), .average, .lowerIsBetter, span: 20, 50...120),
        m(.bodyTemperature, .body, "Body temperature", "Körpertemperatur", "°C", "thermometer.high", .number(decimals: 1), .average, .neutral, span: 1, 35...41),

        m(.tasksDone, .life, "Tasks done", "Erledigte Aufgaben", "", "checklist", .number(decimals: 0), .sum, .neutral, span: 5, 0...30),
        m(.focusUnits, .life, "Focus time", "Fokuszeit", "", "timer", .duration, .sum, .neutral, span: 60, 0...480),
        m(.spending, .life, "Spending", "Ausgaben", "€", "eurosign.circle", .number(decimals: 0), .sum, .neutral, span: 50, 0...300),
    ]
}
