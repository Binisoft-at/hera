import Foundation
import Testing
@testable import HeraCore

@Suite("Health Score: types, snapshot and choices")
struct HealthModelTests {
    private static let day = DayKey("2026-12-22")!

    static func standing(_ day: DayKey, _ value: Double, soul: Double? = 69) -> HealthStanding {
        HealthStanding(day: day, engine: HealthEngine.version, value: value, confidence: .medium, pillars: [
            PillarStanding(id: .body, value: 79.6, coverage: 1, influence: 1, parts: [StandingPart(id: .sleep, value: 78, source: .app(.serena, day: day))]),
            PillarStanding(id: .mind, value: 68.4, coverage: 1, influence: 1), PillarStanding(id: .soul, value: soul),
        ])
    }

    @Test("The weights add up, and every part belongs to one pillar")
    func weights() {
        #expect(HealthPillar.allCases.map(\.weight).reduce(0, +) == 100)
        for pillar in HealthPillar.allCases {
            #expect(pillar.parts.map(\.weight).reduce(0, +) == 100, "\(pillar)")
            #expect(pillar.metric.info.group == .scores && !pillar.metric.canBeGoal)
        }
        #expect(HealthPillar.allCases.flatMap(\.parts) == StandingPartID.allCases)
        #expect(ScoreGuide.guide(for: .healthScore)?.parts.map(\.id) == HealthPillar.allCases.map(\.rawValue))
        #expect(ScoreGuide.guide(for: .healthScore)?.parts.map(\.weight) == HealthPillar.allCases.map { Int($0.weight) } && ScoreGuide.guide(for: .healthScore)?.version == HealthEngine.version)
    }

