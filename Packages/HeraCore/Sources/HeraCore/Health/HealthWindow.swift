import Foundation
import HeraBase
import HeraBio
import HeraLoad

/// A mean and how much of what it needs is known, 0…1.
struct Known: Equatable, Sendable {
    var value: Double
    var coverage: Double

    init(_ value: Double, _ coverage: Double = 1) {
        self.value = value
        self.coverage = coverage
    }

    func with(_ change: (Double) -> Double) -> Known { Known(change(value), coverage) }
}

/// What the last six weeks come to on one day. The parts are calculated from this alone, so a suggestion can change one number in here
/// and ask the same formulas again.
struct HealthWindow: Equatable, Sendable {
    var age: Double?
    var sex: BiologicalSex?

    // Body
    var sleep, recovery: Known?
    /// Percentile for age and sex.
    var vo2: Known?
    /// The value behind it, only to show.
    var vo2Max: Double?
    var restingRate: Known?
    /// Minutes a week in zones 2 and 3, and twice those in zones 4 and 5.
    var cardio: Known?
    /// Minutes a week in zones 4 and 5. Already part of `cardio`.
    var hard: Double?
    var strength: Known?
    var steps: Known?
    /// A score. The second one comes from the questionnaire.
    var nutrition, nutritionAnswer: Known?
    var waistRatio, bmi: Known?
    /// Little body fat: then the weight is muscle, and a high BMI says nothing.
    var isLean = false
    var systolic, diastolic: Known?
    /// mmol/L and percent.
    var ldl, hba1c: Known?
    var smoking: BioSmoking?
    var smokingCoverage = 0.0
    /// Grams a week.
    var alcohol, alcoholAnswer: Known?

    // Mind
    /// One to five.
    var mood, pressure, vigour: Known?
    /// Points.
    var stressAnswer: Known?
    var stress: Known?
    /// Minutes a day.
    var daylight: Known?

    // Soul
    /// Days a week.
    var people, gratitude, nature: Known?
    /// Points.
    var support: Known?
    /// One to five.
    var worthwhile: Known?
    /// Minutes a week.
    var quiet: Known?
}

/// Every input as one number per day, laid out once for the whole history. NaN = nothing known.
struct HealthLanes {
    /// How many days go in, and after how many a day counts half.
    static let window = 42, halfLife = 14.0
    private static let weights = (0..<window).map { pow(2, -Double($0) / halfLife) }

    /// The day of the first number in every lane.
    let first: DayKey
    private let inputs: HealthInputs
    private(set) var sleep, recovery, restingRate, steps, cardio, hard, strength, nutrition, alcohol: [Double]
    private(set) var mood, pressure, vigour, stress, daylight: [Double]
    private(set) var people, gratitude, nature, worthwhile, quiet: [Double]
    private let vo2Readings: [DayKey: Double]
    /// Days with a quiet practice, oldest first.
    private let practice: [DayKey]

