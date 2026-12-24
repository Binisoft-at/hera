import Foundation
import HeraBase
@testable import HeraBuddy
import HeraLoad
import HeraSleep
import Testing
@testable import HeraCore

/// `-DemoAlone YES`: the same person without our other apps. Everything has to work with Apple Health, the journal and Hera herself.
@Suite("Somebody who only has Hera")
struct DemoAloneTests {
    static let now = DemoWorldTests.now, zone = DemoWorldTests.zone
    static var today: DayKey { DayKey(now, timeZone: zone) }

    private static func calculated(_ now: Date = now) async throws -> (world: DemoWorld, result: CalculationResult) {
        try await SiblingApps.$forced.withValue([]) {
            let world = DemoWorld(now: now, timeZone: zone, apps: []), store = MemoryDayStore(days: world.health.days, files: world.files)
            try await world.deliver(to: store)
            var inputs = DemoPersonTests.inputs(world, now: now)
            inputs.sources = [:]
            return (world, try await DayCalculator(store: store).run(from: nil, inputs: inputs))
        }
    }

    private static let afternoon = Task { try await calculated() }

    @Test("Nothing of the person comes from another app, and everything else stays the same")
    func world() throws {
        let alone = DemoWorld(now: Self.now, timeZone: Self.zone, count: 60, apps: []), other = DemoWorld(now: Self.now, timeZone: Self.zone, count: 60)
        #expect(alone.files.isEmpty && alone.health.strength.isEmpty && SisterScoreFile.supportedApps.allSatisfy { alone.look($0) == nil })
        #expect(!other.files.isEmpty && !other.health.strength.isEmpty && SisterScoreFile.supportedApps.allSatisfy { other.look($0) != nil })
        let workouts = alone.health.days.flatMap(\.workouts)
        #expect(workouts.contains { $0.kind == .strength } && workouts.allSatisfy { $0.georgeSessionID == nil && $0.georgeCompletedSets == nil && $0.sourceName != "George" })
        // The watch recorded the same training. Only the sets are missing.
        #expect(alone.health.days == other.health.days.map { day in
            var day = day
            for index in day.workouts.indices where day.workouts[index].georgeSessionID != nil {
                day.workouts[index].georgeSessionID = nil
                day.workouts[index].georgeCompletedSets = nil
                day.workouts[index].sourceName = "Demo Watch"
            }
            return day
        })
        #expect(alone.answers == other.answers && alone.person == other.person && alone.checkIns == other.checkIns)
        // Somebody with one of the apps has just that one.
        let theo = DemoWorld(now: Self.now, timeZone: Self.zone, count: 60, apps: [.theo])
        #expect(Set(theo.files.map(\.source)) == ["theo"] && theo.health.strength.isEmpty && theo.look(.nina) == nil)
    }

    @Test("The Health Score has all three pillars from Hera's own parts, with three steps that need no app",
          arguments: ["2026-12-15T14:40:00Z", "2027-01-09T15:00:00Z", "2027-04-04T18:00:00Z", "2027-07-14T12:00:00Z"])
    func score(_ moment: String) async throws {
        let now = try #require(ISO8601DateFormatter().date(from: moment)), health = try await Self.calculated(now).result.health, standing = try #require(health.today)
        #expect((55...85).contains(try #require(standing.value)) && HealthPillar.allCases.allSatisfy { standing[$0]?.value != nil })
        #expect(standing.pillars.flatMap(\.parts).allSatisfy { $0.source == .hera } && health.fitness == nil)
        #expect(standing[.fitness]?.value != nil && standing[.nutrition]?.value != nil && standing[.calm]?.value != nil && standing[.wellbeing]?.value != nil)
        #expect(health.steps.count == 3 && Set(health.steps.map(\.part.pillar)).count > 1, "\(health.steps.map(\.id))")
        for step in health.steps { if case .sister = step.action { Issue.record("\(step.id) opens an app") } }
    }

    @Test("The days have every score, and strength training counts without sets")
    func days() async throws {
        let (_, result) = try await Self.afternoon.value
        for record in result.records.suffix(14).dropLast() {
            for kind in ScoreKind.allCases where kind != .nutrition { #expect(record.result(kind).value != nil, "\(kind) on \(record.day.text)") }
            #expect(!record.nutrition.isFromNina)
        }
        #expect((result.series[.strengthMinutes]?.dictionary(from: Self.today - 27, to: Self.today).values.reduce(0, +) ?? 0) > 200)
        for metric in [MetricID.hardSets, .liftedVolume, .tasksDone, .focusUnits, .spending] { #expect(result.series[metric]?.isEmpty ?? true, "\(metric)") }
        #expect(result.series[.muscularLoad]?.isEmpty == false)
    }

    @Test("The food score never lists what only Nina could know, and the parts of Strain add up to the ring")
    func parts() async throws {
        let (world, result) = try await Self.afternoon.value
        let groups = Set(NutritionPart.allCases.filter { !$0.isNutrient }.map(\.rawValue))
        SiblingApps.$forced.withValue([]) {
            #expect(NutritionPart.possible.count == NutritionPart.allCases.count - groups.count && !NutritionAbout.score.contains("etable"))
            for record in result.records.suffix(14) {
                let food = record.card(.nutrition).rows, strain = record.card(.strain).rows
                #expect(food.allSatisfy { !groups.contains($0.id) }, "\(record.day.text)")
                #expect(food.contains { $0.isAvailable } == record.nutrition.score.state.hasNumber, "\(record.day.text)")
                #expect(strain.compactMap(\.points).reduce(0, +) == record.strain.score.rounded, "\(record.day.text)")
                #expect(record.strain.parts.map(record.strain.points).reduce(0, +) == record.strain.score.rounded, "\(record.day.text)")
                let facts = HeraMoment(record: record, series: result.series, profile: world.person.profile, now: Self.now, timeZone: Self.zone).facts
                let spoken = facts.filter { $0.id.hasPrefix("strain.driver.") }
                #expect(spoken.allSatisfy { $0.number == $0.effect } && spoken.compactMap(\.effect).reduce(0, +) == record.strain.score.rounded.map(Double.init), "\(record.day.text)")
            }
        }
        SiblingApps.$forced.withValue([.nina]) {
            #expect(NutritionPart.possible == NutritionPart.allCases && NutritionAbout.score.contains("etable"))
            #expect(result.records.suffix(14).contains { record in record.card(.nutrition).rows.contains { groups.contains($0.id) } })
        }
    }

    @Test("No page and no sentence of Hera names an app", arguments: [false, true])
    func names(isGerman: Bool) async throws {
        let (world, result) = try await Self.afternoon.value, record = try #require(result.records.last)
        let names = try NSRegularExpression(pattern: #"\b(George|Nina|Serena|Maria|Theo|Finn|Thalia|Binisoft)"#)
        HeraLanguage.$forced.withValue(isGerman) {
            SiblingApps.$forced.withValue([]) {
                var texts: [String] = []
                for record in result.records.suffix(10) {
                    for card in ScoreKind.allCases.map({ record.card($0) }) { texts += [card.word, card.summary] + card.rows.flatMap { [$0.title, $0.detail, $0.value ?? "", $0.typical ?? ""] } }
                }
                for part in result.health.today?.pillars.flatMap(\.parts) ?? [] { texts += [part.id.title] + part.measures.map(\.title.text) }
                texts += result.health.steps.flatMap { [$0.title.text, $0.text.text, $0.goal?.text ?? ""] }
                texts += world.running.flatMap { $0.program.items.flatMap { [$0.title, $0.note] } }
                var moment = HeraMoment(record: record, series: result.series, profile: world.person.profile, bedtime: result.tonight.bedtime, caffeine: result.tonight.caffeine,
                                        forecast: result.tonight.forecast, bioAge: result.bioAge.last, now: Self.now, timeZone: Self.zone)
                moment.health = result.health
                texts += moment.facts.map { $0.label.text + " " + $0.valueText }
                let home = moment.context(.home, persona: .hera()).on(german: isGerman)
                texts += ([HeraInsights.briefing(home)] + HeraInsights.messages(home) + BuddyScreen.hera.flatMap { [HeraInsights.hint(home.on($0)), HeraInsights.summary(home.on($0))] }).map(\.body)
                texts += BuddyScreen.hera.flatMap(HeraQuestions.all).map { HeraAnswers.reply(to: isGerman ? $0.de : $0.en, context: home, numbers: HelpNumbers(region: "AT")).message.body }
                #expect(texts.count > 300)
                for text in texts { #expect(names.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil, "\(text)") }
            }
        }
    }
}
