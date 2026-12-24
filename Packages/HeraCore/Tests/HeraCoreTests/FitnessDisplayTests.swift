import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraPrograms

@Suite("Words and sums of the fitness pages")
struct FitnessDisplayTests {
    private let today = DayKey("2026-12-22")!

    // MARK: Sums

    @Test("Adds up a period and compares it only when the days before are known")
    func runningTotal() throws {
        let long = MetricSeries(Dictionary(uniqueKeysWithValues: (0..<60).map { (today - $0, $0 < 28 ? 100 : 80) }))
        let total = try #require(RunningTotal(long, metric: .activeEnergy, endingOn: today, days: 28))
        #expect(total.current.count == 28 && total.total == 2_800 && total.current.first == 100)
        #expect(total.previousTotal == 2_240)
        #expect(abs((total.change ?? 0) - 0.25) < 1e-9)
        #expect(total.changeDelta?.text == "25%" && total.changeDelta?.spoken == "25% more than before")
        let short = MetricSeries(Dictionary(uniqueKeysWithValues: (0..<35).map { (today - $0, 100) }))
        #expect(try #require(RunningTotal(short, metric: .activeEnergy, endingOn: today, days: 28)).previous == nil)
        #expect(RunningTotal(MetricSeries(), metric: .steps, endingOn: today, days: 7) == nil)
        #expect(RunningTotal(long, metric: .steps, endingOn: today - 200, days: 7) == nil)
    }

    @Test("Sets exist only on training days, so a few days are enough to compare")
    func sparse() throws {
        let sets = MetricSeries([today - 1: 12, today - 4: 10, today - 9: 8, today - 12: 14])
        let week = try #require(RunningTotal(sets, metric: .hardSets, endingOn: today, days: 7))
        #expect(week.total == 22 && week.previousTotal == 22)
        #expect(week.current == [0, 0, 10, 10, 10, 22, 22])
    }

    // MARK: Workouts

    private func entry(_ day: DayKey, _ kind: ActivityKind, _ name: String = "", minutes: Double = 45) -> WorkoutEntry {
        let start = day.start().addingTimeInterval(9 * 3_600)
        return WorkoutEntry(workout: WorkoutRecord(kind: kind, start: start, end: start.addingTimeInterval(minutes * 60)), name: name.isEmpty ? kind.title : name, day: day)
    }

    @Test("Groups by week and month, newest first, and nothing gets lost")
    func groups() {
        let entries = [0, 1, 6, 9, 20, 40, 400].map { entry(today - $0, $0 % 2 == 0 ? .running : .strength) }
        for grouping in WorkoutGrouping.allCases {
            let groups = WorkoutBook.groups(entries.shuffled(), by: grouping, today: today)
            #expect(groups.flatMap(\.entries).map(\.id) == entries.map(\.id))
            #expect(Set(groups.map(\.id)).count == groups.count)
            #expect(groups.map(\.start) == groups.map(\.start).sorted(by: >))
            #expect(groups.allSatisfy { !$0.title.isEmpty && !$0.summary.isEmpty })
        }
        let weeks = WorkoutBook.groups(entries, by: .week, today: today)
        #expect(weeks[0].start == today.weekStart && weeks[0].entries.count == 2 && weeks[0].minutes == 90)
        #expect(weeks[0].title == tr("This week", "Diese Woche") && weeks[1].title == tr("Last week", "Letzte Woche"))
        #expect(WorkoutBook.groups(entries, by: .month, today: today).last?.title.contains("2025") == true)
    }

    @Test("Finds a workout by name, kind and date, without caring about accents")
    func search() {
        let entries = [entry(today, .strength, "Rücken und Bizeps"), entry(today - 1, .running), entry(today - 2, .strength, "Beine")]
        #expect(WorkoutBook.find(entries, kind: nil, text: "rucken").map(\.name) == ["Rücken und Bizeps"])
        #expect(WorkoutBook.find(entries, kind: .strength, text: "").count == 2)
        #expect(WorkoutBook.find(entries, kind: .running, text: "beine").isEmpty)
        #expect(WorkoutBook.find(entries, kind: nil, text: HeraFormat.month(12)).count == 3)
        #expect(WorkoutBook.find(entries, kind: nil, text: "   ").count == 3)
        #expect(WorkoutBook.kinds(entries) == [.strength, .running])
    }

