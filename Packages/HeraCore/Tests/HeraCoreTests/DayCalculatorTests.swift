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
        #expect(try await calculator.needsFullRun(inputs))
        let full = try await calculator.run(from: nil, inputs: inputs)
        #expect(full.isFull && full.records.count == DayCalculator.keptRecords)
        #expect(full.records.last?.day == Self.today)
        #expect(try await !calculator.needsFullRun(inputs))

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
        #expect(try await !calculator.needsFullRun(inputs))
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
