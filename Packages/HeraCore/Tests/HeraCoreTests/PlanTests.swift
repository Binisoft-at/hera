import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraJournal
import HeraPrograms

@Suite("Programs and imported files meet the journal and the scores")
struct PlanTests {
    @Test("An own factor from a file keeps its identity and is found by key and title")
    func factor() {
        let plan = FactorPlan(key: "gruener_tee", title: "Grüner Tee", kind: .number, unit: "Tassen", high: 12)
        let factor = plan.journalFactor
        #expect(factor.isCustom && factor == plan.journalFactor)
        let book = FactorBook(custom: [factor])
        #expect(book.factor(named: "gruener_tee")?.id == factor.id)
        #expect(book.factor(named: "Grüner Tee")?.id == factor.id)
        #expect(book.factor(named: "Alkohol")?.id == "alcohol")
        #expect(book.factor(named: "alcohol")?.id == "alcohol")
        #expect(book.factor(named: "something else") == nil)
        #expect(PlanAnswer.number(3).value(for: factor) == .amount(3))
    }

    @Test("Answers survive the one number they are stored as", arguments: JournalCatalog.all.filter { !$0.isAutomatic })
    func storage(_ factor: JournalFactor) {
        var values: [JournalValue] = [.no]
        switch factor.answer {
        case .yesNo: values.append(.yes)
        case .amount(_, let step, let start, _, _): values += [.amount(start), .amount(start + step)]
        case .scale(let low, let high): values = [.scale(low), .scale(high)]
        case .time: values += [.time(ClockTime(minutes: 0)), .time(ClockTime(minutes: 1_250))]
        }
        for value in values {
            let number = factor.stored(value)
            #expect(number != nil)
            #expect(number.flatMap(factor.value(stored:)) == factor.cleaned(value))
        }
    }

    @Test("Every built-in program gives a day with real times", arguments: BuiltInProgram.allCases)
    func agenda(_ builtIn: BuiltInProgram) throws {
        let today = DayKey(MomentTests.now, timeZone: MomentTests.zone)
        let program = try #require(builtIn.program(german: true))
        let active = ActiveProgram(program: program, run: ProgramRun(program: program.key, start: today - today.weekday + 1))
        let clock = Agenda.clock(wake: MomentTests.series[.wakeTime], bed: MomentTests.series[.bedtime], tonight: nil, workouts: [], today: today, timeZone: MomentTests.zone)
        #expect((5 * 60...9 * 60).contains(clock.wake.minutes))
        #expect(clock.bed.minutes > 20 * 60 || clock.bed.minutes < 3 * 60)
        let values = MomentTests.series.mapValues { $0.dictionary() }
        var found = 0
        for day in DayKey.range(today, today + 6) {
            let agenda = Agenda([active], on: day, today: today, values: values, clock: clock)
            #expect(agenda.days.count == 1)
            found += agenda.items.count
            #expect(agenda.doneCount == 0)
            #expect(agenda.snapshotItems(timeZone: MomentTests.zone).allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty })
        }
        #expect(found > 0)
    }

