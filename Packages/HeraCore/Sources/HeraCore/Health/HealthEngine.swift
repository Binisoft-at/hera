import Foundation
import HeraBase
import HeraBio

/// The Health Score: a weighted mean of 13 parts in three pillars, from the last six weeks. What isn't known has no weight, so it is
/// neither zero nor good. A score of another app replaces Hera's own part.
public enum HealthEngine {
    public static let version = "health.v1"
    static let longest = 730
    /// Older days are only kept as lines in the chart.
    static let detailedDays = 45

    /// nil under 18 or without an age.
    public static func standing(on day: DayKey, _ inputs: HealthInputs) -> HealthStanding? {
        standing(on: day, HealthLanes(inputs, from: day, to: day), Sisters(inputs), leftOut: inputs.leftOut)
    }

    /// Everything at once, because it is quick and nothing then depends on the order: at most two years.
    public static func history(_ inputs: HealthInputs) -> HealthHistory {
        var result = HealthHistory(engine: version)
        let known = MetricID.healthInputs.compactMap { inputs.series[$0]?.first } + inputs.journal.values.compactMap { $0.keys.min() }
            + inputs.states.values.compactMap { $0.keys.min() } + inputs.answers.values.values.map(\.answeredOn) + inputs.blood.map(\.day)
        guard let first = known.min(), first <= inputs.today else { return result }
        let start = max(first, inputs.today - longest + 1), sisters = Sisters(inputs)
        let lanes = HealthLanes(inputs, from: start, to: inputs.today)
        for day in DayKey.range(start, inputs.today) {
            guard let standing = standing(on: day, lanes, sisters, leftOut: inputs.leftOut) else { continue }
            if let value = standing.value { result.series[.healthScore, default: MetricSeries()][day] = value }
            for pillar in standing.pillars {
                if let value = pillar.value { result.series[pillar.id.metric, default: MetricSeries()][day] = value }
            }
            if inputs.today - day < detailedDays { result.standings.append(standing) }
        }
        if let today = result.today, today.value == nil { result.daysToGo = daysToGo(inputs, lanes, sisters) }
        return result
    }

    /// Days until there is a total when the next ones go like the last ones. nil when that isn't enough within two weeks.
    private static func daysToGo(_ inputs: HealthInputs, _ lanes: HealthLanes, _ sisters: Sisters) -> Int? {
        let days = 14, lanes = lanes.continued(for: days)
        return (1...days).first { standing(on: inputs.today + $0, lanes, sisters, leftOut: inputs.leftOut)?.value != nil }
    }

    /// Explains the difference between two totals: the points of all parts add up to it.
    public static func changes(from old: HealthStanding, to new: HealthStanding) -> [StandingChange] {
        guard let before = old.value, let after = new.value else { return [] }
        let middle = (before + after) / 2
        return StandingPartID.allCases.compactMap { id in
            let a = old[id], b = new[id], shares = (a?.share ?? 0, b?.share ?? 0)
            // A part that is new or gone has only one value, so it brings no change of its own.
            guard shares.0 > 0 || shares.1 > 0, let start = (shares.0 > 0 ? a?.value : nil) ?? b?.value, let end = (shares.1 > 0 ? b?.value : nil) ?? a?.value else { return nil }
            return StandingChange(id: id, points: (shares.0 + shares.1) / 2 * (end - start) + ((start + end) / 2 - middle) * (shares.1 - shares.0))
        }
    }

    // MARK: One day

    private static func standing(on day: DayKey, _ lanes: HealthLanes, _ sisters: Sisters, leftOut: Set<String>) -> HealthStanding? {
        standing(on: day, lanes.window(on: day), sisters, lanes: lanes, leftOut: leftOut)
    }

