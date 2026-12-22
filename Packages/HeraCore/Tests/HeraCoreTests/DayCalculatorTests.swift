import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraBio
import HeraJournal
import HeraReadiness

@Suite("From stored days to stored results")
struct DayCalculatorTests {
    static let now = MomentTests.now, zone = MomentTests.zone
    static var today: DayKey { DayKey(now, timeZone: zone) }

    static func inputs(_ demo: DemoHealth, now: Date = now) -> CalculationInputs {
        var person = Person(profile: DemoHealth.profile, startedOn: today - 20)
        person.answers = BioAnswers()
        return CalculationInputs(person: person, strength: demo.strength, now: now, timeZone: zone)
    }

    @Test("Three new days give the same numbers as the whole history")
    func partial() async throws {
        let demo = DemoHealth(count: 70, now: Self.now, timeZone: Self.zone)
        let inputs = Self.inputs(demo)
        let whole = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: whole)
        #expect(try await calculator.fullRunReason(inputs) == .first)
        let full = try await calculator.run(from: nil, inputs: inputs)
        #expect(full.isFull && full.records.count == DayCalculator.keptRecords)
        #expect(full.records.last?.day == Self.today)
        #expect(try await calculator.fullRunReason(inputs) == nil)

        let part = try await calculator.run(from: Self.today - 2, inputs: inputs)
        #expect(part.records.count == 3)
        #expect(part.records == Array(full.records.suffix(3)))
        #expect(part.series == full.series)
        #expect(part.bioAge == full.bioAge)
        #expect(part.tonight == full.tonight && part.tonight.bedtime != nil && part.tonight.forecast != nil)
        #expect(try await whole.records(from: Self.today - 69, to: Self.today).count == 70)
    }

    @Test("Recovery of a finished morning stays, unless the person corrects something")
    func finals() async throws {
        let demo = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone)
        var inputs = Self.inputs(demo)
        let store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store)
        let first = try await calculator.run(from: nil, inputs: inputs)
        let before = try #require(first.records.last?.recovery.score.value)
        for day in DayKey.range(Self.today - 1, Self.today) { inputs.checkIns[day] = CheckIn(energy: 1, body: 1, mood: 1) }
        let late = try await calculator.run(from: Self.today - 1, inputs: inputs)
        #expect(late.records.last?.recovery.score.value == before)
        let corrected = try await calculator.run(from: Self.today - 1, inputs: inputs, corrects: true)
        #expect(try #require(corrected.records.last?.recovery.score.value) < before)
    }

    @Test("A coffee in the evening leaves the morning alone")
    func eveningEntry() async throws {
        let demo = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone)
        var inputs = Self.inputs(demo)
        inputs.checkIns[Self.today] = CheckIn(energy: 3, body: 4, mood: 4)
        let store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store)
        let before = try #require(try await calculator.run(from: nil, inputs: inputs).records.last?.recovery)
        // The watch delivers more of the night in the afternoon, then a coffee is entered.
        var day = try #require(demo.days.last)
        for hour in 2...5 { day.hrv.append(HRVSample(kind: .beatRMSSD, date: day.start.addingTimeInterval(Double(hour) * 3_600), milliseconds: 18)) }
        await store.add([day])
        inputs.answers = [JournalAnswer(day: Self.today, factorID: "caffeine", value: .amount(1), changedAt: Self.now)]
        #expect(try await calculator.run(from: Self.today - 3, inputs: inputs, corrects: true).records.last?.recovery == before)
        inputs.checkIns[Self.today] = nil
        #expect(try await calculator.run(from: Self.today - 3, inputs: inputs, corrects: true).records.last?.recovery != before)
    }

    @Test("Earlier scores never change without a word")
    func reasons() async throws {
        let demo = DemoHealth(count: 30, now: Self.now, timeZone: Self.zone)
        var inputs = Self.inputs(demo)
        let store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store)
        _ = try await calculator.run(from: nil, inputs: inputs)
        inputs.person.startedOn = Self.today - 43
        #expect(try await calculator.fullRunReason(inputs) == .settled)
        _ = try await calculator.run(from: nil, inputs: inputs)
        #expect(try await calculator.fullRunReason(inputs) == nil)
        let last = try #require(try await store.records(from: Self.today, to: Self.today).first)
        let memory = try #require(try await store.memories(from: Self.today, to: Self.today).first)
        await store.store([DayResult(record: last, memory: memory)], engines: "day.v0")
        #expect(try await calculator.fullRunReason(inputs) == .update)
        #expect(FullRunReason.first.notice == nil && FullRunReason.update.notice != nil && FullRunReason.settled.notice != nil)
    }

    /// "Delete health data" once ended in "Hera knows you better now" at a later start.
    @Test("After the health data were deleted, own days are calculated and nothing is announced", arguments: [true, false])
    func deletedHealth(_ isCutOff: Bool) async throws {
        var person = Person(startedOn: Self.today - 200)
        person.answers = BioAnswers()
        var inputs = CalculationInputs(person: person, now: Self.now, timeZone: Self.zone)
        // Without anything of one's own the next visit only calculates the last days.
        let empty = DayCalculator(store: MemoryDayStore())
        _ = try await empty.run(from: Self.today - 1, inputs: inputs)
        #expect(try await empty.fullRunReason(inputs) == nil)

        inputs.checkIns = [Self.today - 30: CheckIn(energy: 3, body: 3, mood: 4)]
        let store = MemoryDayStore(), calculator = DayCalculator(store: store)
        #expect(try await calculator.fullRunReason(inputs) == .first)
        if isCutOff {
            let steps = AsyncStream<Double>.makeStream()
            let run = Task { [inputs] in try await calculator.run(from: nil, inputs: inputs) { steps.continuation.yield($0) } }
            for await _ in steps.stream { break }
            run.cancel()
            _ = try? await run.value
        } else {
            _ = try await calculator.run(from: nil, inputs: inputs)
            #expect(await calculator.openWork() == nil)
            #expect(try await store.records(from: Self.today - 30, to: Self.today).count == 31)
        }
        #expect(try await calculator.fullRunReason(inputs) == nil)
    }

    @Test("Drinks from the journal explain the night and reach the chart in grams")
    func alcohol() async throws {
        let demo = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone)
        var inputs = Self.inputs(demo)
        inputs.answers = [JournalAnswer(day: Self.today - 3, factorID: "alcohol", value: .amount(2), changedAt: Self.now)]
        let context = inputs.context(facts: [:], fileDays: [], frozen: [:])
        #expect(context.nightContext == [Self.today - 2: [.alcohol]])
        let result = try await DayCalculator(store: MemoryDayStore(days: demo.days)).run(from: nil, inputs: inputs)
        #expect(result.series[.alcohol]?[Self.today - 3] == Double(Float(2 * inputs.person.gramsPerDrink)))
    }

    @Test("Exactly the answers that are read for a result start a new calculation")
    func scoredAnswers() throws {
        var read: Set<String> = []
        let empty = CalculationInputs(person: Person(startedOn: Self.today), now: Self.now, timeZone: Self.zone)
        let before = empty.context(facts: [:], fileDays: [], frozen: [:])
        for factor in JournalCatalog.all where !factor.isAutomatic {
            let value = try #require([.yes, .amount(2), .scale(3), .time(ClockTime(minutes: 720))].compactMap { factor.cleaned($0) }.first, "\(factor.id)")
            var inputs = empty
            inputs.answers = [JournalAnswer(day: Self.today - 3, factorID: factor.id, value: value, changedAt: Self.now)]
            inputs.modes = DayModes(choices: [:], answers: inputs.answers).marked(through: Self.today)
            let context = inputs.context(facts: [:], fileDays: [], frozen: [:])
            if context.nightContext != before.nightContext || context.measurements != before.measurements || context.modes != before.modes || !inputs.cigarettes.isEmpty {
                read.insert(factor.id)
            }
        }
        #expect(read == CalculationInputs.scoredAnswers)
    }

    @Test("Without any data there is still today, with reasons")
    func empty() async throws {
        let inputs = CalculationInputs(person: Person(startedOn: Self.today), now: Self.now, timeZone: Self.zone)
        let calculator = DayCalculator(store: MemoryDayStore())
        #expect(try await calculator.fullRunReason(inputs) == nil)
        let result = try await calculator.run(from: nil, inputs: inputs)
        #expect(result.records.map(\.day) == [Self.today])
        #expect(ScoreKind.allCases.allSatisfy { result.records[0].result($0).value == nil })
    }

    @Test("A run that was cut off is made up for")
    func openWork() async throws {
        let demo = DemoHealth(count: 60, now: Self.now, timeZone: Self.zone)
        let inputs = Self.inputs(demo), store = MemoryDayStore(days: demo.days), calculator = DayCalculator(store: store)
        #expect(await calculator.openWork() == nil)
        let cutOff = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await calculator.run(from: nil, inputs: inputs)
        }
        await #expect(throws: CancellationError.self) { try await cutOff.value }
        #expect(try #require(await calculator.openWork()).from == nil)
        // The last days don't make up for it, everything does.
        _ = try await calculator.run(from: Self.today - 2, inputs: inputs)
        #expect(await calculator.openWork() != nil)
        _ = try await calculator.run(from: nil, inputs: inputs)
        #expect(await calculator.openWork() == nil)

        try await calculator.postpone(from: Self.today - 20)
        try await calculator.postpone(from: Self.today - 10)
        #expect(try #require(await calculator.openWork()).from == Self.today - 20)
        _ = try await calculator.run(from: Self.today - 15, inputs: inputs)
        #expect(await calculator.openWork() != nil)
        _ = try await calculator.run(from: Self.today - 20, inputs: inputs)
        #expect(await calculator.openWork() == nil)
        try await calculator.postpone(from: nil)
        try await calculator.postpone(from: Self.today - 10)
        #expect(try #require(await calculator.openWork()).from == nil)
    }

    @Test("What arrives during a run stays open")
    func openDuringARun() async throws {
        let demo = DemoHealth(count: 60, now: Self.now, timeZone: Self.zone)
        let calculator = DayCalculator(store: MemoryDayStore(days: demo.days)), steps = AsyncStream<Double>.makeStream()
        async let result = calculator.run(from: nil, inputs: Self.inputs(demo)) { steps.continuation.yield($0) }
        for await _ in steps.stream { break }
        try await calculator.postpone(from: nil)
        let range = try await result.range
        #expect(range.upperBound == Self.today)
        #expect(await calculator.openWork() != nil)
    }

    @Test("A Recovery from the middle of the night isn't final")
    func earlyLook() async throws {
        let demo = DemoHealth(count: 40, now: Self.now, timeZone: Self.zone), whole = try #require(demo.days.last)
        let early = whole.start.addingTimeInterval(4 * 3_600)
        var half = whole
        half.sleep = whole.sleep.filter { $0.start < early }.map { segment in
            var segment = segment
            segment.end = min(segment.end, early)
            return segment
        }
        half.hrv = whole.hrv.filter { $0.date < early }
        for minute in 240..<half.minuteCount { half.heartRate[minute] = nil }
        let store = MemoryDayStore(days: demo.days.dropLast() + [half]), calculator = DayCalculator(store: store)
        let before = try #require(try await calculator.run(from: nil, inputs: Self.inputs(demo, now: early)).records.last)
        #expect(before.recovery.score.value != nil)
        await store.add([whole])
        let after = try #require(try await calculator.run(from: Self.today - 1, inputs: Self.inputs(demo)).records.last)
        let fresh = try #require(try await DayCalculator(store: MemoryDayStore(days: demo.days)).run(from: nil, inputs: Self.inputs(demo)).records.last)
        let short = try #require(before.night), long = try #require(after.night)
        #expect(long.asleepMinutes > short.asleepMinutes + 60)
        #expect(after.recovery == fresh.recovery)
        #expect(after.recovery != before.recovery)
    }

    @Test("A deleted measurement leaves the chart, own days stay")
    func deletedMeasurement() async throws {
        let friday = Self.today - 5
        var inputs = CalculationInputs(person: Person(startedOn: Self.today), now: Self.now, timeZone: Self.zone)
        inputs.measurements = [friday: [.weight: 80], Self.today - 900: [.waist: 90]]
        inputs.checkIns = [Self.today - 1: CheckIn(energy: 3, body: 3, mood: 4)]
        let store = MemoryDayStore(), calculator = DayCalculator(store: store)
        let first = try await calculator.run(from: friday, inputs: inputs)
        #expect(first.series[.weight]?[friday] == 80 && first.series[.waist]?[Self.today - 900] == 90)
        #expect(first.series[.mood]?[Self.today - 1] == 4)
        inputs.measurements[friday] = nil
        let second = try await calculator.run(from: friday, inputs: inputs)
        #expect(second.series[.weight] == nil && second.series[.waist]?[Self.today - 900] == 90)
        #expect(second.series[.mood]?[Self.today - 1] == 4)
        #expect(await store.allSeries()[.weight] == nil)
        #expect(await calculator.openWork() == nil)
    }

    @Test("Mindful minutes come from the sessions, two apps at once count once")
    func mindful() async throws {
        var days = (0..<10).map { HealthDay(day: Self.today - $0, timeZoneID: Self.zone.identifier) }
        for index in days.indices {
            let start = days[index].start.addingTimeInterval(9 * 3_600)
            days[index].mindful = [DateInterval(start: start, duration: 600), DateInterval(start: start.addingTimeInterval(300), duration: 600)]
        }
        let result = try await DayCalculator(store: MemoryDayStore(days: days))
            .run(from: nil, inputs: CalculationInputs(person: Person(startedOn: Self.today), now: Self.now, timeZone: Self.zone))
        #expect(result.series[.mindfulMinutes]?.count == 10)
        #expect(result.series[.mindfulMinutes]?[Self.today - 3] == 15)
    }

    @Test("Patterns use measured and personal answers together")
    func insights() async throws {
        let demo = DemoHealth(count: 100, now: Self.now, timeZone: Self.zone)
        var inputs = Self.inputs(demo)
        let calculator = DayCalculator(store: MemoryDayStore(days: demo.days))
        let result = try await calculator.run(from: nil, inputs: inputs)
        inputs.answers = (1...80).map { JournalAnswer(day: Self.today - $0, factorID: "magnesium", value: $0 % 3 == 0 ? .yes : .no, changedAt: Self.now) }
        let factors = JournalCatalog.all.filter { $0.id == "magnesium" || $0.isAutomatic }
        let run = try #require(try await calculator.insights(inputs, factors: factors, series: result.series, settings: InsightSettings(shuffles: 199)))
        #expect(run.results.contains { $0.factorID == "magnesium" && $0.daysWith >= 20 })
        #expect(run.results.contains { $0.factorID == "steps10k" })
        #expect(await calculator.lastInsights() == run)

        // What an older method found isn't shown any more.
        var old = run
        old.engine = "journal.v1"
        let store = MemoryDayStore()
        try await store.cache(try JSONEncoder().encode(old), for: DayCalculator.insightKey)
        #expect(await DayCalculator(store: store).lastInsights() == nil)
    }
}