    @Test("The plan shows Hera's own time for the last coffee, and after enough cups it is no next step any more")
    func lastCoffee() throws {
        let zone = MomentTests.zone, today = DayKey(MomentTests.now, timeZone: zone)
        let program = try #require(BuiltInProgram.betterSleep.program(german: false))
        let active = ActiveProgram(program: program, run: ProgramRun(program: program.key, start: today - 6))
        func at(_ hour: Double, _ day: DayKey) -> Date { day.start(in: zone).addingTimeInterval(hour * 3_600) }
        func plan(_ doses: [Double], bed: Double = 22.75) throws -> (item: PlannedItem, agenda: Agenda) {
            let caffeine = CaffeineModel().day(doses: doses.map { TimedSample(start: at($0, today), value: 85) }, now: at(12, today), bedtime: at(bed, today), timeZone: zone)
            let clock = Agenda.clock(wake: nil, bed: nil, tonight: nil, caffeine: caffeine, workouts: [], today: today, timeZone: zone)
            let agenda = Agenda([active], on: today, today: today, values: [:], clock: clock)
            let item = try #require(agenda.items.first { $0.item.key == ProgramItem.lastCoffeeKey })
            let card = caffeine.lastCoffee.map { ClockTime($0, timeZone: zone).minutes }
            if let card { #expect(item.minute == card && !item.isEnough) }
            let tomorrow = Agenda([active], on: today + 1, today: today, values: [:], clock: clock)
            #expect(tomorrow.items.first { $0.item.key == ProgramItem.lastCoffeeKey }?.timeText == "14:00")
            return (item, agenda)
        }
        #expect(try plan([]).item.timeText == "13:45")
        let enough = try plan([7.5, 10])
        #expect(enough.item.isEnough && enough.item.timeText == "10:00, no more today")
        #expect(!enough.agenda.plan(timeZone: zone).contains { $0.title == enough.item.item.title })
        #expect(enough.agenda.counted.contains { $0.id == enough.item.id })
        // A quarter past midnight, before a late bedtime: the coffee of the evening before says nothing about the new day.
        #expect(try plan([], bed: 0.5).item.timeText == "14:00")
    }

    @Test("What comes next is never a step from this morning while the evening still has one")
    func next() throws {
        let today = DayKey(MomentTests.now, timeZone: MomentTests.zone), clock = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380))
        func item(_ key: String, _ hour: Int?) -> ProgramItem {
            ProgramItem(key: key, kind: .habit, title: key, schedule: ItemSchedule(times: hour.map { [.clock(ClockTime(minutes: $0 * 60))] } ?? []))
        }
        let program = Program(key: "p", title: "P", items: [item("up", 7), item("walk", 12), item("dim", 22), item("water", nil)])
        var active = ActiveProgram(program: program, run: ProgramRun(program: "p", start: today))
        func next(_ hour: Double) -> String? {
            Agenda([active], on: today, today: today, values: [:], clock: clock).next(in: "p", at: Int(hour * 60))?.item.key
        }
        #expect(next(6) == "up" && next(7.9) == "up" && next(8.5) == "walk" && next(15) == "dim")
        // Without a time it is possible all day.
        #expect(next(23.5) == "water")
        active.run.set(DoneMark(item: "dim", day: today))
        active.run.set(DoneMark(item: "water", day: today))
        #expect(next(15) == "up", "Nothing else is left")
        for key in ["up", "walk"] { active.run.set(DoneMark(item: key, day: today)) }
        #expect(next(15) == nil)
        #expect(Agenda([active], on: today, today: today, values: [:], clock: clock).next(in: "other", at: 0) == nil)
    }

    @Test("A coming day shows the planned session, or rest when the training program has none")
    func training() throws {
        let today = DayKey(MomentTests.now, timeZone: MomentTests.zone), clock = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380))
        let sleep = try #require(BuiltInProgram.morningLight.program(german: true)), cardio = try #require(BuiltInProgram.zone2.program(german: true))
        var run = ProgramRun(program: cardio.key, start: today - today.weekday + 1)
        func plans(_ programs: [ActiveProgram]) -> [PlannedTraining?] {
            DayKey.range(today + 1, today + 7).map { Agenda(programs, on: $0, today: today, values: [:], clock: clock).training }
        }
        #expect(plans([]).allSatisfy { $0 == nil })
        // Morning light has no workouts, so its days are no rest days either.
        #expect(plans([ActiveProgram(program: sleep, run: ProgramRun(program: sleep.key, start: today - 3))]).allSatisfy { $0 == nil })
        let week = plans([ActiveProgram(program: cardio, run: run)])
        #expect(week.contains(.rest))
        let sessions = week.compactMap { plan -> String? in
            guard case .session(let title, let symbol, let count) = plan else { return nil }
            #expect(!symbol.isEmpty && count > 0)
            return title
        }
        #expect(!sessions.isEmpty && sessions.allSatisfy { !$0.isEmpty })
        run.start = today + 30
        #expect(plans([ActiveProgram(program: cardio, run: run)]).allSatisfy { $0 == nil })
    }

    @Test("Ticking an item off shows up everywhere")
    func done() throws {
        let today = DayKey(MomentTests.now, timeZone: MomentTests.zone)
        let program = try #require(BuiltInProgram.morningLight.program(german: true))
        var active = ActiveProgram(program: program, run: ProgramRun(program: program.key, start: today))
        let clock = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380))
        let before = Agenda([active], on: today, today: today, values: [:], clock: clock)
        let item = try #require(before.counted.first)
        active.run.set(item.mark())
        let after = Agenda([active], on: today, today: today, values: [:], clock: clock)
        #expect(after.doneCount == 1)
        #expect(after.item(program: program.key, snapshotKey: item.snapshotKey)?.state == .done)
        #expect(after.plan(timeZone: MomentTests.zone).contains { $0.isDone })
    }

    @Test("A late tick from the watch and a second, shorter time never replace a finished session")
    func keepsFinished() throws {
        let today = DayKey(MomentTests.now, timeZone: MomentTests.zone), now = MomentTests.now
        let program = try #require(BuiltInProgram.morningLight.program(german: true))
        let clock = DayClock(wake: ClockTime(minutes: 420), bed: ClockTime(minutes: 1_380))
        func item(_ mark: ((PlannedItem) -> DoneMark)? = nil) throws -> PlannedItem {
            var active = ActiveProgram(program: program, run: ProgramRun(program: program.key, start: today))
            let open = try #require(Agenda([active], on: today, today: today, values: [:], clock: clock).counted.first)
            guard let mark else { return open }
            active.run.set(mark(open))
            return try #require(Agenda([active], on: today, today: today, values: [:], clock: clock).item(program: program.key, snapshotKey: open.snapshotKey))
        }
        let open = try item(), done = try item { $0.mark(seconds: 600, answers: ["squats": "12"], at: now) }
        let ticked = try item { $0.mark(at: now) }, partly = try item { $0.mark(.partly, seconds: 200, answers: ["squats": "8"], at: now) }

        #expect(open.takesTick(isDone: true, at: now) && !open.takesTick(isDone: false, at: now))
        #expect(!done.takesTick(isDone: true, at: now + 60), "It is done already")
        #expect(!done.takesTick(isDone: false, at: now - 60) && done.takesTick(isDone: false, at: now + 60))
        #expect(!partly.takesTick(isDone: true, at: now - 60) && partly.takesTick(isDone: true, at: now + 60))

        #expect(partly.ticked(at: now + 60).state == .done && partly.ticked(at: now + 60).answers == ["squats": "8"])
        #expect(open.ticked(at: now) == open.mark(at: now))

        let short = open.mark(.partly, seconds: 200, answers: ["squats": "8"], at: now + 60), full = open.mark(seconds: 900, at: now + 60)
        #expect(open.merged(short) == short && partly.merged(short) == short && done.merged(full) == full)
        #expect(done.merged(short) == nil)
        #expect(ticked.merged(short)?.state == .done && ticked.merged(short)?.answers == ["squats": "8"])
    }

    @Test("One more time on the same day never takes the place of another entry")
    func freeSlot() {
        let day = DayKey(year: 2026, month: 12, day: 14)
        #expect(DoneMark.freeSlot(on: day, in: []) == 0)
        #expect(DoneMark.freeSlot(on: day, in: [DoneMark(item: "s", day: day, slot: 1), DoneMark(item: "s", day: day - 1, slot: 4)]) == 2)
    }

    @Test("An experiment from a file becomes the journal's experiment")
    func experiment() throws {
        let day = DayKey(year: 2026, month: 12, day: 14)
        let plan = ExperimentPlan(key: "no-alcohol", question: "?", factor: "Alkohol", change: .avoid, outcome: .recovery, baselineDays: 10, testDays: 14)
        let experiment = try #require(plan.experiment(startingOn: day, factors: FactorBook()))
        #expect(experiment.factorID == "alcohol" && experiment.totalDays == 24 && experiment.goal == .avoid)
        #expect(plan.experiment(startingOn: day, factors: FactorBook()) == experiment)
    }
}

