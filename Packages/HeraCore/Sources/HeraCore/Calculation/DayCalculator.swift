import Foundation
import HeraBase
import HeraBio
import HeraJournal
import HeraReadiness
import HeraSleep

public struct CalculationResult: Sendable {
    public var range: ClosedRange<DayKey>
    /// The newest days of the range, at most `DayCalculator.keptRecords`.
    public var records: [DayRecord]
    public var series: [MetricID: MetricSeries]
    public var bioAge: [BioAgeResult]
    public var tonight: TonightPlan
    public var isFull: Bool
}

/// Turns stored days into stored results, one run after the other, away from the main thread.
public actor DayCalculator {
    /// Days of records a run hands back; older ones are read from the store when a page needs them.
    public static let keptRecords = 45
    /// Days kept in memory at a time while calculating.
    static let stretch = 14
    static let stateKey = "calculation.state", insightKey = "insights"

    private struct State: Codable {
        /// The history was calculated once more after the first six weeks, when the highest heart rate is known for good.
        var isSettled = false
    }

    private let store: any DayStore

    public init(store: any DayStore) { self.store = store }

    /// True when everything has to be calculated again: an engine changed, or the first six weeks are over.
    public func needsFullRun(_ inputs: CalculationInputs) async throws -> Bool {
        let engines = try await store.storedEngines()
        guard !engines.isEmpty else { return try await store.healthSpan() != nil }
        guard engines == [DayRun.engines] else { return true }
        let state = await state()
        return !state.isSettled && inputs.today > inputs.person.startedOn + 42
    }

    /// Calculates from `first` up to today; nil = the whole history.
    ///
    /// Recovery of earlier mornings stays as it was, unless `corrects` says that the person changed something about them.
    public func run(from first: DayKey?, inputs: CalculationInputs, corrects: Bool = false,
                    onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> CalculationResult {
        let today = inputs.today, fileDays = try await store.fileDays()
        let span = try await store.healthSpan()
        let earliest = min(today, [span?.lowerBound, fileDays.map(\.day).min().flatMap { DayKey($0) }].compactMap { $0 }.min() ?? today)
        let isFull = first == nil
        let start = min(today, max(earliest, first ?? earliest))
        let range = start...today

        let before = try await slimDays(from: start - DayRun.slimDaysBefore, to: today + 1)
        let memories = try await store.memories(from: start - DayRun.memoryDays, to: start - 1)
        var frozen: [DayKey: RecoveryDay] = [:]
        if !isFull, !corrects {
            for record in try await store.records(from: start, to: today) { frozen[record.day] = record.recovery }
        }
        var facts: [DayKey: AppFacts] = [:]
        for (text, files) in Dictionary(grouping: try await store.files(from: start, to: today), by: \.day) {
            guard let day = DayKey(text) else { continue }
            facts[day] = AppFacts.combine(day: day, files: files, timeZone: inputs.timeZone)
        }
        let context = inputs.context(facts: facts, fileDays: fileDays, frozen: frozen)
        var run = DayRun(range: range, slim: before, memories: memories, context: context)

        var series = isFull ? [:] : try await store.allSeries()
        for metric in series.keys { for day in DayKey.range(start, today) { series[metric]?[day] = nil } }
        var kept: [DayRecord] = [], fresh: [DayMemory] = []
        var day = start
        while day <= today {
            try Task.checkCancellation()
            let last = min(today, day + (Self.stretch - 1))
            let days = try await store.healthDays(from: day - 2, to: last + 1)
            let results = run.calculate(to: last, from: days).map { DayResult(record: $0.record, memory: $0.memory) }
            try await store.store(results, engines: DayRun.engines)
            for result in results {
                for (metric, value) in result.record.values { series[metric, default: MetricSeries()][result.record.day] = value }
                fresh.append(result.memory)
            }
            kept = (kept + results.map(\.record)).suffix(Self.keptRecords)
            onProgress?(Double(last - start + 1) / Double(today - start + 1))
            day = last + 1
        }
        // Typed-in values from before the first day in Apple Health still belong into the charts.
        for (day, values) in context.measurements where day < start {
            for (metric, value) in values where value.isFinite { series[metric, default: MetricSeries()][day] = value }
        }

        let bio = BioAgeHistory(memories: memories + fresh, series: series, alcohol: series[.alcohol]?.dictionary() ?? [:],
                                cigarettes: inputs.numbers("nicotine"), blood: inputs.blood, profile: inputs.person.profile, answers: inputs.person.answers)
            .update(isFull ? [] : try await store.bioAge(), today: BioWeek.day(at: inputs.now, timeZone: inputs.timeZone))
        try await store.store(bioAge: bio)
        series[.biologicalAge] = bio.series
        try await store.store(series: series)
        if isFull {
            // A complete run after the first six weeks fixes the history for good.
            try await store.cache(try JSONEncoder().encode(State(isSettled: today > context.setupEnd)), for: Self.stateKey)
        }
        return CalculationResult(range: range, records: kept, series: series, bioAge: bio,
                                 tonight: tonight(kept.last, slim: before, inputs: inputs), isFull: isFull)
    }

    /// Bedtime, caffeine and energy for the hours ahead. Cheap; asked again whenever the app opens.
    public func tonight(_ record: DayRecord?, inputs: CalculationInputs) async throws -> TonightPlan {
        let slim = try await slimDays(from: inputs.today - SleepEngine.historyDays, to: inputs.today + 1)
        return tonight(record, slim: slim, inputs: inputs)
    }

    /// Links between habits and results. Takes a moment, so once a day or after a change in the journal is enough.
    /// nil when it was interrupted.
    public func insights(_ inputs: CalculationInputs, factors: [JournalFactor], series: [MetricID: MetricSeries],
                         settings: InsightSettings = InsightSettings()) async throws -> InsightRun? {
        let today = inputs.today, first = today - settings.windowDays - 1
        var book = JournalBook(inputs.answers.filter { $0.day >= first })
        for memory in try await store.memories(from: first, to: today) {
            for reading in memory.journal {
                guard let value = reading.value else { continue }
                book.insert(JournalAnswer(day: memory.day, factorID: reading.factorID, value: value, source: .automatic, changedAt: .distantPast))
            }
        }
        var wanted = JournalOutcome.standard
        wanted.append(.strain)
        let values = Dictionary(wanted.map { ($0, series[$0]?.dictionary(from: first, to: today) ?? [:]) }) { a, _ in a }
        let previous = try await store.cached(Self.insightKey).flatMap { try? JSONDecoder().decode(InsightRun.self, from: $0) }
        let request = InsightRequest(today: today, factors: factors, answers: book, values: values,
                                     sickDays: Set(inputs.modes.filter { $0.value == .sick }.map(\.key)), previous: previous)
        guard let run = InsightEngine.run(request, settings: settings) else { return nil }
        try await store.cache(try JSONEncoder().encode(run), for: Self.insightKey)
        return run
    }

    public func lastInsights() async -> InsightRun? {
        guard let data = try? await store.cached(Self.insightKey) else { return nil }
        return try? JSONDecoder().decode(InsightRun.self, from: data)
    }

    // MARK: Helpers

    private func state() async -> State {
        guard let data = try? await store.cached(Self.stateKey) else { return State() }
        return (try? JSONDecoder().decode(State.self, from: data)) ?? State()
    }

    /// Slim days of a long range, a stretch at a time, so the minute-by-minute part never piles up.
    private func slimDays(from first: DayKey, to last: DayKey) async throws -> [HealthDay] {
        var slim: [HealthDay] = [], day = first
        while day <= last {
            try Task.checkCancellation()
            let end = min(last, day + 27)
            slim += try await store.healthDays(from: day, to: end).map(\.slim)
            day = end + 1
        }
        return slim
    }

    private func tonight(_ record: DayRecord?, slim: [HealthDay], inputs: CalculationInputs) -> TonightPlan {
        let person = inputs.person
        var notes: [DayKey: SleepNote] = [:]
        for (text, note) in person.sleepNotes { if let day = DayKey(text) { notes[day] = note } }
        guard let bedtime = SleepEngine.tonight(days: slim, notes: notes, profile: person.profile, settings: person.sleep, now: inputs.now,
                                                timeZone: inputs.timeZone) else { return TonightPlan() }
        let doses = slim.filter { $0.day >= inputs.today - 1 }.flatMap(\.caffeine)
        let caffeine = person.caffeine.day(doses: doses, now: inputs.now, bedtime: bedtime.lightsOut, timeZone: inputs.timeZone)
        var forecast: EnergyForecast?
        if let record, record.day == inputs.today, record.energy.score.value != nil, let state = record.energy.endState {
            forecast = EnergyEngine.forecast(from: state, now: inputs.now, bedtime: bedtime.lightsOut, stress: record.stress.daytimeStress)
        }
        return TonightPlan(bedtime: bedtime, caffeine: caffeine, forecast: forecast)
    }
}
