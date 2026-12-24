import Foundation
import HeraBase

/// The scores of Maria, George and Nina inside the Health Score. Each of theirs replaces Hera's own part, so there is never a second number.
struct Sisters {
    /// Their score is a slow number already, so it is taken as it is: fully for two weeks, then fading until six weeks.
    static let fresh = 14, gone = 42
    /// George's parts change more, so Hera takes their mean.
    static let fitnessDays = 14

    private let scores: [SisterScoreKind: [DayKey: SisterScore]]
    /// Which days have a score, to find the newest one quickly.
    private let days: [SisterScoreKind: MetricSeries]

    init(_ inputs: HealthInputs) {
        scores = inputs.states.mapValues { $0.filter { !$0.value.isRunning } }
        days = scores.mapValues { MetricSeries($0.mapValues(\.value)) }
    }

    /// The newest finished score before a day, and how much it counts.
    private func newest(_ kind: SisterScoreKind, before day: DayKey) -> (score: SisterScore, fade: Double)? {
        guard let found = days[kind]?.latest(on: day - 1, within: Self.gone), let score = scores[kind]?[found.day] else { return nil }
        let fade = Stats.clamp(Double(Self.gone - (day - 1 - found.day)) / Double(Self.gone - Self.fresh), 0, 1)
        return fade > 0 ? (score, fade) : nil
    }

    /// How much Maria's Soul stands for the time with people as well. nil when it isn't in there.
    func shareWithPeople(before day: DayKey) -> Double? {
        guard let (score, fade) = newest(.soul, before: day), score.parts.contains(where: { $0.id == StandingPartID.connection.rawValue }) else { return nil }
        return fade
    }

    func take(_ kind: SisterScoreKind, before day: DayKey, own: StandingPart) -> StandingPart {
        guard let (newest, fade) = newest(kind, before: day) else { return own }
        var value = newest.value, parts = newest.parts
        if kind == .fitness {
            guard let trained = trainedParts(until: newest.day) else { return own }
            (value, parts) = (trained.reduce(0) { $0 + $1.value * $1.weight } / trained.reduce(0) { $0 + $1.weight }, trained)
        }
        let trust = switch newest.confidence { case .high: 1.0; case .medium: 0.8; case .low: 0.5 }
        let theirs = fade * trust, ours = (1 - fade) * own.coverage, all = parts.reduce(0) { $0 + $1.weight }
        var result = own
        result.value = (theirs * value + ours * (own.value ?? 0)) / (theirs + ours)
        result.coverage = theirs + ours
        result.source = .app(kind.app, day: newest.day)
        result.measures = parts.map {
            HealthMeasure(id: $0.id, title: $0.title, kind: .points, value: $0.value, points: $0.value, share: all > 0 ? $0.weight / all : 0)
        }
        return result
    }

    /// Endurance, strength and regularity over two weeks. George's own number also has sleep, recovery and body values in it, and those already
    /// count in other parts of the Health Score. nil when less than two of the three are known.
    private func trainedParts(until newest: DayKey) -> [SisterScorePart]? {
        let entries = newest.lastDays(Self.fitnessDays).compactMap { scores[.fitness]?[$0] }
        let parts = HeraFitnessParts.counted.compactMap { id -> SisterScorePart? in
            let days = entries.compactMap { entry in entry.parts.first { $0.id == id } }
            guard var part = days.last, let mean = Stats.mean(days.map(\.value)) else { return nil }
            part.value = mean
            return part
        }
        return parts.count >= 2 && parts.contains { $0.weight > 0 } ? parts : nil
    }

    /// Nina's days are already in the nutrition scores. Here it is only said when most of the weight comes from her.
    func nameNutrition(_ lanes: HealthLanes, on day: DayKey, _ part: StandingPart) -> StandingPart {
        guard let hers = scores[.nutrition], !hers.isEmpty, part.coverage > 0 else { return part }
        var weight = 0.0, all = 0.0, newest: DayKey?
        for back in 0..<HealthLanes.window {
            let date = day - (back + 1), index = lanes.place(of: date)
            guard lanes.nutrition.indices.contains(index), !lanes.nutrition[index].isNaN else { continue }
            let share = pow(2, -Double(back) / HealthLanes.halfLife)
            all += share
            if hers[date] != nil {
                weight += share
                newest = newest ?? date
            }
        }
        guard let newest, weight > all / 2 else { return part }
        var result = part
        result.source = .app(.nina, day: newest)
        return result
    }
}