    @Test("Nobody is offered a number that nothing calculates yet")
    func hidden() {
        let tools = "\(HeraTools.specs(factors: [], programGuide: nil))", guide = GuideIndex.scores.map(\.topic) + GuideIndex.finds(for: "health score").flatMap(\.rows).map(\.topic)
        #expect(tools.contains("sleepScore") && !guide.isEmpty)
        for metric in MetricID.unfinished { #expect(!tools.contains(metric.rawValue) && !guide.contains(.score(metric)) && !guide.contains(.metric(metric))) }
    }

    @Test("The word fits the rounded number", arguments: [(49.4, HealthWord.room), (49.5, .mixed), (69.5, .stable), (84.4, .stable), (84.5, .strong), (100, .strong)])
    func words(_ value: Double, _ word: HealthWord) { #expect(HealthWord(value) == word) }

    @Test("A history survives saving, without its series")
    func coding() throws {
        var history = HealthHistory(engine: "health.v1", standings: [Self.standing(Self.day, 73)], steps: [
            HealthStep(id: .people, part: .connection, title: LocalText("One", "Eins"), text: LocalText("Two", "Zwei"), gain: 1.1, action: .goal(.steps, 8_000)),
        ])
        history.series = [.healthScore: MetricSeries([Self.day: 73])]
        let back = try JSONDecoder().decode(HealthHistory.self, from: JSONEncoder().encode(history))
        #expect(back.series.isEmpty && back.standings == history.standings && back.steps == history.steps)
        #expect(back.today?[.sleep]?.source == .app(.serena, day: Self.day) && back.today?[StandingPartID.calm] == nil && HealthHistory.empty.today == nil)
    }

    @Test("Whole numbers for the faces, and a change only when something moved")
    func snapshot() {
        let history = HealthHistory(standings: [Self.standing(Self.day - 28, 70.9), Self.standing(Self.day, 73.1, soul: nil)])
        #expect(HeraSnapshot.Health(history) == HeraSnapshot.Health(value: 73, body: 80, mind: 68, soul: nil, word: "Stable", change: 2, day: Self.day))
        #expect(HeraSnapshot.Health(HealthHistory(standings: [Self.standing(Self.day - 28, 72), Self.standing(Self.day, 73.1)]))?.change == nil)
        #expect(HeraSnapshot.Health(.empty) == nil)
    }

    @Test("The snapshot carries the score and the phases, also past an older app")
    func travels() throws {
        var moment = MomentTests.moment()
        #expect(moment.snapshot(persona: .hera()).health == nil)
        moment.health = HealthHistory(standings: [Self.standing(moment.day, 73)])
        let new = moment.snapshot(persona: .hera()), phases = try #require(new.phases)
        #expect(new.health?.value == 73 && HeraSnapshot(message: new.message) == new)
        #expect(!phases.isEmpty && phases.count <= 6 && phases.map(\.from) == phases.map(\.from).sorted())
        for phase in phases where phase.to <= moment.now { #expect(new.energy.contains { $0.date == phase.from } && new.energy.contains { $0.date == phase.to }) }
        #expect(new.forWidgets.phases == nil && new.forWidgets.health == new.health)
        // A file from before has neither.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(new)) as? [String: Any])
        json["phases"] = nil
        json["health"] = nil
        let old = try JSONDecoder().decode(HeraSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.phases == nil && old.health == nil && old.energy.count == new.energy.count && !old.looksLike(new))
    }

    @Test("From two devices: phases go with the line, the score always comes from the iPhone")
    func merged() {
        let now = Self.day.start().addingTimeInterval(8 * 3_600)
        func snapshot(_ day: DayKey, _ symbol: String, readAt: Double, end: Double?) -> HeraSnapshot {
            var result = HeraSnapshot(day: day, updatedAt: now, energy: [.init(date: now, value: readAt)])
            result.phases = [.init(kind: "sleep", from: now, to: now, symbol: symbol)]
            result.readAt = now.addingTimeInterval(readAt * 60)
            result.nightEnd = end.map { now.addingTimeInterval($0 * 60) }
            return result
        }
        let own = snapshot(Self.day, "own", readAt: 60, end: -20), score = HeraSnapshot.Health(value: 73, day: Self.day - 1)
        for (day, end) in [(Self.day - 1, nil), (Self.day, nil), (Self.day, -20.0)] {
            var phone = snapshot(day, "phone", readAt: 0, end: end)
            phone.health = score
            let result = HeraSnapshot.merged(own: own, phone: phone)
            #expect(result?.health == score && result?.phases?.first?.symbol == "own" && result?.energy.first?.value == 60)
        }
    }

    @Test("The watch draws the same line from its snapshot")
    func ribbon() throws {
        let moment = MomentTests.moment(), snapshot = moment.snapshot(persona: .hera()), ribbon = DayRibbon(snapshot: snapshot, now: moment.now)
        let phone = DayRibbon.energy(moment.record, forecast: moment.forecast)
        #expect(ribbon.lines == phone.lines && ribbon.domain.lowerBound == phone.domain.lowerBound && ribbon.phases.map(\.kind) == phone.phases.filter { $0.kind != .active && $0.kind != .tense }.map(\.kind))
        #expect(ribbon.pieces.contains(where: \.isForecast) && !ribbon.isEmpty && ribbon.now != nil && ribbon.phases.filter(\.isPlanned).count == phone.phases.filter(\.isPlanned).count)
        for phase in ribbon.phases where !phase.isPlanned { #expect(ribbon.pieces.contains { $0.phase?.id == phase.id }, "\(phase.kind)") }
        var old = snapshot
        old.phases = nil
        #expect(DayRibbon(snapshot: old, now: moment.now).pieces.filter { !$0.isForecast }.count == 1)
        #expect(DayRibbon(snapshot: HeraSnapshot(day: Self.day, updatedAt: moment.now), now: moment.now).isEmpty)
        old.phases = [.init(kind: "something new", from: moment.now, to: moment.now, symbol: "star")]
        #expect(DayRibbon(snapshot: old, now: moment.now).phases.isEmpty)
    }

    @Test("Name and choices belong to the person, and an old file stays what it was")
    func person() throws {
        let fresh = Person.fresh(on: Self.day), old = Person(startedOn: Self.day)
        #expect(fresh.sleep.weekIsSuggested == true && fresh.sleep.week == old.sleep.week && old.sleep.weekIsSuggested == nil && old.name == nil)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json["health"] = nil
        #expect(try JSONDecoder().decode(Person.self, from: JSONSerialization.data(withJSONObject: json)) == old)
        var edited = old
        edited.name = "Alex"
        edited.health = HealthChoices(leftOut: ["soul"], notNow: ["steps": Self.day + 28], shown: ["people"])
        #expect(!edited.changesHistory(from: old))
        #expect(try JSONDecoder().decode(Person.self, from: JSONEncoder().encode(edited)) == edited)
        var saved = old
        saved.take(edited, since: old)
        #expect(saved == edited)
        edited.name = nil
        saved.take(edited, since: saved)
        #expect(saved.name == nil)
    }
}
