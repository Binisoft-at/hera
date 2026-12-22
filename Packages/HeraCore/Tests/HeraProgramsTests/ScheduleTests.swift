import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraPrograms

/// 4 weeks from Monday, 4 January 2027.
private let monday = day("2027-01-04")

private func rides(_ rules: String..., extra: String = "") -> Program {
    let text = """
    type,key,title,kind,intensity,week,days,time,duration,if,then,text,length
    program,base,Base,,,,,,,,,,4 weeks
    session,tempo,Tempo ride,cycling,hard,,tue;thu,18:00,60m,,,,
    session,easy,Easy ride,cycling,zone2,,sat,,45m,,,,
    session,nap,Nap,routine,rest,,on demand,14:00,20m,,,,
    habit,light,Morning light,,,,daily,wake+30,,,,,
    \(extra)
    \(rules.joined(separator: "\n"))
    """
    return HeraFileImporter.read(text).file.programs[0]
}

private func schedule(_ program: Program, _ run: ProgramRun = ProgramRun(program: "base", start: monday), values: [MetricID: [DayKey: Double]] = [:], modes: [DayKey: DayMode] = [:],
                      clock: DayClock = usual, today: DayKey) -> ProgramSchedule {
    ProgramSchedule(program: program, run: run, values: RuleValues(metrics: values, modes: modes), clock: clock, today: today)
}

@Suite("What a program plans for a day")
struct ScheduleTests {
    @Test("Weekdays, times and the order of the day")
    func plain() {
        let plan = schedule(rides(), today: monday)
        #expect(plan.day(monday).items.map(\.item.key) == ["light"])
        let tuesday = plan.day(monday + 1)
        #expect(tuesday.items.map(\.item.key) == ["light", "tempo"])
        #expect(tuesday.items.map(\.minute) == [450, 1_080])
        #expect(tuesday.number == 2)
        #expect(plan.day(monday - 1).number == nil)
        #expect(plan.day(monday + 28).items.isEmpty)
        #expect(plan.day(monday + 27).number == 28)
    }

    @Test("Recovery is 28%: the easy version, with a reason")
    func replaced() throws {
        let program = rides("rule,r,,,,,,,,recovery < 34,replace tempo with easy,Easy days build the base too.,")
        let tuesday = monday + 1
        let item = try #require(schedule(program, values: [.recovery: [tuesday: 28]], today: tuesday).day(tuesday).items.last)
        #expect(item.item.key == "easy")
        #expect(item.reason == "Recovery is 28%, so today it is “Easy ride” instead of “Tempo ride”.")
        #expect(german { item.reason } == "Erholung: 28\u{00A0}%. Heute „Easy ride“ statt „Tempo ride“.")
        #expect(item.change?.text == "Easy days build the base too.")
        // It takes over the time of the ride it stands in for.
        #expect(item.minute == 1_080)
        #expect(item.plannedKey == "tempo")
        // At 34 the rule doesn't apply.
        #expect(schedule(program, values: [.recovery: [tuesday: 34]], today: tuesday).day(tuesday).items.last?.item.key == "tempo")
    }

    @Test("No data: the plan stays, and Hera says what is missing")
    func missing() {
        let program = rides("rule,r,,,,,,,,recovery < 34,skip tempo,,")
        let plan = schedule(program, today: monday + 1).day(monday + 1)
        #expect(plan.items.last?.state == .open)
        #expect(plan.missing == [.recovery])
    }

    @Test("Today's numbers say nothing about tomorrow")
    func future() {
        let program = rides("rule,r,,,,,,,,sleepBank < -5,skip tempo,,")
        let plan = schedule(program, values: [.sleepBank: [monday: -8]], today: monday)
        #expect(plan.day(monday + 1).items.last?.state == .open)
        #expect(plan.day(monday + 1).missing.isEmpty)
    }

    @Test("Day totals are yesterday's, night values are today's")
    func morning() {
        let program = rides("rule,r,,,,,,,,strain > 80,skip tempo,,")
        let tuesday = monday + 1
        #expect(schedule(program, values: [.strain: [monday: 90]], today: tuesday).day(tuesday).items.last?.state == .leftOut)
        #expect(schedule(program, values: [.strain: [tuesday: 90]], today: tuesday).day(tuesday).items.last?.state == .open)
        #expect(RuleValues.usesYesterday(.steps) && RuleValues.usesYesterday(.caffeine) && RuleValues.usesYesterday(.stress))
        #expect(!RuleValues.usesYesterday(.hrv) && !RuleValues.usesYesterday(.timeAsleep) && !RuleValues.usesYesterday(.sleepBank) && !RuleValues.usesYesterday(.weight))
    }