    static func standing(on day: DayKey, _ window: HealthWindow, _ sisters: Sisters, lanes: HealthLanes? = nil, leftOut: Set<String> = []) -> HealthStanding? {
        guard let age = window.age, age >= BioAgeEngine.minimumAge else { return nil }
        var parts = ownParts(window), weights: [StandingPartID: Double] = [:]
        for index in parts.indices {
            switch parts[index].id {
            case .wellbeing: parts[index] = sisters.take(.mind, before: day, own: parts[index])
            case .calm: parts[index] = sisters.take(.soul, before: day, own: parts[index])
            case .fitness: parts[index] = sisters.take(.fitness, before: day, own: parts[index])
            case .nutrition: if let lanes { parts[index] = sisters.nameNutrition(lanes, on: day, parts[index]) }
            default: break
            }
        }
        // Maria's Soul has the people in it, so they must not count a second time.
        if let share = sisters.shareWithPeople(before: day), !leftOut.contains(StandingPartID.calm.rawValue), !leftOut.contains(HealthPillar.soul.rawValue),
           let index = parts.firstIndex(where: { $0.id == .connection }), let calm = parts.first(where: { $0.id == .calm }) {
            weights = [.calm: StandingPartID.calm.weight + StandingPartID.connection.weight * share, .connection: StandingPartID.connection.weight * (1 - share)]
            if share == 1 { parts[index] = StandingPart(id: .connection, source: calm.source, own: parts[index].value) }
        }
        let (value, confidence, pillars) = combine(parts, leftOut: leftOut, weights: weights)
        return HealthStanding(day: day, engine: version, value: value, confidence: confidence, pillars: pillars)
    }

    /// Hera's own result of every part, in the order of the pages.
    static func ownParts(_ window: HealthWindow) -> [StandingPart] {
        StandingPartID.allCases.map { id in
            let mix = switch id.pillar {
            case .body: body(id, window)
            case .mind: mind(id, window)
            case .soul: soul(id, window)
            }
            return StandingPart(id: id, value: mix.value, coverage: mix.coverage, own: mix.value, measures: mix.measures)
        }
    }

    /// The only place where parts become pillars and the total. `HealthSteps` uses the same one.
    /// - Parameter weights: other weights than usual, only for this calculation.
    static func combine(_ parts: [StandingPart], leftOut: Set<String>,
                        weights: [StandingPartID: Double] = [:]) -> (value: Double?, confidence: Confidence, pillars: [PillarStanding]) {
        func weight(_ part: StandingPart) -> Double { leftOut.contains(part.id.rawValue) ? 0 : weights[part.id] ?? part.id.weight }
        var pillars = HealthPillar.allCases.map { id -> PillarStanding in
            let own = parts.filter { $0.id.pillar == id }, all = own.reduce(0) { $0 + weight($1) }
            let known = own.reduce(0) { $0 + weight($1) * $1.coverage }
            guard all > 0, known > 0, !leftOut.contains(id.rawValue) else { return PillarStanding(id: id, parts: own) }
            let coverage = known / all, influence = Stats.clamp((coverage - 0.35) / 0.25, 0, 1)
            let value = own.reduce(0) { $0 + weight($1) * $1.coverage * ($1.value ?? 0) } / known
            return PillarStanding(id: id, value: influence > 0 ? value : nil, coverage: coverage, influence: influence, parts: own)
        }
        let counted = pillars.filter { pillar in
            !leftOut.contains(pillar.id.rawValue) && pillar.parts.contains { weight($0) > 0 }
        }.reduce(0) { $0 + $1.id.weight }
        let sum = pillars.reduce(0) { $0 + $1.id.weight * $1.influence }
        let certainty = counted > 0 ? pillars.reduce(0) { $0 + $1.id.weight * $1.coverage } / counted : 0
        let confidence: Confidence = certainty >= 0.8 ? .high : certainty >= 0.6 ? .medium : .low
        guard counted > 0, sum >= 0.4 * counted - 1e-9 else {
            for index in pillars.indices { pillars[index].dropShares() }
            return (nil, confidence, pillars)
        }
        for index in pillars.indices {
            let pillar = pillars[index], known = pillar.parts.reduce(0) { $0 + weight($1) * $1.coverage }
            for part in pillar.parts.indices {
                let own = pillar.parts[part]
                pillars[index].parts[part].share = known > 0 ? pillar.id.weight * pillar.influence / sum * weight(own) * own.coverage / known : 0
            }
        }
        return (pillars.reduce(0) { $0 + $1.id.weight * $1.influence * ($1.value ?? 0) } / sum, confidence, pillars)
    }

