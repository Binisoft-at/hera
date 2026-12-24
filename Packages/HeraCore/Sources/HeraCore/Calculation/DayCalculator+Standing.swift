import Foundation
import HeraBase
import HeraBio

public extension DayCalculator {
    /// A number for a wish to work out the Health Score. When several come quickly, only the newest one counts.
    func askForStanding() -> Int {
        wishes += 1
        return wishes
    }

    func isNewest(_ wish: Int) -> Bool { wish == wishes }

    /// The Health Score alone, after an answer or a corrected value that no other score needs.
    func refreshStanding(inputs: CalculationInputs) async throws -> HealthHistory {
        let before = ended
        var series = try await store.allSeries()
        let health = try await standing(inputs, series: series, today: try await store.records(from: inputs.today, to: inputs.today).last)
        // A run works it out itself, and it knows the newer days.
        guard runs == 0, ended == before else { return health }
        series.take(health)
        try await store.store(series: series)
        try await store.cache(try JSONEncoder().encode(health), for: HealthHistory.key)
        return health
    }

    internal func standing(_ inputs: CalculationInputs, series: [MetricID: MetricSeries], today: DayRecord?) async throws -> HealthHistory {
        let maria = await sisterBook(.maria), george = await sisterBook(.george), nina = await sisterBook(.nina), person = inputs.person
        let states: [SisterScoreKind: [DayKey: SisterScore]] = [
            .mind: maria.byDay(.mind), .soul: maria.byDay(.soul), .fitness: george.byDay(.fitness), .nutrition: nina.byDay(.nutrition),
        ]
        var open: Set<DayKey> = Set(nina.scores.filter(\.isRunning).map(\.day)).union([inputs.today])
        for (day, food) in person.foodDays where food == .running || food == .markedIncomplete { if let day = DayKey(day) { open.insert(day) } }
        let values = HealthInputs(
            today: inputs.today, profile: person.profile, answers: person.answers, series: series,
            journal: Dictionary(uniqueKeysWithValues: HealthJournal.ids.map { ($0, inputs.numbers($0)) }),
            checkInEnergy: inputs.checkIns.compactMapValues { $0.energy.map(Double.init) }, sickDays: Set(inputs.modes.filter { $0.value == .sick }.keys),
            openFoodDays: open, blood: inputs.blood, states: states, leftOut: person.health.leftOut)
        var history = HealthEngine.history(values)
        if let known = george.fitness, inputs.today - known.day < Sisters.gone { history.fitness = known }
        if let standing = history.today {
            history.steps = HealthSteps.next(standing, inputs: values, context: await stepContext(inputs, series: series, today: today))
        }
        return history
    }

    /// Who the suggestions are for, and what speaks against some of them today.
    private func stepContext(_ inputs: CalculationInputs, series: [MetricID: MetricSeries], today: DayRecord?) async -> HealthStepContext {
        var choices = inputs.person.health
        // What stands there now keeps a small lead, so the list doesn't change with every point.
        let last = try? await store.cached(HealthHistory.key).flatMap { try? JSONDecoder().decode(HealthHistory.self, from: $0) }
        choices.shown = last?.steps.map(\.id.rawValue) ?? []
        let odd = today?.tiles.filter { $0.range.status == .lower || $0.range.status == .higher }.count ?? 0
        let pressure = BloodPressureSummary(upper: series[.systolic] ?? MetricSeries(), lower: series[.diastolic] ?? MetricSeries(), on: inputs.today)
        return HealthStepContext(goals: inputs.goals, runningPrograms: inputs.runningPrograms, choices: choices,
                                 isPausing: inputs.modes[inputs.today] == .sick || today?.fatigue != nil || odd >= 2,
                                 isPregnant: inputs.person.answers.isPregnant(sex: inputs.person.profile.sex), isUrgent: pressure?.isVeryHigh == true,
                                 needsKindWords: inputs.person.answers.needsKindWords)
    }
}

extension [MetricID: MetricSeries] {
    /// The four lines of the Health Score. One that isn't known any more must not stay.
    public mutating func take(_ health: HealthHistory) {
        for metric in [MetricID.healthScore] + HealthPillar.allCases.map(\.metric) { self[metric] = health.series[metric] }
    }
}