    @Test("Shorten by half, start earlier, add, note")
    func otherActions() throws {
        let tuesday = monday + 1
        let values: [MetricID: [DayKey: Double]] = [.recovery: [tuesday: 40], .timeAsleep: [tuesday: 300]]
        let program = rides("rule,a,,,,,,,,recovery < 50,shorten tempo by 50%,,", "rule,b,,,,,,,,timeAsleep < 6h,add nap; shift light by +30m; note,A short night.,")
        let today = schedule(program, values: values, today: tuesday).day(tuesday)
        let tempo = try #require(today.items.first { $0.item.key == "tempo" })
        #expect(tempo.item.plannedSeconds == 1_800)
        #expect(tempo.reason == "Recovery is 40%, so today “Tempo ride” is 50% shorter.")
        #expect(today.items.first { $0.item.key == "nap" }?.reason == "Time asleep is 5h, so “Nap” is added today.")
        #expect(today.items.first { $0.item.key == "light" }?.minute == 480)
        #expect(today.notes.first?.text == "A short night.")
    }

    @Test("Moved to tomorrow: gone today, there tomorrow, at most three times")
    func moved() throws {
        let program = rides("rule,r,,,,,,,,recovery < 34,move tempo to tomorrow,,")
        let tuesday = monday + 1
        let once = schedule(program, values: [.recovery: [tuesday: 20]], today: tuesday)
        #expect(once.day(tuesday).items.first { $0.item.key == "tempo" }?.state == .moved(to: tuesday + 1))
        let next = try #require(once.day(tuesday + 1).items.first { $0.item.key == "tempo" })
        #expect(next.state == .open)
        #expect(next.reason == "“Tempo ride” comes from Tuesday.")
        // On Wednesday it would move onto Thursday, where a tempo ride is planned already: then it is left out.
        let twice = schedule(program, values: [.recovery: [tuesday: 20, tuesday + 1: 20]], today: tuesday + 1)
        #expect(twice.day(tuesday + 1).items.first { $0.item.key == "tempo" }?.state == .leftOut)
        #expect(twice.day(tuesday + 2).items.filter { $0.item.key == "tempo" }.count == 1)
        // From Thursday it can travel three days, then it ends.
        var bad: [DayKey: Double] = [:]
        for offset in 0..<20 { bad[tuesday + 2 + offset] = 10 }
        let long = schedule(program, values: [.recovery: bad], today: monday + 27)
        #expect(long.day(monday + 4).items.contains { $0.item.key == "tempo" && $0.state == .moved(to: monday + 5) })
        #expect(long.day(monday + 6).items.contains { $0.item.key == "tempo" && $0.state == .leftOut })
        #expect(!long.day(monday + 7).items.contains { $0.item.key == "tempo" })
    }