@Suite("A program from Claude, with the checks of the buddy")
struct ProgramFromClaudeTests {
    private func lines(_ rows: String) throws -> [String] {
        try ProgramProposal.read("type,key,title,text,days,amount\nprogram,p,Evening,,,\n" + rows, known: [], refused: HeraTools.refused).get().lines
    }

    @Test("No illness and no dose in its texts; an amount only where the card shows it")
    func texts() throws {
        for text in ["Take 5,000 IU of vitamin D", "Nimm zwei Tabletten", "You have high blood pressure"] {
            #expect(throws: ProgramProposal.Refusal.self) { try lines("habit,h,Morning,\"\(text)\",daily,") }
        }
        #expect(try lines("supplement,m,Magnesium,With water,daily,200 mg").contains("Supplement: Magnesium, 200 mg, Every day"))
        #expect(try lines("session,s,Walk,\"If you have a heart condition, ask your doctor first. Drink 300 ml of water.\",daily,").count == 2)
    }

    /// If good programs were refused, Claude couldn't write one either.
    @Test("Hera's own programs pass", arguments: BuiltInProgram.allCases, [false, true])
    func ownPrograms(_ builtIn: BuiltInProgram, _ german: Bool) throws {
        let found = try #require(builtIn.program(german: german)).texts.flatMap(HeraTools.refused)
        // The general upper limit for caffeine, with its source.
        #expect(found.allSatisfy { $0.contains("400 mg") }, "\(found)")
    }
}
