import Foundation
import Testing
@testable import HeraBio
@testable import HeraCore

@Suite("The made-up person of the demo and the tour")
struct DemoWorldTests {
    static let zone = TimeZone(identifier: "Europe/Vienna") ?? .gmt
    static let now = ISO8601DateFormatter().date(from: "2026-12-15T14:00:00Z") ?? Date()

    @Test("Every page has something to show")
    func complete() async throws {
        let world = DemoWorld(now: Self.now, timeZone: Self.zone, count: 100)
        #expect(world.reports.count == 3 && world.reports.allSatisfy { $0.results.count > 24 })
        let questionnaire = BioQuestionnaire.standard
        #expect(world.person.answers.values.allSatisfy { questionnaire.accepts($0.value, to: $0.key) })
        #expect(world.running.count == 2)
        for (program, run) in world.running {
            #expect(run.marks.count > 3, "\(program.title)")
            #expect(run.marks.allSatisfy { ($0.at ?? .distantPast) < Self.now }, "nothing is done before its time")
        }
        #expect(world.running.contains { $0.run.marks.contains { $0.day == DayKey(Self.now, timeZone: Self.zone) } }, "a day at 15:00 has a morning behind it")
        #expect(world.answers.allSatisfy { JournalCatalog.factor($0.factorID) != nil || $0.factorID == world.customFactor.id })
        let engine = LabStatusEngine(library: .shared, person: LabPerson(world.person.profile))
        let history = LabHistory(reports: world.reports, engine: engine)
        #expect(!history.bioAgeValues.isEmpty)

        // The same pipeline as in the app.
        let store = MemoryDayStore(days: world.health.days, files: world.files)
        let calculator = DayCalculator(store: store)
        let blood = history.bioAgeValues.map { BioBloodValue(marker: $0.markerId, value: $0.canonical, day: $0.day, isFasting: $0.fasting) }
        let inputs = CalculationInputs(person: world.person, answers: world.answers, customFactors: [world.customFactor], modes: world.modes, checkIns: world.checkIns,
                                       strength: world.health.strength, sources: ["theo": Self.now, "finn": Self.now], blood: blood, now: Self.now, timeZone: Self.zone)
        let result = try await calculator.run(from: nil, inputs: inputs)
        let today = try #require(result.records.last)
        for kind in ScoreKind.allCases { #expect(today.result(kind).value != nil, "\(kind)") }
        #expect(result.series[.tasksDone]?.isEmpty == false)
        let age = try #require(result.bioAge.last)
        #expect(age.items.count > 10)
        #expect(result.tonight.bedtime != nil)
    }
}