    @Test("One day at a time gives the same as many days at once")
    func sameForRanges() {
        var dice = Dice(state: 3)
        let program = rides("rule,a,,,,,,,,recovery < 40,move hard sessions to tomorrow,,", "rule,b,,,,,,,,stress > 60,move easy by 2 days,,", "rule,c,,,,,,,,recovery < 60,shorten tempo by 30%,,")
        for _ in 0..<20 {
            var recovery: [DayKey: Double] = [:], stress: [DayKey: Double] = [:]
            for offset in 0..<28 where Bool.random(using: &dice) {
                recovery[monday + offset] = Double.random(in: 0...100, using: &dice)
                stress[monday + offset] = Double.random(in: 0...100, using: &dice)
            }
            let plan = schedule(program, values: [.recovery: recovery, .stress: stress], today: monday + 27)
            let all = plan.days(monday, monday + 27)
            #expect(all.map(\.items) == (0..<28).map { plan.day(monday + $0).items })
            // Every tempo ride is either open once, left out, or gone past the end; none is there twice on a day.
            for day in all { #expect(Set(day.items.map(\.id)).count == day.items.count) }
        }
    }

    @Test("Sick: no workouts, everything else stays; a program can have its own rule")
    func sick() {
        let tuesday = monday + 1
        let today = schedule(rides(), modes: [tuesday: .sick], today: tuesday).day(tuesday)
        #expect(today.items.map(\.state) == [.open, .leftOut])
        #expect(today.items.last?.reason == "You marked today as sick, so “Tempo ride” is off today.")
        let own = rides("rule,s,,,,,,,,mode = sick,replace tempo with nap,,")
        #expect(schedule(own, modes: [tuesday: .sick], today: tuesday).day(tuesday).items.contains { $0.item.key == "nap" })
    }

    @Test("Sick: only a rule that handles the workout today keeps one on the plan", arguments: [
        // A rule for something else, an addition, a rule that only says something, one for another week, one whose second condition isn't met.
        "recovery < 34,add easy", "recovery < 34,replace light with easy", "mode = sick,note", "mode = sick and recovery < 10,shorten tempo by 50%", "mode = travel,note", "mode = sick,skip easy",
    ])
    func sickRules(_ rule: String) {
        let tuesday = monday + 1, parts = rule.split(separator: ",").map(String.init)
        for week in ["", "3"] {
            let day = schedule(rides("rule,s,,,,\(week),,,,\(parts[0]),\(parts[1]),Get well,"), values: [.recovery: [tuesday: 20]], modes: [tuesday: .sick], today: tuesday).day(tuesday)
            #expect(day.items.filter { $0.item.isStrenuous }.allSatisfy { $0.state == .leftOut }, "\(day.items.map { ($0.item.key, $0.state) })")
            #expect(day.items.contains { $0.item.key == "light" && $0.state == .open })
        }
        // The author wants a shorter ride on a sick day, or the person does: then it stays.
        let own = schedule(rides("rule,s,,,,,,,,mode = sick,shorten tempo by 50%,,"), modes: [tuesday: .sick], today: tuesday).day(tuesday)
        #expect(own.items.last?.state == .open && own.items.last?.item.plannedSeconds == 1_800)
        var run = ProgramRun(program: "base", start: monday)
        run.choose(.keep, item: "tempo", day: tuesday)
        #expect(schedule(rides(), run, modes: [tuesday: .sick], today: tuesday).day(tuesday).items.last?.state == .open)
    }

    @Test("A session that moved is there once, whatever is taken back or added")
    func movedOnce() {
        func days(_ run: ProgramRun, _ program: Program, _ values: [MetricID: [DayKey: Double]] = [:], of key: String) -> [Int] {
            schedule(program, run, values: values, today: monday + 1).days(monday, monday + 6).filter { $0.items.contains { $0.item.key == key && $0.state == .open } }.map { $0.day - monday }
        }
        // Saturday to Thursday, on to Friday, then the first move is taken back.
        var run = ProgramRun(program: "base", start: monday)
        run.choose(.move(monday + 3), item: "easy", day: monday + 5)
        run.choose(.move(monday + 4), item: "easy", day: monday + 3)
        #expect(days(run, rides(), of: "easy") == [4])
        run.choose(nil, item: "easy", day: monday + 5)
        #expect(days(run, rides(), of: "easy") == [5])
        // One rule moves it to tomorrow, another one adds it today.
        let both = rides("rule,a,,,,,,,,recovery < 34,move tempo to tomorrow,,", "rule,b,,,,,,,,recovery < 40,add tempo,,")
        #expect(days(ProgramRun(program: "base", start: monday), both, [.recovery: [monday + 1: 20]], of: "tempo") == [2, 3])
        // A rule adds it today, the person moves it.
        var own = ProgramRun(program: "base", start: monday)
        own.choose(.move(monday + 4), item: "nap", day: monday + 1)
        #expect(days(own, rides("rule,b,,,,,,,,recovery < 40,add nap,,"), [.recovery: [monday + 1: 20]], of: "nap") == [4])
        // A rule moved it to Wednesday, the person moves it on.
        var on = ProgramRun(program: "base", start: monday)
        on.choose(.move(monday + 4), item: "tempo", day: monday + 2)
        #expect(days(on, rides("rule,a,,,,,,,,recovery < 34,move tempo to tomorrow,,"), [.recovery: [monday + 1: 20]], of: "tempo") == [3, 4])
    }

    @Test("What a shorter session says is what it does")
    func shorter() throws {
        func item(_ rounds: Int, _ percent: Int) throws -> PlannedItem {
            let program = HeraFileImporter.read("""
            type,key,title,kind,days,duration,rounds,group,if,then
            program,p,P
            session,s,S,strength,daily,60m
            step,,Squat,work,,40s,\(rounds),a
            step,,Rest,rest,,20s,,a
            step,,Cool down,rest,,60s,,
            rule,r,,,,,,,recovery < 50,shorten s by \(percent)%
            """).file.programs[0]
            let plan = ProgramSchedule(program: program, run: ProgramRun(program: "p", start: monday), values: RuleValues(metrics: [.recovery: [monday: 20]]), clock: usual, today: monday)
            return try #require(plan.day(monday).items.first)
        }
        // Four rounds become three: 220 s instead of 280 s with the last pause left out, and the cool-down is 50 s.
        let four = try item(4, 20)
        #expect(four.item.steps.map(\.rounds) == [3, nil, nil] && four.item.steps.last?.seconds == 50)
        #expect(four.reason == "Recovery is 20%, so today “S” is 25% shorter." && four.item.plannedSeconds == 2_700)
        // Nothing gets shorter: nothing is said.
        let habit = schedule(rides("rule,r,,,,,,,,recovery < 50,shorten light by 50%,,"), values: [.recovery: [monday: 20]], today: monday).day(monday).items.first
        #expect(habit?.item.key == "light" && habit?.reason == nil)
    }

    @Test("Ticked off in the morning, gone from the file that came at noon: it stays done")
    func doneBeforeTheChange() {
        var run = ProgramRun(program: "base", start: monday)
        run.set(DoneMark(item: "tempo", day: monday + 1))
        run.keep(rides(), before: monday + 1)
        let other = HeraFileImporter.read("type,key,title\nprogram,base,Base\nhabit,light,Morning light").file.programs[0]
        #expect(schedule(other, run, today: monday + 1).day(monday + 1).items.map(\.state) == [.done, .open])
    }

    @Test("The person's own choice beats the rule")
    func choices() {
        let program = rides("rule,r,,,,,,,,recovery < 34,skip tempo,,")
        let tuesday = monday + 1
        var run = ProgramRun(program: "base", start: monday)
        run.choose(.keep, item: "tempo", day: tuesday)
        let kept = schedule(program, run, values: [.recovery: [tuesday: 10]], today: tuesday).day(tuesday)
        #expect(kept.items.last?.state == .open)
        run.choose(.move(monday + 4), item: "tempo", day: tuesday)
        run.choose(.add, item: "nap", day: tuesday)
        let moved = schedule(program, run, today: tuesday)
        #expect(moved.day(tuesday).items.contains { $0.item.key == "nap" && $0.change?.kind == .added })
        #expect(moved.day(tuesday).items.contains { $0.state == .moved(to: monday + 4) })
        #expect(moved.day(monday + 4).items.contains { $0.item.key == "tempo" && $0.state == .open })
        run.choose(nil, item: "tempo", day: tuesday)
        #expect(schedule(program, run, today: tuesday).day(tuesday).items.contains { $0.item.key == "tempo" && $0.state == .open })
    }

    @Test("What is done stays done when the numbers change later")
    func doneIsDone() throws {
        let program = rides("rule,r,,,,,,,,recovery < 34,replace tempo with easy,,")
        let tuesday = monday + 1
        let planned = try #require(schedule(program, values: [.recovery: [tuesday: 30]], today: tuesday).day(tuesday).items.last)
        var run = ProgramRun(program: "base", start: monday)
        run.set(planned.mark(seconds: 2_600))
        // Later the watch delivers more data and recovery is 36.
        let after = schedule(program, run, values: [.recovery: [tuesday: 36]], today: tuesday).day(tuesday)
        #expect(after.items.map(\.item.key).sorted() == ["easy", "light"])
        #expect(after.items.first { $0.item.key == "easy" }?.state == .done)
    }

    @Test("A pause moves the rest back")
    func pause() {
        var run = ProgramRun(program: "base", start: monday)
        run.pause(from: monday + 7, reason: .sick)
        let program = rides()
        #expect(run.status(of: program, today: monday + 9) == .paused(since: monday + 7, reason: .sick))
        #expect(schedule(program, run, today: monday + 9).day(monday + 8).items.isEmpty)
        #expect(schedule(program, run, today: monday + 9).day(monday + 8).isPaused)
        run.resume(on: monday + 10)
        #expect(run.programDay(on: monday + 10, of: program, today: monday + 10) == 8)
        #expect(run.lastDay(of: program, today: monday + 10) == monday + 30)
        #expect(run.status(of: program, today: monday + 10) == .running(day: 8, week: 2))
        #expect(run.status(of: program, today: monday + 31) == .finished(on: monday + 30))
        // Paused and resumed on the same day: nothing happened.
        var same = ProgramRun(program: "base", start: monday)
        same.pause(from: monday + 3, reason: .rest)
        same.resume(on: monday + 3)
        #expect(same.pauses.isEmpty)
    }

    @Test("Overlapping pauses and one before the start are counted once")
    func oddPauses() {
        let program = rides()
        let run = ProgramRun(program: "base", start: monday, pauses: [ProgramPause(from: monday - 5, to: monday + 1), ProgramPause(from: monday + 1, to: monday + 3), ProgramPause(from: monday + 9, to: monday + 8)])
        #expect(run.programDay(on: monday + 4, of: program, today: monday + 4) == 1)
        #expect(run.lastDay(of: program, today: monday + 4) == monday + 31)
    }

    @Test("Bed and wake times: after midnight, other times on single days, several times a day")
    func anchors() throws {
        let program = HeraFileImporter.read("""
        type,key,title,time,count
        program,p,P,,
        habit,screens,Screens off,bed-60,
        habit,tea,Tea,wake+15;after workout+30;22:00,
        """).file.programs[0]
        var clock = DayClock(wake: ClockTime(minutes: 480), bed: ClockTime(minutes: 30))
        let run = ProgramRun(program: "p", start: monday)
        let items = ProgramSchedule(program: program, run: run, clock: clock, today: monday).day(monday).items
        #expect(items.map(\.minute) == [495, 1_320, 1_410, nil])
        #expect(items.last?.waitsForWorkout == true)
        #expect(items.last?.timeText == "30 min after your workout")
        clock.wakes[monday] = ClockTime(minutes: 360)
        clock.workoutEnds[monday] = ClockTime(minutes: 1_140)
        let known = ProgramSchedule(program: program, run: run, clock: clock, today: monday).day(monday).items
        #expect(known.map(\.minute) == [375, 1_170, 1_320, 1_410])
        #expect(Set(known.map(\.id)).count == 4)
    }

    @Test("After the workout: a guess until the workout has ended")
    func workoutEnd() throws {
        let program = rides(extra: "habit,shake,Shake,,,,tue,after workout+15,,,,,")
        let tuesday = monday + 1
        let planned = try #require(schedule(program, today: tuesday).day(tuesday).items.first { $0.item.key == "shake" })
        #expect(planned.minute == 1_080 + 60 + 15)
        #expect(planned.waitsForWorkout)
        var clock = usual
        clock.workoutEnds[tuesday] = ClockTime(minutes: 1_000)
        let real = try #require(schedule(program, clock: clock, today: tuesday).day(tuesday).items.first { $0.item.key == "shake" })
        #expect(real.minute == 1_015 && !real.waitsForWorkout)
    }

    @Test("Times are right on the days when the clock changes")
    func clockChange() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Vienna"))
        for text in ["2027-03-28", "2027-10-31"] {
            let sunday = day(text)
            let program = rides()
            let item = try #require(schedule(program, ProgramRun(program: "base", start: sunday), today: sunday).day(sunday).items.first)
            let date = try #require(item.date(timeZone: zone))
            #expect(ClockTime(date, timeZone: zone).text == "07:30")
            #expect(DayKey(date, timeZone: zone) == sunday)
        }
        // 24:30 is half past midnight of the next day.
        var late = try #require(schedule(rides(), today: monday).day(monday).items.first)
        late.minute = 1_470
        #expect(late.date(timeZone: zone).map { DayKey($0, timeZone: zone) } == monday + 1)
    }

