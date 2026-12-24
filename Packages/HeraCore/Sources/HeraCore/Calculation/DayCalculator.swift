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
    public var health: HealthHistory = .empty
}

/// Why the whole history is calculated. Earlier scores never change silently, so all but the first time come with a word.
public enum FullRunReason: String, Sendable {
    case first
    /// An update calculates differently. Old and new results side by side would not be comparable.
    case update
    /// The first six weeks are over.
    case settled
    /// Serena gives Hera her sleep numbers for the first time, or no longer.
    case serena, withoutSerena
    /// Nina's nutrition scores have arrived, or she has taken them back. Only two months change, so these need no calculation of everything.
    case nina, withoutNina

    public var notice: (title: String, text: String)? {
        switch self {
        case .first: nil
        case .update:
            (tr("Hera calculates better now", "Hera rechnet jetzt besser"),
             tr("Your earlier scores were calculated again in the same way, so that you can still compare them. Some have changed a little.",
                "Deine früheren Werte wurden genauso neu berechnet, damit du sie weiter vergleichen kannst. Manche haben sich etwas geändert."))
        case .settled:
            (tr("Hera knows you better now", "Hera kennt dich jetzt besser"),
             tr("After six weeks she knows your highest heart rate well enough. Your earlier scores were calculated again with it, and some have changed a little.",
                "Nach sechs Wochen kennt sie deinen höchsten Puls gut genug. Deine früheren Werte wurden damit neu berechnet, manche haben sich etwas geändert."))
        case .serena:
            (tr("Your sleep now comes from Serena", "Dein Schlaf kommt jetzt von Serena"),
             tr("Both apps now show the same numbers for your nights. Your earlier scores were calculated again with them, and some have changed a little.",
                "Beide Apps zeigen jetzt dieselben Zahlen für deine Nächte. Deine früheren Werte wurden damit neu berechnet, manche haben sich etwas geändert."))
        case .withoutSerena:
            (tr("Serena no longer sends your sleep", "Serena liefert deinen Schlaf nicht mehr"),
             tr("Hera calculates your nights herself again. Your earlier scores were calculated again, and some have changed a little.",
                "Hera berechnet deine Nächte wieder selbst. Deine früheren Werte wurden neu berechnet, manche haben sich etwas geändert."))
        case .nina:
            (tr("Your Nutrition score now comes from Nina", "Dein Ernährungswert kommt jetzt von Nina"),
             tr("Both apps now show the same number for a day. Some of the last two months have changed a little.",
                "Beide Apps zeigen jetzt dieselbe Zahl für einen Tag. Manche aus den letzten zwei Monaten haben sich etwas geändert."))
        case .withoutNina:
            (tr("Nina no longer sends your Nutrition score", "Nina liefert deinen Ernährungswert nicht mehr"),
             tr("Hera works it out herself again. Some numbers of the last two months have changed a little.",
                "Hera berechnet ihn wieder selbst. Manche Zahlen aus den letzten zwei Monaten haben sich etwas geändert."))
        }
    }
}

/// Results that are out of date because of something that has already been stored. Kept in the archive, so what an app that was
/// closed didn't get to is made up for at the next start.
public struct OpenWork: Codable, Equatable, Sendable {
    /// nil = everything.
    public var from: DayKey?
    /// New with every entry, so a run only crosses out what it knew about.
    var id = UUID()
}