    /// - Parameter start: the first day a window is asked for.
    init(_ inputs: HealthInputs, from start: DayKey, to end: DayKey) {
        self.inputs = inputs
        first = start - Self.window
        let days = DayKey.range(first, end)
        func lane(_ value: (DayKey) -> Double?) -> [Double] { days.map { value($0).flatMap { $0.isFinite ? $0 : nil } ?? .nan } }
        let sick = lane { inputs.sickDays.contains($0) ? 1 : nil }
        /// A day in bed says nothing about how somebody lives.
        func well(_ lane: [Double]) -> [Double] { zip(lane, sick).map { $1.isNaN ? $0 : .nan } }
        func series(_ metric: MetricID, _ range: ClosedRange<Double>) -> [Double] {
            guard let series = inputs.series[metric] else { return lane { _ in nil } }
            return lane { series[$0].flatMap { range.contains($0) ? $0 : nil } }
        }
        func answers(_ id: String, _ range: ClosedRange<Double> = 0...1) -> [Double] {
            guard let answers = inputs.journal[id] else { return lane { _ in nil } }
            return lane { answers[$0].flatMap { range.contains($0) ? $0 : nil } }
        }
        func merged(_ a: [Double], _ b: [Double], _ both: (Double, Double) -> Double) -> [Double] {
            zip(a, b).map { $0.isNaN ? $1 : $1.isNaN ? $0 : both($0, $1) }
        }

        sleep = well(series(.sleepScore, 0...100))
        recovery = well(series(.recovery, 0...100))
        restingRate = series(.restingHeartRate, 25...150)
        steps = well(series(.steps, 0...200_000))
        let worn = well(series(.daytimeHeartRate, 25...220)), easy = series(.zones23Minutes, 0...1_440), peak = series(.zones45Minutes, 0...1_440)
        // With the watch on, no minutes means none. Without it nobody knows.
        hard = zip(worn, peak).map { $0.isNaN ? .nan : $1.isNaN ? 0 : $1 }
        cardio = zip(hard, easy).map { $0.isNaN ? .nan : 2 * $0 + ($1.isNaN ? 0 : $1) }
        // An iPhone alone counts steps but no training. No minutes means none with the watch on, or once a session was recorded.
        let lifted = series(.strengthMinutes, 0...1_440), firstLift = inputs.series[.strengthMinutes]?.dictionary(to: end).filter { $0.value > 0 }.keys.min()
        strength = zip(zip(steps, worn), zip(days, lifted)).map { known, given in
            if known.0.isNaN { return .nan }
            if given.1 > 0 { return given.1 }
            return !known.1.isNaN || firstLift.map { $0 <= given.0 } ?? false ? 0 : .nan
        }
        let food = series(.nutrition, 0...100)
        nutrition = zip(days, food).map { inputs.openFoodDays.contains($0) ? .nan : $1 }
        let drunk = (inputs.series[.alcohol]?.dictionary(to: end) ?? [:]).filter { (0...1_000).contains($0.value) }
        let grams = AlcoholDays.grams(drunk, logged: AlcoholDays.logged(series: inputs.series, journal: inputs.journal), today: inputs.today)
        alcohol = lane { grams[$0] }

        mood = series(.mood, 1...5)
        pressure = merged(answers("stressFelt", 1...5), answers("anxiety", 1...5)) { ($0 + $1) / 2 }
        vigour = merged(answers("energyFelt", 1...5), lane { inputs.checkInEnergy[$0].flatMap { (1...5).contains($0) ? $0 : nil } }) { answer, _ in answer }
        stress = well(series(.stress, 0...100))
        let sun = series(.daylight, 0...1_440)
        daylight = zip(worn, sun).map { $1.isNaN && !$0.isNaN ? 0 : $1 }

        people = merged(answers("socialTime"), answers("familyTime"), max)
        gratitude = answers("gratitude")
        nature = answers("natureTime")
        worthwhile = answers("worthwhile", 1...5)
        let minutes = inputs.series[.mindfulMinutes]?.dictionary(to: end).filter { $0.value > 0 && $0.value <= 1_440 } ?? [:]
        practice = minutes.keys.sorted()
        let began = practice.first
        // Never practised is unknown, not zero.
        quiet = lane { day in began.flatMap { day >= $0 ? minutes[day] ?? 0 : nil } }
        vo2Readings = inputs.series[.vo2Max]?.dictionary(from: first - 90, to: end) ?? [:]
        hasDaylight = sun.map { !$0.isNaN }
    }

    /// Whether the watch really measured daylight that day.
    private let hasDaylight: [Bool]

    /// Nights end this morning, days end yesterday: so the number stands still all day.
    private enum Kind { case night, day }

    func place(of day: DayKey) -> Int { day - first }

    private func mean(_ lane: [Double], _ kind: Kind, on day: DayKey) -> Known? {
        let newest = place(of: kind == .night ? day : day - 1)
        var sum = 0.0, total = 0.0, count = 0, age = Self.window
        for (back, weight) in Self.weights.enumerated() {
            let index = newest - back
            guard index >= 0, index < lane.count, !lane[index].isNaN else { continue }
            sum += weight * lane[index]
            total += weight
            count += 1
            age = min(age, back)
        }
        guard total > 0 else { return nil }
        let known = kind == .night ? Double(count - 2) / 8 : Double(count - 3) / 11
        return Known(sum / total, Stats.clamp(known, 0, 1) * Stats.clamp(Double(Self.window - age) / 21, 0, 1))
    }