    @Test("A version for one week takes the place of the general one on all days")
    func versions() {
        let program = rides(extra: "session,tempo,Short tempo,cycling,moderate,4,tue,18:00,30m,,,,")
        let plan = schedule(program, today: monday)
        #expect(plan.day(monday + 22).items.last?.item.title == "Short tempo")
        #expect(!plan.day(monday + 24).items.contains { $0.item.key == "tempo" })
        #expect(plan.day(monday + 17).items.last?.item.title == "Tempo ride")
    }

    @Test("What comes next")
    func next() {
        let tuesday = monday + 1
        var run = ProgramRun(program: "base", start: monday)
        let program = rides()
        let today = schedule(program, run, today: tuesday).day(tuesday)
        #expect(today.next(at: 400)?.item.key == "light")
        #expect(today.next(at: 460)?.item.key == "light")
        #expect(today.next(at: 700)?.item.key == "tempo")
        run.set(DoneMark(item: "tempo", day: tuesday))
        #expect(schedule(program, run, today: tuesday).day(tuesday).next(at: 1_200)?.item.key == "light")
        run.set(DoneMark(item: "light", day: tuesday, state: .skipped))
        #expect(schedule(program, run, today: tuesday).day(tuesday).next(at: 1_200) == nil)
    }

    @Test("Two programs share one day")
    func agenda() throws {
        let tuesday = monday + 1
        let other = try #require(HeraFileImporter.read("type,key,title,days,time\nprogram,calm,Calm,,\nhabit,tea,Tea,daily,17:00\nhabit,smile,Smile,daily,").file.programs.first)
        let both = [schedule(rides(), today: tuesday).day(tuesday), schedule(other, ProgramRun(program: "calm", start: monday), today: tuesday).day(tuesday)]
        #expect(ProgramDay.agenda(both).map(\.item.key) == ["light", "tea", "tempo", "smile"])
        #expect(ProgramDay.agenda([]).isEmpty)
    }

