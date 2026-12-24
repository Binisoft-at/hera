import Foundation
import HeraBase
import HeraBuddy
import HeraJournal
import HeraSleep
import Testing
@testable import HeraCore

/// Files as version 1.0.0 (8) wrote them, made by that version from the made-up person of the demo. Nobody may lose anything with the update.
@Suite("Files of the version before")
struct OldFilesTests {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures/before")
    static func file(_ name: String) throws -> Data { try Data(contentsOf: folder.appending(path: name)) }
    static let now = DemoWorldTests.now, zone = DemoWorldTests.zone
    static var today: DayKey { DayKey(now, timeZone: zone) }

    // MARK: Person

    @Test("Everything the person entered is still there, and nothing new is claimed")
    func person() throws {
        let person = try JSONDecoder().decode(Person.self, from: Self.file("person.json"))
        var expected = DemoWorld(now: Self.now, timeZone: Self.zone, count: 100).person
        #expect(person.name == nil && person.health == HealthChoices() && person.sleep.weekIsSuggested == nil)
        expected.name = nil
        #expect(person == expected && person.answers.values.count > 20 && person.nutrition.water == 2_500)
        #expect(!person.changesHistory(from: expected), "An update calculates nobody's history again")
        // What this version writes can be read again, and by the version before too: it knows every key it needs.
        var named = person
        named.name = "Alex"
        #expect(try JSONDecoder().decode(Person.self, from: JSONEncoder().encode(named)) == named)
        let keys = try #require(JSONSerialization.jsonObject(with: Self.file("person.json")) as? [String: Any]).keys
        let now = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(named)) as? [String: Any]).keys
        #expect(Set(keys).isSubset(of: Set(now)))
    }

    // MARK: Chat

    @Test("The one chat of the version before becomes the first of many")
    func chat() throws {
        let data = try Self.file("chat.json"), thread = try #require(try ChatThread.takingOver(data, title: "Earlier chat"))
        let messages = thread.chat.messages
        #expect(messages.map(\.role) == [.person, .buddy, .notice] && messages[0].text == "How did I sleep?" && messages[1].brain == .cloud && messages[1].model == "Model A")
        #expect(messages[1].facts.count == 2 && messages[0].brain == nil && thread.startedAt == messages[0].date && thread.lastAt == messages[2].date)
        // It goes on like any other.
        var chat = thread
        chat.add(ChatMessage(role: .person, text: "And today?", date: Self.now + 60))
        #expect(try JSONDecoder().decode(ChatThread.self, from: JSONEncoder().encode(chat)).chat.messages.count == 4)
    }

    // MARK: Stored days

    @Test("A stored day keeps its scores, and its ribbon is only without the meditation")
    func record() throws {
        let record = try JSONDecoder().decode(DayRecord.self, from: Self.file("record.json"))
        #expect(record.day == Self.today && record.mindful == nil && record.night != nil)
        for kind in ScoreKind.allCases { #expect(record.result(kind).value != nil, "\(kind)") }
        let ribbon = DayRibbon.energy(record)
        #expect(!ribbon.isEmpty && ribbon.phases.contains { $0.kind == .sleep } && !ribbon.phases.contains { $0.kind == .mindful })
        #expect(try JSONDecoder().decode(DayRecord.self, from: JSONEncoder().encode(record)) == record)
    }

    /// The update brings no new version of an engine, so nothing old is calculated again. The Health Score still has to have its past.
    @Test("Rows without a Health Score get one with the next small run, for all days")
    func standing() async throws {
        let world = DemoWorld(now: Self.now, timeZone: Self.zone, count: 100), store = MemoryDayStore(days: world.health.days, files: world.files), calculator = DayCalculator(store: store)
        let inputs = DemoPersonTests.inputs(world, now: Self.now), full = try await calculator.run(from: nil, inputs: inputs)
        // As the version before left it: the days and their lines, but nothing of the Health Score.
        try await store.cache(nil, for: HealthHistory.key)
        await store.store(series: full.series.filter { !([.healthScore] + HealthPillar.allCases.map(\.metric)).contains($0.key) })
        #expect(try await calculator.fullRunReason(inputs) == nil)

        let small = try await calculator.run(from: Self.today - 1, inputs: inputs)
        #expect(small.health.standings == full.health.standings && small.health.steps == full.health.steps)
        #expect(small.series[.healthScore] == full.series[.healthScore] && (small.series[.healthScore]?.count ?? 0) > 60)
        #expect(small.records.last == full.records.last)
        let cached = try #require(await store.cached(HealthHistory.key))
        #expect(try JSONDecoder().decode(HealthHistory.self, from: cached).today == full.health.today)

        // A row nobody can read any more is no reason to stop either.
        await store.cache(Data("{".utf8), for: HealthHistory.key)
        #expect(try await calculator.refreshStanding(inputs: inputs).today == full.health.today)
    }
}
