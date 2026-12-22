import Foundation
import HeraBase
import Testing
@testable import HeraPrograms

private let monday = day("2027-01-04")

@Suite("How a program is going")
struct ProgressTests {
    private let program = HeraFileImporter.read("""
    type,key,title,kind,intensity,days,week,metric,compare,value,per,count,if,then,length,optional,goal
    program,p,Base,,,,,,,,,,,,4 weeks,,A calm heart
    session,run,Run,running,hard,mon;wed;fri,,,,,,,,,,,
    session,extra,Extra walk,walking,easy,sun,,,,,,,,,,yes,
    card,read,Read this,,,,,,,,,,,,,,
    target,,,,,,,steps,>=,8000,day,5,,,,,
    target,,,,,,,zones23Minutes,>=,150m,week,,,,,,
    target,,,,,,,sleepScore,>=,70,week,,,,,,
    test,walk,Six minutes,walking,,day 14,,sixMinuteWalk,>=,600,,,,,,,
    test,end,Look back,,,day 28,,,,,,,,,,,
    rule,r,,,,,,,,,,,recovery < 30,skip run,,,
    """).file.programs[0]

    private func progress(_ run: ProgramRun, _ values: [MetricID: [DayKey: Double]] = [:], today: DayKey) -> ProgramProgress {
        ProgramProgress(ProgramSchedule(program: program, run: run, values: RuleValues(metrics: values), clock: usual, today: today), values: values)
    }

    private func run(done: [Int], partly: [Int] = [], skipped: [Int] = []) -> ProgramRun {
        var run = ProgramRun(program: "p", start: monday)
        for offset in done { run.set(DoneMark(item: "run", day: monday + offset)) }
        for offset in partly { run.set(DoneMark(item: "run", day: monday + offset, state: .partly)) }
        for offset in skipped { run.set(DoneMark(item: "run", day: monday + offset, state: .skipped)) }
        return run
    }

    @Test("Done, partly, skipped, left out by a rule, not yet over")
    func adherence() throws {
        let values: [MetricID: [DayKey: Double]] = [.recovery: [monday + 9: 20]]
        let all = progress(run(done: [0, 2], partly: [4], skipped: [7]), values, today: monday + 11)
        let first = try #require(all.weeks.first)
        #expect(first.adherence.planned == 3 && first.adherence.done == 2 && first.adherence.partly == 1)
        #expect(first.adherence.share == 2.5 / 3)
        #expect(first.isComplete)
        #expect(first.text == "2 of 3 done · 1 partly")
        // Monday skipped, Wednesday out by the rule, Friday is today and still open.
        let second = try #require(all.weeks.last)
        #expect(second.adherence.planned == 1 && second.adherence.skipped == 1 && second.adherence.leftOut == 1)
        #expect(!second.isComplete)
        #expect(all.changes == 1)
        #expect(all.total.planned == 4)
        #expect(all.share == 12.0 / 28)
    }

    @Test("Nothing planned is no zero")
    func empty() {
        let before = progress(run(done: []), today: monday - 3)
        #expect(before.weeks.isEmpty && before.total.share == nil)
        #expect(before.statusText == "Starts in 3 days")
        #expect(before.comment == "Nothing to look back on yet.")
        #expect(progress(run(done: []), today: monday).weeks.first?.adherence.share == nil)
    }

    @Test("Daily targets: reached, open, unknown, not reached")
    func dailyTargets() {
        func state(_ steps: [Double?], today: Int) -> TargetProgress? {
            var values: [DayKey: Double] = [:]
            for (offset, value) in steps.enumerated() { if let value { values[monday + offset] = value } }
            return progress(run(done: []), [.steps: values], today: monday + today).weeks.first?.targets.first
        }
        #expect(state([9_000, 9_000, 9_000, 8_000, 12_000], today: 4)?.state == .reached)
        #expect(state([9_000, 100], today: 1)?.state == .open)
        #expect(state([9_000, 9_000, 9_000, 100, 100, 100, 100], today: 7)?.state == .notReached)
        #expect(state([9_000, 9_000, 9_000, 100, nil, nil, 100], today: 7)?.state == .unknown)
        #expect(state([9_000, 9_000, 9_000, 100, nil, nil, 100], today: 7)?.text == "Steps: 3 of 5 days")
    }