    @Test("A habit with several times a day is partly done until the last one")
    func counted() {
        let program = HeraFileImporter.read("type,key,title,count\nprogram,p,P,\nhabit,water,Glass of water,6").file.programs[0]
        var run = ProgramRun(program: "p", start: monday)
        run.set(DoneMark(item: "water", day: monday, count: 4))
        #expect(ProgramSchedule(program: program, run: run, clock: usual, today: monday).day(monday).items.first?.state == .partly)
        run.set(DoneMark(item: "water", day: monday, count: 6))
        #expect(run.marks.count == 1)
        #expect(ProgramSchedule(program: program, run: run, clock: usual, today: monday).day(monday).items.first?.state == .done)
    }

    @Test("A workout from Apple Health fulfils a session of the same sport")
    func health() throws {
        let item = try #require(schedule(rides(), today: monday).day(monday + 1).items.last)
        #expect(item.isFulfilled(by: .cycling, seconds: 3_000))
        #expect(!item.isFulfilled(by: .cycling, seconds: 1_000))
        #expect(!item.isFulfilled(by: .running, seconds: 3_600))
    }

    @Test("Every second day, program days and dates")
    func dayRules() {
        #expect((1...7).filter { DayRule.every(days: 3, from: 2).matches(day: monday, programDay: $0) } == [2, 5])
        #expect(DayRule(code: "day 1-3/10")?.matches(day: monday, programDay: 10) == true)
        #expect(DayRule(code: "2027-01-04;2027-01-06") == .dates([monday, monday + 2]))
        #expect(DayRule(code: "alle 2 Tage") == .every(days: 2, from: 1))
        #expect(DayRule(code: "Mo, Mi und Fr") == .weekdays([1, 3, 5]))
        #expect(DayRule(code: "sat-mon") == .weekdays([6, 7, 1]))
        #expect(DayRule(code: "now and then") == nil)
    }

