import CircleCore
import Foundation
import HeraBase
import HeraPrograms
import Testing
@testable import HeraCore

/// What leaves the device for a friend is exactly what was chosen. `CircleCardTests` look at one topic after the other, here they are mixed,
/// and the parcel itself is taken apart, not the type it was made from.
@Suite("What a friend gets, for every choice")
struct FriendChoiceTests {
    private struct Alex {
        let records: [DayKey: DayRecord], series: [MetricID: MetricSeries], goals: [(plan: GoalPlan, began: DayKey)], today = DemoPersonTests.today

        init() async throws {
            let (world, result, _) = try await DemoPersonTests.calculated(count: 100)
            records = Dictionary(uniqueKeysWithValues: result.records.map { ($0.day, $0) })
            series = result.series
            goals = world.goals.map { ($0, result.records[0].day) }
        }

        /// The content of the parcel, as anybody with the key could read it.
        func parcel(_ choice: CircleChoice) throws -> [String: Any] {
            let card = CircleCard.make(name: "Alex", choice: choice, records: records, series: series, goals: goals, today: today, now: DemoPersonTests.now)
            return try #require(JSONSerialization.jsonObject(with: card.data()) as? [String: Any])
        }
    }

    /// Everything a choice allows, worked out from the choice alone.
    private func check(_ parcel: [String: Any], _ choice: CircleChoice, _ alex: Alex) -> Bool {
        guard !choice.topics.isEmpty else { return Set(parcel.keys) == ["version", "state", "name", "made"] }
        var keys: Set = ["version", "state", "name", "made", "day"]
        let metrics = Set(choice.topics.flatMap(\.metrics).filter { metric in alex.today.lastDays(choice.span.rawValue).contains { alex.series[metric]?[$0] != nil } }.map(\.rawValue))
        if !metrics.isEmpty { keys.insert("series") }
        if choice.topics.contains(.night) { keys.insert("night") }
        let workouts = alex.today.lastDays(min(7, choice.span.rawValue)).reduce(0) { $0 + (alex.records[$1]?.workouts.count ?? 0) }
        if choice.topics.contains(.workouts), workouts > 0 { keys.insert("workouts") }
        let titles = Set(alex.goals.map(\.plan).filter { choice.topics.contains(.goals) && choice.goals.contains($0.key) }.map(\.title))
        if !titles.isEmpty { keys.insert("goals") }
        let series = (parcel["series"] as? [String: Any]) ?? [:], goals = (parcel["goals"] as? [[String: Any]]) ?? []
        return Set(parcel.keys) == keys && Set(series.keys) == metrics && Set(goals.compactMap { $0["title"] as? String }) == titles
            && ((parcel["workouts"] as? [Any])?.count ?? 0) == (choice.topics.contains(.workouts) ? workouts : 0)
    }

    @Test("Every single topic, every pair, all but one, and hundreds of mixtures")
    func exactly() async throws {
        let alex = try await Alex(), all = CircleTopic.allCases, keys = alex.goals.map(\.plan.key)
        #expect(all.count == 16 && keys.count >= 2 && !(alex.records[alex.today]?.workouts.isEmpty ?? true))
        var choices = [CircleChoice.nothing, CircleChoice(goals: Set(keys)), CircleChoice(topics: Set(all), span: .quarter, goals: Set(keys))]
        for topic in all {
            for span in CircleSpan.allCases { choices.append(CircleChoice(topics: [topic], span: span, goals: Set(keys.prefix(1)))) }
            choices.append(CircleChoice(topics: Set(all).subtracting([topic]), span: .week, goals: Set(keys)))
            for other in all where other.rawValue > topic.rawValue { choices.append(CircleChoice(topics: [topic, other], span: .week, goals: [keys[1]])) }
        }
        var dice = DemoHealth.Dice(2_026)
        for number in 0..<400 {
            let topics = Set(all.filter { _ in dice.next() < 0.5 }), picked = Set(keys.filter { _ in dice.next() < 0.5 })
            choices.append(CircleChoice(topics: topics, span: CircleSpan.allCases[number % CircleSpan.allCases.count], goals: picked))
        }
        for choice in choices {
            let isRight = try check(alex.parcel(choice), choice, alex)
            #expect(isRight, "\(choice.topics.map(\.rawValue).sorted()) \(choice.span) \(choice.goals)")
        }
    }

    @Test("Not one word about the person, their journal, their body or their apps, even with everything switched on")
    func words() async throws {
        let alex = try await Alex()
        let card = CircleCard.make(name: "Alex", choice: CircleChoice(topics: Set(CircleTopic.allCases), span: .quarter, goals: Set(alex.goals.map(\.plan.key))), records: alex.records, series: alex.series,
                                   goals: alex.goals, today: alex.today, now: DemoPersonTests.now), text = String(decoding: try card.data(), as: UTF8.self).lowercased()
        for word in ["push", "pull", "beine", "watch", "george", "maria", "nina", "vienna", "sick", "alcohol", "weight", "waist", "systolic", "gratitude", "magnesium", "mood", "ferritin", "calories", "profile", "birth", "device"] {
            #expect(!text.contains(word), "\(word)")
        }
        // A goal says how far, never the number behind it.
        let goals = try #require(JSONSerialization.jsonObject(with: card.data()) as? [String: Any])["goals"] as? [[String: Any]]
        #expect(goals?.count == alex.goals.count && goals?.allSatisfy { Set($0.keys).isSubset(of: ["title", "metric", "percent", "by"]) } == true)
    }

    @Test("Less is less at once: nothing of the choice before stays in the next parcel")
    func less() async throws {
        let alex = try await Alex(), much = try alex.parcel(CircleChoice(topics: [.recovery, .mind, .night], span: .month)), little = try alex.parcel(CircleChoice(topics: [.recovery], span: .today))
        #expect((much["series"] as? [String: Any])?.count == 2 && much["night"] != nil)
        #expect((little["series"] as? [String: Any])?.keys.sorted() == [MetricID.recovery.rawValue] && little["night"] == nil)
        // "Today" is one day, whatever was shown before.
        let card = CircleCard.make(name: "Alex", choice: CircleChoice(topics: [.recovery], span: .today), records: alex.records, series: alex.series, goals: alex.goals, today: alex.today, now: DemoPersonTests.now)
        #expect(card[.recovery].count == 1 && card[.recovery].first == alex.today)
    }
}