    /// The values of one lane in the window, for "as good as on your better days".
    func values(_ lane: [Double], nights: Bool, on day: DayKey) -> [Double] {
        let newest = place(of: nights ? day : day - 1)
        return (0..<Self.window).map { newest - $0 }.filter(lane.indices.contains).map { lane[$0] }.filter { !$0.isNaN }
    }

    func window(on day: DayKey) -> HealthWindow {
        let answers = inputs.answers, series = inputs.series, yesterday = day - 1
        var result = HealthWindow(age: inputs.profile.exactAge(on: day), sex: inputs.profile.sex)
        /// Answers count fully for a year and are gone after two.
        func strength(_ given: DayKey) -> Double { given > day ? 0 : Stats.clamp(Double(730 - (day - given)) / 365, 0, 1) }
        func answer(_ value: Double, _ given: DayKey, _ share: Double) -> Known { Known(value, share * strength(given)) }
        /// Full while it is new, then fading: for things that are measured now and then.
        func dated(_ value: (day: DayKey, value: Double)?, full: Int, gone: Int) -> Known? {
            value.map { Known($0.value, Stats.clamp(Double(gone - (day - $0.day)) / Double(gone - full), 0, 1)) }
        }

        result.sleep = mean(sleep, .night, on: day)
        result.recovery = mean(recovery, .night, on: day)
        if !answers.takes(.betaBlocker) { result.restingRate = mean(restingRate, .night, on: day) }
        if let value = VO2MaxRating.current(on: yesterday, readings: vo2Readings), let sex = inputs.profile.sex, let age = inputs.profile.age(on: day),
           let rating = VO2MaxRating(vo2Max: value, age: age, sex: sex), let newest = series[.vo2Max]?.latest(on: yesterday, within: 90) {
            result.vo2 = dated((newest.day, rating.percentile), full: 28, gone: 90)
            result.vo2Max = value
        }
        result.cardio = mean(cardio, .day, on: day)?.with { 7 * $0 }
        result.hard = mean(hard, .day, on: day).map { 7 * $0.value }
        result.strength = mean(self.strength, .day, on: day)?.with { 7 * $0 }
        result.steps = mean(steps, .day, on: day)
        result.nutrition = mean(nutrition, .day, on: day)
        result.nutritionAnswer = answers.nutritionScore().map { answer($0.value, $0.day, 0.35) }
        measureBody(&result, on: day, dated: dated)
        if let smoking = answers.smoking(on: day) {
            result.smoking = smoking.value
            result.smokingCoverage = strength(smoking.day)
        }
        result.alcohol = mean(alcohol, .day, on: day)?.with { 7 * $0 }
        result.alcoholAnswer = answers.alcoholGramsPerDay().map { answer(7 * $0.value, $0.day, 0.35) }

        result.mood = mean(mood, .day, on: day)
        result.pressure = mean(pressure, .day, on: day)
        result.vigour = mean(vigour, .day, on: day)
        result.stressAnswer = points(["none": 90, "some": 65, "much": 40, "overwhelming": 20], .stress).map { answer($0.value, $0.day, 0.35) }
        result.stress = mean(stress, .day, on: day)
        // Without a single value the watch can't measure daylight at all.
        let newest = place(of: yesterday)
        if (0..<Self.window).contains(where: { hasDaylight.indices.contains(newest - $0) && hasDaylight[newest - $0] }) {
            result.daylight = mean(daylight, .day, on: day)
        }

        result.people = mean(people, .day, on: day)?.with { 7 * $0 }
        let company = [points(["several": 95, "one": 75, "nobody": 30], .support), points(["rarely": 90, "sometimes": 60, "often": 25], .lonely)].compactMap { $0 }
        if let value = Stats.mean(company.map(\.value)), let given = company.map(\.day).min() { result.support = answer(value, given, 0.6) }
        result.nature = mean(nature, .day, on: day)?.with { 7 * $0 }
        result.worthwhile = mean(worthwhile, .day, on: day)
        result.gratitude = mean(gratitude, .day, on: day)?.with { 7 * $0 }
        // Who never meditates loses nothing, and who stops sees it fade out instead of fall.
        if let began = practice.first, let last = practice.last(where: { $0 < day }), let minutes = mean(quiet, .day, on: day) {
            let coverage = Stats.clamp(Double(day - began) / 14, 0, 1) * Stats.clamp(Double(56 - (day - last)) / 28, 0, 1)
            result.quiet = Known(7 * minutes.value, coverage)
        }
        return result
    }