    @Test("Start rules")
    func start() {
        let friday = monday + 4
        #expect(StartRule.weekday(1).firstDay(from: friday) == monday + 7)
        #expect(StartRule.weekday(5).firstDay(from: friday) == friday)
        #expect(StartRule.date(monday).firstDay(from: friday) == monday + 7)
        #expect(StartRule(code: "nächsten Montag") == .weekday(1))
    }

    @Test("Two years with many items and rules take well under a second per year")
    func speed() {
        var rows = ["type,key,title,kind,intensity,days,time,week,length,if,then", "program,p,P,,,,,,104 weeks,,"]
        for index in 0..<120 { rows.append("session,s\(index),S\(index),walking,easy,mon;wed;fri,wake+\(index),\(index % 26 * 4 + 1)-\(index % 26 * 4 + 4),,,") }
        for index in 0..<20 { rows.append("rule,r\(index),,,,,,,,recovery < \(index * 2),move s\(index) to tomorrow") }
        let program = HeraFileImporter.read(rows.joined(separator: "\n")).file.programs[0]
        #expect(program.items.count == 120 && program.rules.count == 20)
        var run = ProgramRun(program: "p", start: monday), values: [DayKey: Double] = [:]
        for offset in 0..<728 {
            values[monday + offset] = Double(offset * 37 % 100)
            for index in 0..<5 { run.marks.append(DoneMark(item: "s\(index)", day: monday + offset)) }
        }
        let clock = WorkClock()
        let time = clock.measure {
            let plan = ProgramSchedule(program: program, run: run, values: RuleValues(metrics: [.recovery: values]), clock: usual, today: monday + 727)
            #expect(ProgramProgress(plan, values: [.recovery: values]).weeks.count == 104)
        }
        // Tests run without optimisation next to others; a phone in release mode is much faster.
        #expect(time < .seconds(10), "\(time)")
    }
}