    @Test("Weekly targets: sums can be reached early, averages only at the end")
    func weeklyTargets() throws {
        var zones: [DayKey: Double] = [:], sleep: [DayKey: Double] = [:]
        for offset in 0..<4 { zones[monday + offset] = 40; sleep[monday + offset] = 80 }
        let running = try #require(progress(run(done: []), [.zones23Minutes: zones, .sleepScore: sleep], today: monday + 3).weeks.first)
        #expect(running.targets.map(\.state) == [.open, .reached, .open])
        #expect(running.targets[1].value == 160)
        // Four of seven nights are not enough to say how the week was.
        let over = try #require(progress(run(done: []), [.zones23Minutes: zones, .sleepScore: sleep], today: monday + 8).weeks.first)
        #expect(over.targets.map(\.state) == [.unknown, .reached, .unknown])
        sleep[monday + 5] = 40
        let judged = try #require(progress(run(done: []), [.sleepScore: sleep], today: monday + 8).weeks.first)
        #expect(judged.targets[2].state == .reached && judged.targets[2].value == 72)
        #expect(judged.targets[1].state == .unknown && judged.targets[1].value == nil)
    }

    @Test("A limit is only kept when the day is over, a goal can be reached at noon")
    func limits() throws {
        let program = HeraFileImporter.read("""
        type,key,title,metric,compare,value,per,length
        program,p,P,,,,,4 weeks
        target,c,,caffeine,<=,200,day,
        target,s,,steps,>=,8000,day,
        target,b,,protein,,100-130,day,
        target,h,,sleepScore,<=,90,day,
        """).file.programs[0]
        func targets(_ today: Int) throws -> [TargetProgress] {
            var values: [MetricID: [DayKey: Double]] = [:]
            for offset in 0..<7 { for (metric, value) in [(MetricID.caffeine, 0.0), (.steps, 9_000), (.protein, 110), (.sleepScore, 80)] { values[metric, default: [:]][monday + offset] = value } }
            let schedule = ProgramSchedule(program: program, run: ProgramRun(program: "p", start: monday), clock: usual, today: monday + today)
            return try #require(ProgramProgress(schedule, values: values).weeks.first).targets
        }
        let sunday = try targets(6), over = try targets(7)
        // A night is over in the morning.
        #expect(sunday.map(\.state) == [.open, .reached, .open, .reached] && sunday.map(\.daysMet) == [6, 7, 6, 7])
        #expect(over.map(\.state) == [.reached, .reached, .reached, .reached])
    }

    @Test("A changed file changes the days from then on, not the weeks that are over")
    func changedFile() throws {
        let old = HeraFileImporter.read("type,key,title,days,length,metric,compare,value\nprogram,p,P,,4 weeks\nhabit,walk,Walk,daily\nsession,run,Run,mon;thu\ntest,x,Look,day 5\ntarget,t,T,,,steps,>=,8000").file.programs[0]
        let new = HeraFileImporter.read("type,key,title,days,length\nprogram,p,P,,4 weeks\nhabit,walk,Walk,daily\nhabit,water,Water,daily").file.programs[0]
        var run = ProgramRun(program: "p", start: monday)
        for offset in 0..<9 { run.set(DoneMark(item: "walk", day: monday + offset)) }
        for offset in [0, 3, 7] { run.set(DoneMark(item: "run", day: monday + offset)) }
        run.set(DoneMark(item: "x", day: monday + 4))
        func progress(_ program: Program) -> ProgramProgress { ProgramProgress(ProgramSchedule(program: program, run: run, clock: usual, today: monday + 9), values: [:]) }
        #expect(progress(old).weeks.map(\.text) == ["10 of 10 done", "3 of 3 done"])
        // Wednesday of the second week a new file comes in.
        run.keep(old, before: monday + 9)
        let after = progress(new)
        #expect(after.weeks.map(\.text) == ["10 of 10 done", "3 of 3 done"])
        #expect(after.weeks.map(\.targets.count) == [1, 0] && after.milestones.map(\.state) == [.reached(monday + 4, value: nil)])
        let plan = ProgramSchedule(program: new, run: run, clock: usual, today: monday + 9)
        #expect(plan.day(monday + 8).items.map(\.item.key) == ["walk"] && plan.day(monday + 9).items.map(\.item.key) == ["walk", "water"])
        // Another change on the same day, or taking it back, doesn't touch the past either.
        run.keep(new, before: monday + 9)
        #expect(run.earlier.map(\.until) == [monday + 8] && progress(old).weeks.map(\.text) == ["10 of 10 done", "3 of 3 done"])
        // Changed before it began: there is no past to keep.
        var fresh = ProgramRun(program: "p", start: monday)
        fresh.keep(old, before: monday)
        #expect(fresh.earlier.isEmpty)
        // A program that was over and gets longer: the days in between were free, not missed.
        var short = old, longer = ProgramRun(program: "p", start: monday)
        short.days = 7
        longer.keep(short, before: monday + 14)
        let gap = ProgramSchedule(program: old, run: longer, clock: usual, today: monday + 14)
        #expect(gap.day(monday + 6).items.count == 1 && gap.day(monday + 10).items.isEmpty && gap.day(monday + 14).items.count == 2)
    }

