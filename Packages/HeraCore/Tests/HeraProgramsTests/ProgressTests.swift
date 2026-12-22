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

    @Test("Tests: planned, reached before the day, measured, missed")
    func milestones() {
        #expect(progress(run(done: []), today: monday).milestones.map(\.state) == [.planned, .planned])
        #expect(progress(run(done: []), [.sixMinuteWalk: [monday + 5: 610, monday - 5: 650]], today: monday + 6).milestones.first?.state == .reached(monday + 5, value: 610))
        #expect(progress(run(done: []), [.sixMinuteWalk: [monday + 13: 550]], today: monday + 14).milestones.first?.state == .measured(monday + 13, value: 550))
        #expect(progress(run(done: []), today: monday + 20).milestones.first?.state == .missed)
        var done = run(done: [])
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
    }
}