/// Turns stored days into stored results, one run after the other, away from the main thread.
public actor DayCalculator {
    /// Days of records a run hands back; older ones are read from the store when a page needs them.
    public static let keptRecords = 45
    /// Days kept in memory at a time while calculating.
    static let stretch = 14
    static let stateKey = "calculation.state", insightKey = "insights"
    /// "local.": not for the Mac.
    static let openKey = "local.calculation.open"

    private struct State: Codable {
        /// Everything that is stored was calculated after the first six weeks, when the highest heart rate is known for good.
        var isSettled = false
        /// First night with Serena's numbers in what is stored. nil when all of it is Hera's own.
        var serenaSince: DayKey?
    }

    let store: any DayStore
    /// Runs that are going on. They work the Health Score out themselves.
    private(set) var runs = 0
    /// Goes up with every run that ends.
    private(set) var ended = 0
    /// Goes up with every wish for the Health Score alone.
    var wishes = 0

    public init(store: any DayStore) { self.store = store }

    /// Why everything has to be calculated again: nothing is there yet, an engine changed, or the first six weeks are over.
    /// nil when what is stored is up to date.
    public func fullRunReason(_ inputs: CalculationInputs) async throws -> FullRunReason? {
        let engines = try await store.storedEngines(), hasSerena = await !serenaBook().nights.isEmpty
        guard !engines.isEmpty else {
            // Own entries and files of other apps count too. After "Delete health data" they are all there is.
            let hasHealth = try await store.healthSpan() != nil, hasFiles = try await !store.fileDays().isEmpty
            return hasHealth || hasFiles || inputs.firstOwnDay != nil || hasSerena ? .first : nil
        }
        guard engines == [DayRun.engines] else { return .update }
        let state = await state()
        if hasSerena != (state.serenaSince != nil) { return hasSerena ? .serena : .withoutSerena }
        return !state.isSettled && inputs.today > inputs.person.startedOn + 42 ? .settled : nil
    }

    /// What still has to be calculated, nil when everything is up to date.
    public func openWork() async -> OpenWork? {
        guard let data = try? await store.cached(Self.openKey) else { return nil }
        // Something that can't be read any more was important once.
        return (try? JSONDecoder().decode(OpenWork.self, from: data)) ?? OpenWork(from: nil)
    }

    /// Notes that the results from a day on (nil = all) are out of date. They are calculated by the next run that reaches back that far.
    public func postpone(from day: DayKey?) async throws {
        var open = OpenWork(from: day)
        if let known = await openWork() { open.from = known.from.flatMap { known in day.map { min(known, $0) } } }
        try await store.cache(try JSONEncoder().encode(open), for: Self.openKey)
    }

    /// Calculates from `first` up to today; nil = the whole history.
    ///
    /// Recovery of earlier mornings stays as it was. With `corrects` the person changed something, and mornings with another
    /// check-in than before are calculated again. Nothing else that can be entered is part of Recovery: a coffee in the evening
    /// must not change the morning.
    public func run(from first: DayKey?, inputs: CalculationInputs, corrects: Bool = false,
                    onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> CalculationResult {
        runs += 1
        defer {
            runs -= 1
            ended += 1
        }
        let today = inputs.today, fileDays = try await store.fileDays(), serena = await serenaBook(), state = await state()
        let span = try await store.healthSpan()
        let earliest = min(today, [span?.lowerBound, fileDays.map(\.day).min().flatMap { DayKey($0) }, inputs.firstOwnDay,
                                   serena.nights.first?.day, state.serenaSince].compactMap { $0 }.min() ?? today)
        let isFull = first == nil
        let start = min(today, max(earliest, first ?? earliest))
        let range = start...today
        // The last days are calculated at every start anyway.
        if isFull || today - start > 3 { try await postpone(from: first) }
        let open = await openWork()

        let (before, memories, context) = try await prepared(from: start, inputs: inputs, corrects: corrects, isFull: isFull, fileDays: fileDays, serena: serena)
        var run = DayRun(range: range, slim: before, memories: memories, context: context)
        // Nothing is stored, for example because the health data were deleted. Then nothing is from the first six weeks either, and
        // nobody has to hear later that earlier scores were calculated again.
        let outcome = State(isSettled: today > context.setupEnd, serenaSince: serena.nights.first?.day)
        if (outcome.isSettled && !state.isSettled) || (outcome.serenaSince != nil && state.serenaSince == nil), try await store.storedEngines().isEmpty {
            try await note(outcome)
        }
        // Serena can hand in older nights later. Without her, everything from the first of them on has to be calculated again.
        if !isFull, let since = state.serenaSince, let first = serena.nights.first?.day, first < since {
            try await note(State(isSettled: state.isSettled, serenaSince: first))
        }

        var series = isFull ? [:] : try await store.allSeries()
        for metric in series.keys {
            for day in DayKey.range(start, today) { series[metric]?[day] = nil }
            // Before the first day only typed-in values exist, and they follow below. One that was deleted must not stay.
            if let oldest = series[metric]?.first { for day in DayKey.range(oldest, earliest - 1) { series[metric]?[day] = nil } }
        }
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
        try Task.checkCancellation()
        // Typed-in values from before the first day in Apple Health still belong into the charts.
        for (day, values) in context.measurements where day < start {
            for (metric, value) in values where value.isFinite { series[metric, default: MetricSeries()][day] = value }
        }

        let alcohol = AlcoholDays.grams(series[.alcohol]?.dictionary() ?? [:],
                                        logged: AlcoholDays.logged(series: series, journal: inputs.healthJournal), today: inputs.today)
        let bio = BioAgeHistory(memories: memories + fresh, series: series, alcohol: alcohol,
                                cigarettes: inputs.cigarettes, blood: inputs.blood, profile: inputs.person.profile, answers: inputs.person.answers)
            .update(isFull ? [] : try await store.bioAge(), today: BioWeek.day(at: inputs.now, timeZone: inputs.timeZone))
        try await store.store(bioAge: bio)
        series[.biologicalAge] = bio.series
        let health = try await standing(inputs, series: series, today: kept.last)
        series.take(health)
        series = series.filter { !$0.value.isEmpty }
        try await store.store(series: series)
        try await store.cache(try JSONEncoder().encode(health), for: HealthHistory.key)
        // A complete run after the first six weeks fixes the history for good.
        if isFull { try await note(outcome) }
        if let open, isFull || open.from.map({ $0 >= min(start, first ?? start) }) ?? false, await openWork() == open {
            try await store.cache(nil, for: Self.openKey)
        }
        return CalculationResult(range: range, records: kept, series: series, bioAge: bio,
                                 tonight: TonightPlan(kept.last, slim: before, context: context), isFull: isFull, health: health)
    }

    /// Bedtime, caffeine and energy for the hours ahead. Cheap; asked again whenever the app opens.
    public func tonight(_ record: DayRecord?, inputs: CalculationInputs) async throws -> TonightPlan {
        let slim = try await slimDays(from: inputs.today - SleepEngine.historyDays, to: inputs.today + 1)
        let serena = await serenaBook()
        return TonightPlan(record, slim: slim, context: inputs.context(facts: [:], fileDays: [], frozen: [:], serena: serena.byDay, outlook: serena.tonight))
    }

    /// Links between habits and results. Takes a moment, so once a day or after a change in the journal is enough.
    /// nil when it was interrupted.
    public func insights(_ inputs: CalculationInputs, factors: [JournalFactor], series: [MetricID: MetricSeries],
                         settings: InsightSettings = InsightSettings()) async throws -> InsightRun? {
        // The habits of the window, but the numbers from further back: they show how a number moves by itself.
        let today = inputs.today, first = today - settings.windowDays - 1, past = min(first, today - InsightSettings.noiseDays - 1)
        var book = JournalBook(inputs.answers.filter { $0.day >= past })
        for memory in try await store.memories(from: first, to: today) {
            for reading in memory.journal {
                guard let value = reading.value else { continue }
                book.insert(JournalAnswer(day: memory.day, factorID: reading.factorID, value: value, source: .automatic, changedAt: .distantPast))
            }
        }
        var wanted = JournalOutcome.standard
        wanted.append(.strain)
        let values = Dictionary(wanted.map { ($0, series[$0]?.dictionary(from: past, to: today) ?? [:]) }) { a, _ in a }
        let previous = try await store.cached(Self.insightKey).flatMap { try? JSONDecoder().decode(InsightRun.self, from: $0) }
        let request = InsightRequest(today: today, factors: factors, answers: book, values: values,
                                     sickDays: Set(inputs.modes.filter { $0.value == .sick }.map(\.key)), previous: previous)
        guard let run = InsightEngine.run(request, settings: settings) else { return nil }
        try await store.cache(try JSONEncoder().encode(run), for: Self.insightKey)
        return run
    }

    public func lastInsights() async -> InsightRun? {
        guard let data = try? await store.cached(Self.insightKey) else { return nil }
        // What an older method found is calculated again instead of shown.
        return (try? JSONDecoder().decode(InsightRun.self, from: data)).flatMap { $0.engine == InsightRun.engine ? $0 : nil }
    }

    /// What the watch needs to calculate the next nights itself, from the same store and through the same steps as `run`.
    /// - Parameter words: what the watch says besides the numbers.
    /// nil before the first calculation, or while everything has to be calculated again.
    public func nightContext(_ inputs: CalculationInputs, words: NightContext.Words) async throws -> NightContext? {
        guard try await store.storedEngines() == [DayRun.engines] else { return nil }
        let first = inputs.today - 1, serena = await serenaBook()
        let (slim, memories, context) = try await prepared(from: first, inputs: inputs, corrects: false, isFull: false, fileDays: [], serena: serena)
        let full = try await store.healthDays(from: first - 2, to: inputs.today + 1)
        return NightContext(first: first, slim: slim, full: full, memories: memories, series: try await store.allSeries(), context: context, words: words)
    }

    // MARK: Helpers

    /// Everything a run from `start` to today works with, besides the full days.
    private func prepared(from start: DayKey, inputs: CalculationInputs, corrects: Bool, isFull: Bool, fileDays: [FileDay],
                          serena: SerenaBook) async throws -> (slim: [HealthDay], memories: [DayMemory], context: DayContext) {
        let today = inputs.today, slim = try await slimDays(from: start - DayRun.slimDaysBefore, to: today + 1)
        let memories = try await store.memories(from: start - DayRun.memoryDays, to: start - 1)
        var frozen: [DayKey: RecoveryDay] = [:], nightEnds: [DayKey: Date] = [:]
        if !isFull {
            for record in try await store.records(from: start, to: today) {
                if corrects, record.recovery.checkIn != inputs.checkIns[record.day]?.mean { continue }
                frozen[record.day] = record.recovery
                nightEnds[record.day] = record.night?.wokeUp
            }
        }
        let timeZones = Dictionary(slim.map { ($0.day, $0.timeZone) }) { _, new in new }
        var facts: [DayKey: AppFacts] = [:]
        for (text, files) in Dictionary(grouping: try await store.files(from: start, to: today), by: \.day) {
            guard let day = DayKey(text) else { continue }
            facts[day] = AppFacts.combine(day: day, files: files, timeZone: timeZones[day] ?? inputs.timeZone)
        }
        for (day, score) in await sisterBook(.nina).byDay(.nutrition) where day >= start && day <= today { facts[day, default: AppFacts(day: day)].nutrition = score }
        return (slim, memories, inputs.context(facts: facts, fileDays: fileDays, frozen: frozen, nightEnds: nightEnds, serena: serena.byDay, outlook: serena.tonight))
    }

    private func note(_ state: State) async throws { try await store.cache(try JSONEncoder().encode(state), for: Self.stateKey) }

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
}
