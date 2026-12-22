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

    @Test("Without any data there is still today, with reasons")
    func empty() async throws {
        let inputs = CalculationInputs(person: Person(startedOn: Self.today), now: Self.now, timeZone: Self.zone)
        let calculator = DayCalculator(store: MemoryDayStore())
        #expect(try await calculator.fullRunReason(inputs) == nil)
        let result = try await calculator.run(from: nil, inputs: inputs)
        #expect(result.records.map(\.day) == [Self.today])
        #expect(ScoreKind.allCases.allSatisfy { result.records[0].result($0).value == nil })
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
    }
}