    /// The points of a chosen answer.
    private func points(_ table: [String: Double], _ id: BioQuestionID) -> (value: Double, day: DayKey)? {
        guard let given = inputs.answers[id], let value = inputs.answers.choices(id).first.flatMap({ table[$0] }) else { return nil }
        return (value, given.answeredOn)
    }

    /// Waist, weight, blood pressure and blood values: whatever was measured last.
    private func measureBody(_ result: inout HealthWindow, on day: DayKey, dated: ((day: DayKey, value: Double)?, Int, Int) -> Known?) {
        let answers = inputs.answers, series = inputs.series
        func latest(_ metric: MetricID, _ question: BioQuestionID?, _ range: ClosedRange<Double>) -> (day: DayKey, value: Double)? {
            let measured = series[metric]?.latest(on: day, within: 540)
            let given = question.flatMap { id in answers[id].flatMap { answer in answers.number(id).map { (day: answer.answeredOn, value: $0) } } }
            return [measured, given].compactMap { $0 }.filter { $0.day <= day && range.contains($0.value) }.max { $0.day < $1.day }
        }
        if !answers.isPregnant(sex: inputs.profile.sex) {
            let height = inputs.profile.heightCm ?? answers.number(.height)
            if let height, height > 100, height < 250 {
                result.waistRatio = dated(latest(.waist, .waist, 40...250).map { ($0.day, $0.value / height) }, 180, 540)
                result.bmi = dated(latest(.weight, .weight, 25...400).map { ($0.day, $0.value / (height / 100 * height / 100)) }, 180, 540)
            }
            if result.bmi == nil { result.bmi = dated(latest(.bodyMassIndex, nil, 10...90), 180, 540) }
            if let fat = latest(.bodyFat, nil, 2...70)?.value, let sex = inputs.profile.sex { result.isLean = fat < (sex == .male ? 20 : 30) }
        }
        func pressure(_ metric: MetricID, _ range: ClosedRange<Double>) -> Known? {
            guard let readings = series[metric]?.readings(until: day, within: 365).filter({ range.contains($0.value) }).suffix(5), let newest = readings.last,
                  let median = Stats.median(readings.map(\.value)) else { return nil }
            return dated((newest.day, median), 180, 365)
        }
        result.systolic = pressure(.systolic, 60...260)
        result.diastolic = pressure(.diastolic, 30...180)
        func blood(_ marker: String, _ range: ClosedRange<Double>) -> Known? {
            let newest = inputs.blood.filter { $0.marker == marker && $0.day <= day && range.contains($0.value) }.max { $0.day < $1.day }
            return dated(newest.map { ($0.day, $0.value) }, 365, 1_095)
        }
        result.ldl = blood("ldl", 0.2...15)
        result.hba1c = blood("hba1c", 3...20)
    }

    /// The same lanes when the coming days go like the last ones: a value of the last two days comes again every day.
    func continued(for count: Int) -> HealthLanes {
        var result = self
        func longer(_ lane: [Double]) -> [Double] {
            lane + Array(repeating: lane.suffix(3).last { !$0.isNaN } ?? .nan, count: count)
        }
        for path in Self.paths { result[keyPath: path] = longer(self[keyPath: path]) }
        return result
    }

    private static let paths: [WritableKeyPath<HealthLanes, [Double]>] = [
        \.sleep, \.recovery, \.restingRate, \.steps, \.cardio, \.hard, \.strength, \.nutrition, \.alcohol, \.mood, \.pressure, \.vigour, \.stress, \.daylight,
        \.people, \.gratitude, \.nature, \.worthwhile, \.quiet,
    ]
}
