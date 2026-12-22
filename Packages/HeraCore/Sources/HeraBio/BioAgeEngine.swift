import Foundation
import HeraBase

/// Biological Age: at which age does an average person of the same sex have this person's risk?
///
/// Every item is turned into years with a published curve, weighted by how much of the effect Hera believes, how good
/// the data are and how much it shares with other items, and added up. Blood is one item among them.
public enum BioAgeEngine {
    /// Stored with every result. Change it with every change of a curve or rule, then call `recompute`.
    public static let algorithm = "bioage.v1"
    /// Below this confidence (percent) the guesses outweigh the data, so there is a checklist instead of a number.
    public static let minimumConfidence = 40.0
    /// Two weeks are the least that say something about habits.
    public static let minimumDays = 14
    /// The curves come from adults.
    public static let minimumAge = 18.0
    /// Added to the uncertainty when the sex is not known and both are averaged, in years.
    static let unknownSexSD = 1.0
    /// Added to the range when illnesses make the comparison fit less well, in years.
    static let otherConditionsWidth = 1.0

    /// The result for the week of `day`.
    ///
    /// Call it as often as you like: within a week it returns the stored result unchanged, unless blood values, answers,
    /// hand-measured values or the person's data are new. Then only those are exchanged and `updates` says why. Store
    /// the result with `history.storing(result)`.
    public static func evaluate(_ inputs: BioInputs, on day: DayKey, history: [BioAgeResult] = []) -> BioAgeResult {
        let week = BioWeek.update(for: day)
        var used = inputs.cleaned(until: day, week: week)
        var updates: [BioUpdateReason] = []
        // A week without a number isn't fixed yet: whoever adds the missing data shouldn't wait for Monday.
        if let current = history.last(where: { $0.week == week && $0.algorithm == algorithm }), current.hasNumber {
            let changes = used.eventChanges(since: current.inputs, week: week)
            guard !changes.isEmpty else { return current }
            used = current.inputs.replacingEvents(from: used)
            updates = BioUpdateReason.allCases.filter { changes.contains($0) || current.updates.contains($0) }
        }
        return compute(used, week: week, computedOn: day, updates: updates, history: history)
    }

    /// The whole history again from the stored inputs, oldest first. Needed after the algorithm changed, so the chart never
    /// shows a jump that isn't one.
    public static func recompute(_ history: [BioAgeResult]) -> [BioAgeResult] {
        var result: [BioAgeResult] = []
        for old in history.sorted(by: { $0.week < $1.week }) {
            result.append(compute(old.inputs, week: old.week, computedOn: old.computedOn, updates: old.updates, history: result))
        }
        return result
    }

    /// Points of confidence an item can give (all items together give 100).
    static func points(of item: BioItemID) -> Double {
        BioCombiner.bundled?.item(item)?.points ?? 0
    }

    // MARK: One result

    private static func compute(_ inputs: BioInputs, week: DayKey, computedOn: DayKey, updates: [BioUpdateReason],
                                history: [BioAgeResult]) -> BioAgeResult {
        var result = BioAgeResult(algorithm: algorithm, week: week, computedOn: computedOn, updates: updates, status: .ready,
                                  confidence: 0, items: [], gaps: [], notes: [], rejected: [], shown: [], inputs: inputs)
        guard let combiner = BioCombiner.bundled else {
            result.status = .unavailable
            return result
        }
        guard let birthDay = inputs.birthDay ?? inputs.answers.birthDay, birthDay <= week else {
            result.status = .needsBirthDay
            return result
        }
        let age = Double(week - birthDay) / 365.25
        result.calendarAge = age
        if age < minimumAge {
            result.status = .tooYoung
            return result
        }
        if inputs.answers.isPregnant(sex: inputs.sex) {
            result.status = .pregnancy
            return result
        }
        let run = BioRun(inputs, week: week, age: age, combiner: combiner)
        let sum = run.sum
        result.confidence = run.confidence
        result.items = run.items
        result.zones23Years = run.items.first { $0.id == .mvpa }?.years.map { _ in sum.zones23 }
        result.zones45Years = result.zones23Years.map { _ in sum.zones45 }
        result.blood = run.blood
        result.gaps = run.gaps
        result.notes = run.notes
        result.rejected = run.reader.blood.rejected.filter { run.reader.blood.age($0.day) < BioQuality.lastDay }
        result.shown = shownValues(inputs)
        let days = inputs.knownDays
        guard days >= minimumDays else {
            result.status = .tooFewDays(have: days, need: minimumDays)
            return result
        }
        guard run.confidence >= minimumConfidence else {
            result.status = .tooLittleData
            return result
        }
        result.rawDelta = sum.raw
        result.delta = sum.delta
        result.heraAge = max(minimumAge, age + sum.delta)
        result.halfWidth80 = BioCombiner.rangeFactor * sum.sigma + (inputs.answers.hasOtherConditions ? otherConditionsWidth : 0)
        result.pace = pace(inputs, week: week, history: history, combiner: combiner)
        return result
    }

    private static func shownValues(_ inputs: BioInputs) -> [BioShownValue] {
        // Heart rate variability is not counted: the watch measures short samples, studies used 5-minute or 24-hour
        // recordings, and it overlaps with the resting heart rate.
        var result: [BioShownValue] = []
        if let hrv = inputs.hrv, hrv.count >= 5, (1...400).contains(hrv.value) { result.append(BioShownValue(id: .hrv, value: hrv.value)) }
        if let diastolic = inputs.bloodPressure?.diastolic, (30...180).contains(diastolic) {
            result.append(BioShownValue(id: .diastolic, value: diastolic))
        }
        return result
    }

    // MARK: Pace

    /// Compares like with like: only items the watch measures by itself, only those known now and in at least 12 of the
    /// last 26 weeks, each at full quality. Otherwise a new blood test or a week without the watch would look like ageing.
    private static func pace(_ inputs: BioInputs, week: DayKey, history: [BioAgeResult], combiner: BioCombiner) -> BioPace? {
        let first = week - 7 * (BioPace.windowWeeks - 1)
        var weeks: [DayKey: BioInputs] = [:]
        for old in history where old.week >= first && old.week < week && old.algorithm == algorithm { weeks[old.week] = old.inputs }
        weeks[week] = inputs
        guard weeks.count >= BioPace.minimumWeeks else { return nil }
        let entries = Dictionary(uniqueKeysWithValues: weeks.map { ($0.key, BioRun.watchEntries($0.value, week: $0.key)) })
        guard let now = entries[week], let birthDay = inputs.birthDay ?? inputs.answers.birthDay else { return nil }
        let sexes = (inputs.sex ?? inputs.answers.sex).map { [$0] } ?? BiologicalSex.allCases
        let steady = now.keys.filter { id in entries.values.lazy.filter { $0[id] != nil }.count >= BioPace.minimumWeeks }
        guard !steady.isEmpty else { return nil }
        let points = entries.compactMap { monday, all -> (week: Int, years: Double)? in
            let same = all.filter { steady.contains($0.key) }
            guard same.count == steady.count else { return nil }
            let age = Double(monday - birthDay) / 365.25
            let years = sexes.map { combiner.sum(same, for: BioPerson(age: age, sex: $0)).raw }
            return Stats.mean(years).map { (week: monday.number / 7, years: $0) }
        }
        return BioPace.calculate(points)
    }
}