    // MARK: Programs

    @Test("Every built-in program lands where people look for it")
    func categories() throws {
        let expected: [BuiltInProgram: ProgramCategory] = [.betterSleep: .sleep, .zone2: .endurance, .norwegian: .endurance, .morningLight: .calm, .caffeineReset: .nutrition,
                                                           .stressDown: .calm, .strength: .strength, .moveMore: .everyday]
        for builtIn in BuiltInProgram.allCases {
            for german in [true, false] { #expect(ProgramCategory(try #require(builtIn.program(german: german))) == expected[builtIn], "\(builtIn)") }
        }
        #expect(ProgramCategory(Program(key: "empty", title: "Empty")) == .everyday)
    }

    @Test("Every rule becomes a sentence without codes", arguments: BuiltInProgram.allCases)
    func rules(_ builtIn: BuiltInProgram) throws {
        let program = try #require(builtIn.program(german: true))
        for rule in program.rules {
            let text = rule.whenText + " " + rule.thenText(in: program)
            #expect(!rule.whenText.isEmpty && !rule.thenText(in: program).isEmpty)
            for code in ["<", ">", "=", "avg", "timeAsleep", "sleepScore"] + program.items.map(\.key).filter({ $0.contains("-") }) { #expect(!text.contains(code), "\(text)") }
        }
    }

    @Test("The same shift of several items is said once")
    func sharedShift() {
        let program = Program(key: "p", title: "P", items: [ProgramItem(key: "dim", kind: .habit, title: "Dim"), ProgramItem(key: "calm", kind: .habit, title: "Calm")])
        func text(_ actions: [RuleAction]) -> String { ProgramRule(key: "r", conditions: [.mode(.sick)], actions: actions).thenText(in: program) }
        #expect(text([.shift(.item("dim"), minutes: -30), .shift(.item("calm"), minutes: -30)]) == tr("“Dim” and “Calm” start 30 min earlier", "„Dim“ und „Calm“ beginnen 30 min früher"))
        #expect(text([.shift(.item("dim"), minutes: -30), .shift(.item("calm"), minutes: 15)]).contains(tr(", and ", ", und ")))
        #expect(text([.shift(.item("dim"), minutes: -30)]) == tr("“Dim” starts 30 min earlier", "„Dim“ beginnt 30 min früher"))
    }

    @Test("Parts of a score that are missing for the same reason are named together")
    func gaps() {
        func row(_ id: String, _ detail: String, _ isAvailable: Bool = false) -> ScoreCard.Row { ScoreCard.Row(id: id, title: id.uppercased(), detail: detail, isAvailable: isAvailable) }
        let rows = [row("a", "x", true), row("b", "log"), row("c", "later"), row("d", "log"), row("e", ""), row("f", "")]
        let card = ScoreCard(result: ScoreResult(kind: .nutrition, value: 70, state: .ready, engine: "test"), word: "", summary: "", rows: rows)
        #expect(card.gaps.map(\.reason) == ["log"] && card.gaps.first?.names == "B, D")
        #expect(ScoreCard(result: card.result, word: "", summary: "", rows: Array(rows.prefix(3))).gaps.isEmpty)
    }

    @Test("All conditions and actions have words")
    func words() {
        let program = Program(key: "p", title: "P", items: [ProgramItem(key: "tempo", kind: .session, title: "Tempo"), ProgramItem(key: "easy", kind: .session, title: "Locker")])
        let targets: [RuleTarget] = [.item("tempo"), .hardSessions, .workouts, .sessions, .everything]
        var actions: [RuleAction] = [.add("easy"), .note]
        for target in targets { actions += [.replace(target, with: "easy"), .skip(target), .shorten(target, by: 0.5), .move(target, days: 1), .move(target, days: 2), .shift(target, minutes: -30)] }
        for action in actions {
            let text = ProgramRule(key: "r", conditions: [.mode(.sick)], actions: [action]).thenText(in: program)
            #expect(text.count > 8 && !text.contains("tempo") && !text.contains("easy"), "\(text)")
            #expect(text.prefix(1) == text.prefix(1).uppercased())
        }
        let goals: [ValueGoal] = [ValueGoal(.below, 34), ValueGoal(.above, 34), ValueGoal(.atLeast, 34), ValueGoal(.atMost, 34), ValueGoal(.equal, 34), ValueGoal(.between, 30, upper: 40)]
        for goal in goals { for metric in [MetricID.recovery, .steps, .bedtime] { #expect(RuleCondition.metric(metric, averageDays: 7, goal: goal).plainText.contains(metric.title)) } }
        #expect(WeekSet([1...4, 6...6])?.text.contains("1–4, 6") == true)
    }

    @Test("A week shows daily items once and the rest on their days", arguments: BuiltInProgram.allCases)
    func week(_ builtIn: BuiltInProgram) throws {
        let program = try #require(builtIn.program(german: true)), start = today.weekStart
        let clock = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380))
        let schedule = ProgramSchedule(program: program, run: ProgramRun(program: program.key, start: start), clock: clock, today: start)
        let days = schedule.days(start, start + (program.days ?? 28) - 1)
        let weeks = ProgramWeekPlan.weeks(days)
        #expect(weeks.count == program.weekCount)
        for week in weeks {
            #expect(!week.isEmpty)
            let own = days.filter { $0.day >= week.first && $0.day <= week.last }
            let shown = week.days.reduce(0) { $0 + $1.items.count } + week.everyDay.count * own.count
            #expect(shown == own.reduce(0) { $0 + $1.items.count })
        }
        #expect(!program.lengthText.isEmpty)
        for item in program.items { #expect(!item.schedule.dayText.isEmpty) }
    }

    @Test("In the running week \"every day\" shows the same time as today's list")
    func sameTimeAsToday() throws {
        let program = try #require(BuiltInProgram.betterSleep.program(german: true)), start = today.weekStart, now = start + 2
        let clock = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380), wakes: [start: ClockTime(minutes: 497), now: ClockTime(minutes: 424)])
        let days = ProgramSchedule(program: program, run: ProgramRun(program: program.key, start: start), clock: clock, today: now).days(start, start + 13)
        func wakeTime(_ items: [PlannedItem]) throws -> String? { try #require(items.first { $0.item.key == "same-wake-time" }).timeText }
        let own = try wakeTime(try #require(days.first { $0.day == now }).items), first = try wakeTime(days[0].items)
        #expect(own != nil && own != first)
        let weeks = ProgramWeekPlan.weeks(days, today: now)
        #expect(try wakeTime(weeks[0].everyDay) == own)
        #expect(try wakeTime(weeks[1].everyDay) == wakeTime(ProgramWeekPlan.weeks(days)[1].everyDay))
        #expect(try wakeTime(ProgramWeekPlan.weeks(days)[0].everyDay) == first)
    }

    @Test("A skipped week ends by itself, and every pause can end early")
    func pauses() throws {
        let program = Program(key: "p", title: "P", days: 28), start = today - 10
        var run = ProgramRun(program: "p", start: start)
        run.skipWeek(from: today)
        run.skipWeek(from: today)
        #expect(run.pauses == [ProgramPause(from: today, to: today + 6, reason: .rest)])
        #expect(run.pause(on: today + 6) != nil && run.pause(on: today + 7) == nil)
        #expect(run.programDay(on: today - 1, of: program, today: today) == 10)
        #expect(run.programDay(on: today + 7, of: program, today: today) == 11)
        run.endPause(on: today + 2)
        #expect(run.programDay(on: today + 2, of: program, today: today + 2) == 11)
        var open = ProgramRun(program: "p", start: start)
        open.pause(from: today, reason: .sick)
        #expect(open.pause(on: today + 100) != nil)
        open.endPause(on: today)
        #expect(open.pauses.isEmpty)
        open.pause(from: today + 1, reason: .travel)
        #expect(open.pause(on: today) == nil && open.nextPause(from: today) != nil)
        open.endPause(on: today)
        #expect(open.pauses.isEmpty)
        #expect(!open.isCompleted(program, today: today) && open.isCompleted(program, today: start + 28))
        open.ended = today
        #expect(!open.isCompleted(program, today: start + 28))
    }

    @Test("A card says in a few words how a program is going")
    func state() {
        let program = Program(key: "p", title: "P", days: 28)
        var active = ActiveProgram(program: program, run: ProgramRun(program: "p", start: today - 10))
        #expect(active.stateText(today: today).contains("2") && active.timeShare(today: today) == 10.0 / 28)
        #expect(active.stateText(today: today - 11) == tr("Starts tomorrow", "Beginnt morgen") && active.timeShare(today: today - 11) == 0)
        #expect(active.timeShare(today: today + 100) == 1)
        active.run.skipWeek(from: today)
        #expect(active.stateText(today: today).contains("28") && active.timeShare(today: today + 3) == 10.0 / 28)
        active.run.endPause(on: today)
        active.run.pause(from: today, reason: .rest)
        #expect(active.stateText(today: today + 3) == tr("Paused", "Pausiert"))
        active.run.endPause(on: today)
        active.run.ended = today
        #expect(active.stateText(today: today + 1).contains("22"))
    }

    // MARK: Goals

    @Test("Every metric gets a goal that can be set and reached", arguments: MetricID.allCases)
    func goal(_ metric: MetricID) {
        let step = GoalHelp.step(for: metric), limits = GoalHelp.limits(for: metric), comparison = GoalHelp.comparison(for: metric)
        #expect(step > 0 && limits.lowerBound < limits.upperBound)
        #expect((limits.upperBound - limits.lowerBound) / step >= 10)
        for current in [nil, metric.info.gauge.lowerBound, metric.info.gauge.upperBound, (metric.info.gauge.lowerBound + metric.info.gauge.upperBound) / 2] {
            let start = GoalHelp.start(for: metric, current: current, comparison: comparison)
            #expect(limits.contains(start))
            if let current {
                #expect(!GoalHelp.distanceText(ValueGoal(comparison, start), metric: metric, current: current).isEmpty)
                _ = GoalHelp.paceText(ValueGoal(comparison, start), metric: metric, current: current, today: today, by: today + 60)
            }
        }
    }

    @Test("Typical goals start where people would set them")
    func typical() {
        #expect(GoalHelp.step(for: .steps) == 500)
        #expect(GoalHelp.step(for: .vo2Max) == 0.5)
        #expect(GoalHelp.step(for: .recovery) == 5)
        #expect(GoalHelp.start(for: .steps, current: 7_420, comparison: .atLeast) == 8_500)
        #expect(GoalHelp.start(for: .recovery, current: 97, comparison: .atLeast) == 100)
        #expect(GoalHelp.comparison(for: .caffeine) == .atMost && GoalHelp.comparison(for: .weight) == .atMost)
        #expect(GoalHelp.distanceText(ValueGoal(.atMost, 78), metric: .weight, current: 80.3).contains("2"))
        #expect(GoalHelp.paceText(ValueGoal(.atMost, 78), metric: .weight, current: 77, today: today, by: today + 70) == nil)
        #expect(GoalHelp.paceText(ValueGoal(.atMost, 78), metric: .weight, current: 80, today: today, by: nil) == nil)
        #expect(GoalHelp.current(.vo2Max, MetricSeries([today - 30: 44]), today: today) == 44)
        #expect(GoalHelp.current(.steps, MetricSeries([today - 30: 44]), today: today) == nil)
        // The number next to a new goal is the one the goal shows afterwards, also in the morning.
        let steps = MetricSeries([today - 2: 8_000, today - 1: 9_000, today: 200])
        let goal = GoalPlan(key: "s", metric: .steps, goal: ValueGoal(.atLeast, 10_000))
        #expect(GoalHelp.current(.steps, steps, today: today) == 8_500 && GoalHelp.progress(goal, steps, began: today, today: today)?.current == 8_500)
        let plan = GoalPlan(key: "g", metric: .vo2Max, from: 44, goal: ValueGoal(.atLeast, 48))
        let progress = GoalHelp.progress(plan, MetricSeries([today - 30: 46]), began: today - 60, today: today)
        #expect(progress?.current == 46 && progress?.share == 0.5)
        #expect(GoalHelp.progress(plan, MetricSeries(), began: today, today: today) == nil)
    }
}