    // MARK: Mixing

    /// One thing that goes into a part.
    struct Ingredient {
        static let answers = "answers"

        var measure: HealthMeasure
        var weight: Double
        var coverage: Double

        init?(answer known: Known?, weight: Double = 100, points: (Double) -> Double = { $0 }) {
            self.init(Self.answers, LocalText("From your answers", "Aus deinen Antworten"), .answer, known, weight: weight, points: points)
        }

        /// nil when nothing is known.
        init?(_ metric: MetricID, _ known: Known?, as kind: HealthMeasure.Kind = .metric, weight: Double = 100, points: (Double) -> Double) {
            self.init(metric.rawValue, metric.info.title, kind, metric: metric, known, weight: weight, points: points)
        }

        init?(_ id: String, _ title: LocalText, _ kind: HealthMeasure.Kind, metric: MetricID? = nil, _ known: Known?, weight: Double = 100,
              points: (Double) -> Double) {
            guard let known, known.coverage > 0, known.value.isFinite else { return nil }
            // An answer has no number to show, it is only points.
            measure = HealthMeasure(id: id, title: title, kind: kind, metric: metric, value: id == Self.answers ? nil : known.value, points: Stats.clamp(points(known.value), 0, 100), share: 0)
            self.weight = weight
            coverage = known.coverage
        }
    }

    struct Mix {
        var value: Double?
        var coverage = 0.0
        var measures: [HealthMeasure] = []
    }

    /// The mean of what is known.
    /// - Parameter full: the share of all weights that is enough to know the part.
    static func mix(_ items: [Ingredient?], enough full: Double = 1) -> Mix {
        let items = items.compactMap { $0 }, known = items.reduce(0) { $0 + $1.weight * $1.coverage }
        guard known > 0 else { return Mix() }
        let measures = items.map { item in
            var measure = item.measure
            measure.share = item.weight * item.coverage / known
            return measure
        }
        return Mix(value: measures.reduce(0) { $0 + $1.share * $1.points }, coverage: Stats.clamp(known / 100 / full, 0, 1), measures: measures)
    }

    /// An answer from the questionnaire fills the gap until something is measured.
    static func blend(_ measured: Mix, with answer: Ingredient?) -> Mix {
        guard let answer else { return measured }
        let gap = (1 - measured.coverage) * answer.coverage, coverage = measured.coverage + gap
        guard gap > 0 else { return measured }
        var line = answer.measure
        line.share = gap / coverage
        let measures = measured.measures.map { measure in
            var measure = measure
            measure.share *= measured.coverage / coverage
            return measure
        }
        return Mix(value: (measured.coverage * (measured.value ?? 0) + gap * line.points) / coverage, coverage: coverage, measures: measures + [line])
    }
}

private extension PillarStanding {
    /// Without a total nothing has a share of it.
    mutating func dropShares() { for index in parts.indices { parts[index].share = 0 } }
}

extension MetricID {
    /// Everything the Health Score looks at.
    static let healthInputs: [MetricID] = [
        .sleepScore, .recovery, .restingHeartRate, .steps, .daytimeHeartRate, .zones23Minutes, .zones45Minutes, .strengthMinutes, .vo2Max, .nutrition, .alcohol,
        .waist, .weight, .bodyMassIndex, .bodyFat, .systolic, .diastolic, .mood, .stress, .daylight, .mindfulMinutes,
    ]
}
