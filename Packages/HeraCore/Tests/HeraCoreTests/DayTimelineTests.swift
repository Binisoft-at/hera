import Foundation
import Testing
@testable import HeraCore

@Suite("The day in the order it happened")
struct DayTimelineTests {
    private static let zone = MomentTests.zone
    private var record: DayRecord { MomentTests.today }
    private var past: DayRecord { MomentTests.records[MomentTests.records.count - 2] }
    private var midnight: Date { record.day.start(in: Self.zone) }

    @Test("Starts with waking up, ends with falling asleep, in between by time")
    func wholeDay() throws {
        let line = DayTimeline(record: past, next: record, now: MomentTests.now)
        #expect(line.events.first?.kind == .wake)
        #expect(line.events.last?.kind == .sleep)
        #expect(line.events.last?.isAhead == false)
        #expect(line.events.map(\.date) == line.events.map(\.date).sorted())
        #expect(line.events.count { $0.kind == .caffeine } == past.caffeineDoses.count)
        for workout in past.workouts { #expect(line.events.contains { $0.kind == .workout(workout.id) }) }
        #expect(Set(line.events.map(\.id)).count == line.events.count)
        #expect(line.doneCount == line.events.count)
    }

    @Test("The sleep score stands next to the time asleep, and nothing stands in for a missing one")
    func sleepScore() throws {
        try HeraLanguage.$forced.withValue(true) {
            let night = try #require(past.night), score = try #require(night.score.value)
            let wake = try #require(DayTimeline(record: past, now: MomentTests.now).events.first { $0.kind == .wake })
            #expect(wake.value == HeraFormat.duration(minutes: night.asleepMinutes))
            #expect(wake.detail == "Schlaf\u{00A0}\(MetricID.sleepScore.text(score))", "the name the ring has")
            var unknown = past
            unknown.night?.score.value = nil
            #expect(DayTimeline(record: unknown, now: MomentTests.now).events.first { $0.kind == .wake }?.detail == "Geschlafen")
        }
    }

    @Test("Tonight's plan is marked as planned and disappears once its time has passed")
    func ahead() throws {
        let plan = try #require(MomentTests.moment().bedtime)
        let line = DayTimeline(record: record, bedtime: plan, now: MomentTests.now)
        #expect(line.events.suffix(2).map(\.isAhead) == [true, true])
        #expect(line.events.last?.date == plan.lightsOut)
        #expect(line.doneCount == line.events.count - 2)
        let late = DayTimeline(record: record, bedtime: plan, now: plan.windDown.addingTimeInterval(60))
        #expect(late.events.count(where: \.isAhead) == 1)
        #expect(DayTimeline(record: record, bedtime: plan, now: plan.lightsOut).events.allSatisfy { !$0.isAhead })
    }

    @Test("A short list keeps the newest things and the next planned one")
    func short() throws {
        let plan = try #require(MomentTests.moment().bedtime)
        let line = DayTimeline(record: record, mindful: [DateInterval(start: midnight.addingTimeInterval(9 * 3_600), duration: 600)], bedtime: plan, now: MomentTests.now)
        let short = line.short(3)
        #expect(short.count == 3)
        #expect(short.last?.kind == .windDown)
        #expect(short.dropLast().allSatisfy { !$0.isAhead })
        #expect(line.short(50) == line.events)
        #expect(line.short(0) == line.events)
    }

    @Test("Meditation in pieces is one event, a moment of a few seconds is none")
    func mindful() {
        let start = midnight.addingTimeInterval(8 * 3_600)
        let parts = [DateInterval(start: start.addingTimeInterval(360), duration: 300), DateInterval(start: start, duration: 300),
                     DateInterval(start: start.addingTimeInterval(7_200), duration: 20)]
        let found = DayTimeline(record: record, mindful: parts, now: MomentTests.now).events.filter { $0.kind == .mindful }
        #expect(found.count == 1)
        #expect(found.first?.date == start)
        #expect(found.first?.value == "11m")
    }

    @Test("A late last meal belongs to the night after, a mood that isn't a mood is left out")
    func mealAndMood() throws {
        let late = DayTimeline(record: record, lastMeal: ClockTime(minutes: 30), now: MomentTests.now)
        #expect(late.events.first { $0.kind == .meal }?.date == midnight.addingTimeInterval(24.5 * 3_600))
        let mood = [TimedSample(start: midnight.addingTimeInterval(36_000), value: 1), TimedSample(start: midnight.addingTimeInterval(37_000), value: 7)]
        let events = DayTimeline(record: record, mood: mood, lastMeal: ClockTime(minutes: 1_170), now: MomentTests.now).events
        #expect(events.filter { $0.kind == .mood }.count == 1)
        #expect(events.last?.kind == .meal)
    }

    @Test("Things ticked off together are one row, at the time they were ticked")
    func plan() throws {
        let day = record.day, program = try #require(BuiltInProgram.betterSleep.program(german: true))
        var run = ProgramRun(program: program.key, start: day - 3)
        let clock = DayClock(wake: ClockTime(minutes: 412), bed: ClockTime(minutes: 1_395))
        func agenda() -> Agenda { Agenda([ActiveProgram(program: program, run: run)], on: day, today: day, values: [:], clock: clock) }
        let open = agenda().items.filter { $0.state == .open }
        try #require(open.count >= 2)
        #expect(DayTimeline(record: record, plan: open, now: MomentTests.now).events.allSatisfy { if case .plan = $0.kind { false } else { true } })
        for (index, item) in open.prefix(2).enumerated() { run.set(item.mark(at: midnight.addingTimeInterval(36_000 + Double(index) * 120))) }
        let together = DayTimeline(record: record, plan: agenda().items, now: MomentTests.now).events.filter { $0.kind == .plan(program: program.key) }
        #expect(together.count == 1)
        #expect(together.first?.date == midnight.addingTimeInterval(36_000))
        #expect(together.first?.detail?.contains(open[1].item.title) == true)
        run.set(open[1].mark(at: midnight.addingTimeInterval(50_000)))
        #expect(DayTimeline(record: record, plan: agenda().items, now: MomentTests.now).events.count { $0.kind == .plan(program: program.key) } == 2)
    }

    @Test("A day without anything has no events")
    func empty() throws {
        let day = record.day, context = DayContext(profile: Profile(), startedOn: day, now: MomentTests.now, timeZone: Self.zone)
        var run = DayRun(range: day...day, slim: [], context: context)
        let nothing = try #require(run.calculate(to: day, from: []).first?.record)
        #expect(DayTimeline(record: nothing, now: MomentTests.now).events.isEmpty)
    }
}

@Suite("The month calendar")
struct MonthGridTests {
    @Test("Weeks start on Monday and are always full")
    func weeks() {
        let grid = MonthGrid(DayKey(year: 2026, month: 12, day: 22))
        #expect(grid.days.count % 7 == 0)
        #expect(grid.days.firstIndex { $0 != nil } == 1, "1 December 2026 is a Tuesday")
        #expect(grid.days.compactMap { $0 }.count == 31)
        #expect(grid.days.last == .some(.none) || grid.days.last == DayKey(year: 2026, month: 12, day: 31))
        for month in MonthGrid.range(DayKey(year: 2023, month: 11, day: 3), DayKey(year: 2026, month: 12, day: 1)) {
            #expect(month.days.count % 7 == 0)
            for (index, day) in month.days.enumerated() { if let day { #expect(day.weekday == index % 7 + 1) } }
        }
        #expect(MonthGrid(DayKey(year: 2027, month: 2, day: 9)).days.count == 28, "February 2027 fits four rows exactly")
    }

    @Test("Months follow each other over the turn of the year")
    func moving() {
        let grid = MonthGrid(DayKey(year: 2026, month: 12, day: 22))
        #expect(grid.moved(by: 1).month == DayKey(year: 2027, month: 1, day: 1))
        #expect(grid.moved(by: -12).month == DayKey(year: 2025, month: 12, day: 1))
        #expect(grid.moved(by: -23).month == DayKey(year: 2025, month: 1, day: 1))
        let range = MonthGrid.range(DayKey(year: 2025, month: 11, day: 30), DayKey(year: 2026, month: 2, day: 1))
        #expect(range.map(\.month.month) == [11, 12, 1, 2])
        #expect(MonthGrid.range(DayKey(year: 2026, month: 5, day: 1), DayKey(year: 2026, month: 4, day: 30)).count == 1)
    }
}
