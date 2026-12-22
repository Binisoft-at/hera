import Foundation
import Testing
@testable import HeraCore

@Suite("Snapshot for watch and widgets")
struct SnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_773_140_400)

    @Test("Survives the trip to the watch and back")
    func roundTrip() throws {
        let sample = HeraSnapshot.sample(now: now)
        #expect(HeraSnapshot(message: sample.message) == sample)
        #expect(HeraSnapshot(message: ["snapshot": Data("x".utf8)]) == nil)
        let actions: [WatchAction] = [
            .answer(day: DayKey(now), factor: "alcohol", value: 2, at: now), .answer(day: DayKey(now), factor: "alcohol", value: nil, at: now),
            .mark(day: DayKey(now), program: "p", item: "i", isDone: true, at: now), .mindful(start: now, end: now + 300), .refresh,
        ]
        for action in actions { #expect(WatchAction(message: action.message) == action) }
    }

    /// At 00:30 the journal still asks about the evening before, while the scores belong to the new day.
    @Test("Questions know their own day, also in a snapshot of an older version")
    func questionsDay() throws {
        var sample = HeraSnapshot.sample(now: now)
        #expect(sample.questionsDay == nil)
        let old = try JSONDecoder().decode(HeraSnapshot.self, from: JSONEncoder().encode(sample))
        #expect(old == sample)
        sample.questionsDay = sample.day - 1
        #expect(HeraSnapshot(message: sample.message)?.questionsDay == sample.day - 1 && !sample.looksLike(old))
        var moment = MomentTests.moment()
        moment.questionsDay = moment.day - 1
        #expect(moment.snapshot(persona: .hera()).questionsDay == moment.day - 1)
    }

    @Test("Stays small enough for a WatchConnectivity message")
    func size() throws {
        #expect(try JSONEncoder().encode(HeraSnapshot.sample(now: now)).count < 30_000)
    }

    @Test("Yesterday's scores never show as today's")
    func stale() {
        let sample = HeraSnapshot.sample(now: now)
        #expect(sample.result(.recovery, at: now).rounded == 74)
        #expect(sample.result(.recovery, at: now + 86_400).value == nil)
        #expect(sample.energyNow(at: now + 86_400) == nil)
    }

    @Test("Energy moves along the curve between two messages")
    func energyNow() {
        let start = DayKey(now).start()
        var sample = HeraSnapshot.sample(now: now)
        sample.energy = [.init(date: start + 36_000, value: 60), .init(date: start + 39_600, value: 50)]
        #expect(sample.energyNow(at: start + 37_800) == 55)
        #expect(sample.energyNow(at: start + 50_000) == 50)
        #expect(sample.energyNow(at: start) == nil)
    }

    @Test("Widgets reload only when something visible changed")
    func looks() {
        let sample = HeraSnapshot.sample(now: now)
        var other = sample
        other.updatedAt += 600
        other.scores[1].result.value = 74.3
        #expect(sample.looksLike(other))
        other.scores[1].result.value = 75
        #expect(!sample.looksLike(other))
        #expect(!sample.looksLike(nil))
    }
}
