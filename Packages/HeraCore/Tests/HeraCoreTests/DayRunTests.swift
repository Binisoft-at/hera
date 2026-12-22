import Foundation
import Testing
@testable import HeraCore

/// Whole days through all engines, with the made-up person of the demo mode.
@Suite("Day results")
struct DayRunTests {
    static let zone = TimeZone(identifier: "Europe/Vienna")!
    static let now = ISO8601DateFormatter().date(from: "2026-12-10T16:40:00+01:00")!
    static let demo = DemoHealth(count: 170, now: now, timeZone: zone)
    static let today = DayKey(now, timeZone: zone)
    static let context = DayContext(profile: DemoHealth.profile, strength: demo.strength, startedOn: today - 60, now: now, timeZone: zone)

    /// Everything in stretches of 14 days, as the app does it.
    static func run(_ range: ClosedRange<DayKey>, memories: [DayMemory] = [], context: DayContext = context,
                    stretch: Int = 14) -> [(record: DayRecord, memory: DayMemory)] {
        let slim = demo.days.filter { $0.day >= range.lowerBound - DayRun.slimDaysBefore && $0.day <= range.upperBound + 1 }.map(\.slim)
        var run = DayRun(range: range, slim: slim, memories: memories, context: context)
        var result: [(record: DayRecord, memory: DayMemory)] = []
        var first = range.lowerBound
        while first <= range.upperBound {
            let last = min(range.upperBound, first + (stretch - 1))
            result += run.calculate(to: last, from: demo.days.filter { $0.day >= first - 2 && $0.day <= last + 1 })
            first = last + 1
        }
        return result
    }

    static let all = run(today - 140...today)

    @Test func everyScoreHasANumberAfterTheFirstWeeks() {
        let settled = Self.all.map(\.record).suffix(80)
        for record in settled {
            for kind in [ScoreKind.strain, .recovery, .sleep, .stress, .energy] {
                let result = record.result(kind)
                #expect(result.value.map { (0...100).contains($0) } ?? false, "\(kind) on \(record.day.text): \(result.state)")
            }
        }
        #expect(settled.count { $0.nutrition.score.value != nil } > 60)
        #expect(settled.allSatisfy { !$0.tiles.isEmpty })
    }

    @Test func scoresSpreadOverTheScale() {
        let settled = Self.all.map(\.record).suffix(100).dropLast()
        for kind in ScoreKind.allCases {
            let values = settled.compactMap { $0.result(kind).value }
            let low = values.min() ?? 0, high = values.max() ?? 0
            #expect(high - low > 12, "\(kind) only runs from \(low) to \(high)")
        }
        // A cold two weeks ago has to show.
        let recovery = { (day: DayKey) in Self.all.first { $0.record.day == day }?.record.recovery.score.value ?? .nan }
        #expect(recovery(Self.today - 14) < recovery(Self.today - 25) - 15)
    }

    /// The three newest days, calculated from memory, are the same as in the full run.
    @Test func newDaysMatchTheFullHistory() {
        let start = Self.today - 2
        let short = Self.run(start...Self.today, memories: Self.all.map(\.memory).filter { $0.day < start }, stretch: 3)
        let full = Self.all.suffix(3)
        #expect(short.count == 3)
        for (a, b) in zip(short, full) {
            for (metric, value) in b.record.values {
                #expect(abs((a.record.values[metric] ?? .infinity) - value) < 1e-9, "\(metric) on \(a.record.day.text)")
            }
            #expect(a.record == b.record)
            #expect(a.memory == b.memory)
        }
    }

    @Test func theLengthOfAStretchDoesNotMatter() {
        let range = Self.today - 30...Self.today
        let a = Self.run(range, stretch: 1), b = Self.run(range, stretch: 31)
        #expect(a.map(\.record) == b.map(\.record))
    }

    @Test func recordsSurviveStorage() throws {
        let last = try #require(Self.all.last)
        let record = try JSONEncoder().encode(last.record), memory = try JSONEncoder().encode(last.memory)
        #expect(try JSONDecoder().decode(DayMemory.self, from: memory) == last.memory)
        let read = try JSONDecoder().decode(DayRecord.self, from: record)
        #expect(read.values == last.record.values && read.strain == last.record.strain)
        #expect(record.count < 90_000, "\(record.count) bytes")
        #expect(memory.count < 6_000, "\(memory.count) bytes")
    }

    @Test func todayIsNeverFinal() throws {
        let today = try #require(Self.all.last?.record)
        #expect(today.strain.score.state != .ready)
        #expect(today.nutrition.score.state != .ready)
        #expect(!today.strain.isFinal)
        let yesterday = try #require(Self.all.dropLast().last?.record)
        #expect(yesterday.nutrition.isOver)
        // The watch may deliver late data for two days.
        #expect(!yesterday.strain.isFinal)
        #expect(try #require(Self.all.dropLast(3).last?.record).strain.isFinal)
    }

    /// From noon on the morning's Recovery stays, even when data arrives late.
    @Test func recoveryIsFinalFromNoonOn() throws {
        let start = Self.today - 2
        var frozen = try #require(Self.all.last?.record.recovery)
        frozen.score.value = 33
        var context = Self.context
        context.frozenRecovery = [Self.today: frozen]
        let memories = Self.all.map(\.memory).filter { $0.day < start }
        #expect(Self.run(start...Self.today, memories: memories, context: context).last?.record.recovery.score.value == 33)
        context.now = Self.now.addingTimeInterval(-6 * 3_600)
        #expect(Self.run(start...Self.today, memories: memories, context: context).last?.record.recovery.score.value != 33)
    }

    @Test func otherAppsAddTheirPart() throws {
        var facts = AppFacts(day: Self.today - 1)
        facts.kcal = 2_000
        facts.protein = 151
        facts.tasksDone = 9
        facts.powerHours = 3
        facts.spending = [.init(category: "food", title: "Essen", amount: 24.5, currency: "EUR")]
        facts.foodHabits = ["logged"]
        var context = Self.context
        context.facts = [facts.day: facts]
        let start = Self.today - 2
        let result = Self.run(start...Self.today, memories: Self.all.map(\.memory).filter { $0.day < start }, context: context)
        let day = result[1].record, before = try #require(Self.all.dropLast().last?.record)
        #expect(day[.calories] == 2_000 && day[.protein] == 151 && day[.tasksDone] == 9 && day[.focusUnits] == 150 && day[.spending] == 24.5)
        // Focused work costs energy.
        #expect(try #require(day.energy.score.value) < #require(before.energy.score.value))
        #expect(result[0].record[.tasksDone] == nil)
    }

    @Test func aDayWithoutAnythingStaysEmpty() {
        let day = Self.today - 400
        var run = DayRun(range: day...day, slim: [], context: Self.context)
        let result = run.calculate(to: day, from: [])
        #expect(result.count == 1)
        #expect(result[0].record.isEmpty, "\(result[0].record.values)")
        for kind in ScoreKind.allCases { #expect(result[0].record.result(kind).value == nil) }
    }
}