    @Test("Tests: planned, reached before the day, measured, missed")
    func milestones() {
        #expect(progress(run(done: []), today: monday).milestones.map(\.state) == [.planned, .planned])
        #expect(progress(run(done: []), [.sixMinuteWalk: [monday + 5: 610, monday - 5: 650]], today: monday + 6).milestones.first?.state == .reached(monday + 5, value: 610))
        #expect(progress(run(done: []), [.sixMinuteWalk: [monday + 13: 550]], today: monday + 14).milestones.first?.state == .measured(monday + 13, value: 550))
        #expect(progress(run(done: []), today: monday + 20).milestones.first?.state == .missed)
        var done = run(done: [])
        // The value stays on the device where it was measured. Another one only knows that the test is done.
        done.set(DoneMark(item: "walk", day: monday + 13))
        #expect(progress(done, today: monday + 20).milestones.first?.state == .planned)
        done.set(DoneMark(item: "walk", day: monday + 13, value: 640))
        done.set(DoneMark(item: "end", day: monday + 27))
        #expect(progress(done, today: monday + 28).milestones.map(\.state) == [.reached(monday + 13, value: 640), .reached(monday + 27, value: nil)])
    }

    @Test("Words are honest and kind, in both languages")
    func words() {
        let good = progress(run(done: [0, 2, 4]), today: monday + 7), poor = progress(run(done: [0]), today: monday + 7)
        #expect(good.comment == "Week 1: 3 of 3 done. The plan fits your week.")
        #expect(poor.comment.hasPrefix("Week 1: 1 of 3 done. Maybe the plan is too full"))
        #expect(german { poor.comment }.hasPrefix("Woche 1: 1 von 3 erledigt."))
        #expect(good.statusText == "Week 2 of 4")
        let plan = ProgramSchedule(program: program, run: run(done: [0]), clock: usual, today: monday + 2)
        let summary = ProgramProgress(plan, values: [:]).buddySummary(today: plan.day(monday + 2))
        #expect(summary.contains("Base: Week 1 of 4") && summary.contains("Goal: A calm heart") && summary.contains("Today: Run, Any time"))
        #expect(summary.contains("Coming up: Six minutes, 17 January"))
        #expect(german { ProgramProgress(plan, values: [:]).buddySummary(today: plan.day(monday + 2)) }.contains("Kommt noch: Six minutes, 17. Jänner"))
    }

    @Test("Goals: from, now, share of the way")
    func goals() throws {
        let plan = GoalPlan(key: "w", metric: .weight, from: 84, goal: ValueGoal(.atMost, 78), by: monday + 60)
        let half = try #require(GoalProgress(plan, values: [monday + 10: 81], began: monday, today: monday + 15))
        #expect(half.share == 0.5 && half.timeShare == 0.25 && half.daysLeft == 45 && !half.isReached)
        #expect(half.text == "Now 81.0\u{00A0}kg, goal at most 78.0\u{00A0}kg. 50% of the way, 45 days left.")
        #expect(GoalProgress(plan, values: [monday + 10: 77.5], began: monday, today: monday + 15)?.isReached == true)
        // In the wrong direction it is zero, not less.
        #expect(GoalProgress(plan, values: [monday: 86], began: monday, today: monday)?.share == 0)
        #expect(GoalProgress(plan, values: [:], began: monday, today: monday) == nil)
        #expect(GoalProgress(plan, values: [monday - 40: 80], began: monday, today: monday) == nil)
        let range = GoalPlan(key: "p", metric: .weight, from: 70, goal: ValueGoal(.between, 74, upper: 78))
        #expect(GoalProgress(range, values: [monday: 72], began: monday, today: monday)?.share == 0.5)
        // Steps are averaged over the week.
        let steps = GoalPlan(key: "s", metric: .steps, from: 4_000, goal: ValueGoal(.atLeast, 8_000))
        #expect(GoalProgress(steps, values: [monday: 5_000, monday + 1: 7_000], began: monday, today: monday + 1)?.current == 6_000)
        // 300 steps at breakfast don't take back a goal that was reached yesterday, and a day without coffee so far doesn't reach one.
        var week = Dictionary(uniqueKeysWithValues: (1...7).map { (monday - $0, 8_000.0) })
        #expect(GoalProgress(steps, values: week, began: monday - 30, today: monday)?.current == 8_000)
        week[monday] = 300
        #expect(GoalProgress(steps, values: week, began: monday - 30, today: monday)?.isReached == true)
        week[monday] = 15_000
        #expect(GoalProgress(steps, values: week, began: monday - 30, today: monday)?.current == 9_000)
        let coffee = GoalPlan(key: "c", metric: .caffeine, from: 300, goal: ValueGoal(.atMost, 200))
        let cups = Dictionary(uniqueKeysWithValues: (0...7).map { (monday - $0, $0 == 0 ? 0.0 : 210) })
        #expect(GoalProgress(coffee, values: cups, began: monday - 30, today: monday)?.isReached == false)
    }
}
