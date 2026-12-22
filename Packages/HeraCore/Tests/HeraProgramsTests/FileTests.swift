import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraPrograms

/// Builds files at random that use every field, so the round trip can't forget one.
private struct RandomFile {
    var dice: Dice
    init(_ seed: UInt64) { dice = Dice(state: seed) }

    mutating func pick<T>(_ list: [T]) -> T { list[Int.random(in: 0..<list.count, using: &dice)] }
    mutating func maybe<T>(_ make: (inout RandomFile) -> T) -> T? { Bool.random(using: &dice) ? make(&self) : nil }
    mutating func text() -> String { pick(["", "Plain", "With, comma", "Say \"hi\"", "Two\nlines", "Größe; ß | é", "= 1", "a, \"b\", c", "Ends with quote\"", "'single'", "5"]) }
    mutating func title() -> String { pick(["Walk", "Größer, weiter", "The \"best\"", "7 minutes", "Slow; easy"]) }

    mutating func guide() -> GuideSettings {
        GuideSettings(say: pick(["", "Hello. [pause 3s] Go, now."]), voice: maybe { $0.pick([.female, .male, .system, .id("abcdefgh12345")]) }, style: maybe { $0.pick(VoiceStyle.allCases) },
                      sound: maybe { $0.pick(BackgroundSound.allCases) }, bell: maybe { $0.pick([BellRule(atStart: true), BellRule(atStart: true, atEnd: true, every: 90), BellRule()]) })
    }

    mutating func schedule(phases: [String]) -> ItemSchedule {
        ItemSchedule(weeks: maybe { $0.pick([WeekSet([1...1]), WeekSet([2...4, 6...6])]) } ?? nil, phase: maybe { $0.pick(phases) },
                     days: pick([.daily, .weekdays([1, 3]), .every(days: 3, from: 2), .every(days: 2, from: 1), .programDays([1...3, 5...5]), .dates([DayKey(number: 20_800), DayKey(number: 20_900)]), .onDemand]),
                     times: maybe { $0.pick([[.wake(30)], [.bed(-60), .clock(ClockTime(minutes: 5))], [.afterWorkout(0), .part(.evening)], [.wake(0), .afterWorkout(15)]]) } ?? [])
    }

    mutating func metricValue() -> (MetricID, Double) {
        pick([(.steps, 8_000), (.weight, 82.4), (.bedtime, -75), (.bedtime, 30), (.timeAsleep, 450), (.sleepBank, -5.5), (.recovery, 34), (.napMinutes, 0.5), (.napMinutes, 0), (.netEnergy, -300), (.mood, 1.25)])
    }

    mutating func goal(_ value: Double) -> ValueGoal { pick([ValueGoal(.atLeast, value), ValueGoal(.below, value), ValueGoal(.equal, value), ValueGoal(.between, value, upper: value + 2)]) }

    mutating func step(_ index: Int) -> ProgramStep {
        let kind = pick(StepKind.allCases)
        return ProgramStep(key: pick(["s\(index + 1)", "own\(index)"]), kind: kind, title: title(), text: text(), seconds: [.timer, .rest].contains(kind) ? 45.5 : maybe { $0.pick([10, 90, 3_661]) },
                           count: kind == .count ? 12 : maybe { _ in 5 }, group: pick(["", "a", "b"]), rounds: maybe { _ in 3 }, breath: kind == .breathe ? BreathPattern(code: "2+1-0-6-0") : nil,
                           intensity: maybe { $0.pick([.easy, .zone(2), .hard]) }, metric: kind == .measure ? .weight : nil, options: kind == .question ? ["yes, a lot", "no"] : [],
                           guide: { var guide = GuideSettings(say: kind == .audio ? "Listen." : ""); guide.style = .calm; return guide }())
    }

    mutating func item(_ index: Int, kind: ItemKind, phases: [String]) -> ProgramItem {
        var item = ProgramItem(key: "item-\(index)", kind: kind, title: title(), text: kind == .card ? "Read" : text(), schedule: schedule(phases: phases), link: pick(["", "george", "https://example.com/a,b"]), note: text())
        if kind == .session || kind == .test {
            item.activity = maybe { $0.pick([.breathing, .activity(.running), .activity(.crossCountrySkiing), .cold]) }
            item.intensity = maybe { _ in .moderate }
            item.guide = guide()
            item.steps = (0..<Int.random(in: 0...5, using: &dice)).map { step($0) }
        }
        if [.session, .test, .habit].contains(kind) { item.seconds = maybe { $0.pick([600, 5_400]) } }
        if [.session, .habit, .supplement, .test].contains(kind) { item.isOptional = Bool.random(using: &dice) }
        if kind == .supplement { item.amount = pick(["", "300 mg", "1, maybe 2"]) }
        if kind == .habit { item.count = maybe { _ in 4 } }
        if kind == .test, Bool.random(using: &dice) {
            let (metric, value) = metricValue()
            item.metric = metric
            item.goal = maybe { $0.goal(value) }
        }
        return item
    }

    mutating func program(_ index: Int) -> Program {
        let phases = ["base", "peak"]
        let items = (0..<8).map { item($0, kind: ItemKind.allCases[$0 % 6], phases: phases) }
        let (metric, value) = metricValue()
        let guide = guide()
        return Program(key: "program-\(index)", title: title(), summary: text(), goal: text(), author: text(), days: maybe { $0.pick([1, 14, 56]) }, start: pick([.today, .tomorrow, .weekday(3), .date(DayKey(number: 21_000))]),
                       language: pick(["", "de", "en"]), guide: GuideSettings(voice: guide.voice, style: guide.style, sound: guide.sound), link: pick(["", "maria"]), note: text(),
                       phases: [ProgramPhase(key: "base", title: "Base", text: text(), weeks: WeekSet(code: "1-4")!), ProgramPhase(key: "peak", title: "Peak", weeks: WeekSet(code: "5-8")!)],
                       weeks: [ProgramWeek(weeks: WeekSet(code: "4")!, kind: pick(WeekKind.allCases), title: title(), text: text())], items: items,
                       targets: [ProgramTarget(key: "t", title: text(), text: text(), metric: metric, goal: goal(value), period: pick(TargetPeriod.allCases), daysPerWeek: maybe { _ in 5 }, weeks: maybe { _ in WeekSet(code: "2-3")! }, phase: maybe { _ in "peak" })],
                       rules: [ProgramRule(key: "r", text: text(), conditions: [.metric(metric, averageDays: pick([1, 7]), goal: goal(value)), .mode(.travel)],
                                           actions: [.replace(.hardSessions, with: "item-0"), .move(.item("item-0"), days: 2), .shorten(.workouts, by: 0.35), .shift(.everything, minutes: -30), .skip(.sessions), .add("item-2"), .note],
                                           schedule: ItemSchedule(weeks: maybe { _ in WeekSet(code: "1")! }, days: pick([.daily, .weekdays([6, 7])])))])
    }

    mutating func file() -> HeraFile {
        var single = item(0, kind: .session, phases: ["base"])
        single.schedule = ItemSchedule(days: .onDemand)
        let (metric, value) = metricValue()
        return HeraFile(programs: [program(0), program(1)], sessions: [single],
                        goals: [GoalPlan(key: "g", title: text(), text: text(), metric: metric, from: maybe { _ in value }, goal: goal(value), by: maybe { _ in DayKey(number: 21_100) }, program: maybe { _ in "program-0" })],
                        experiments: [ExperimentPlan(key: "e", question: title(), text: text(), factor: "lateMeal", change: pick([.include, .avoid, .atMost(1.5), .atLeast(2), .notAfter(ClockTime(minutes: 720))]), outcome: .hrv,
                                                     design: pick(ExperimentDesign.allCases), baselineDays: 14, testDays: 21, start: .tomorrow, program: maybe { _ in "program-1" })],
                        factors: [FactorPlan(key: "coffee", title: title(), text: text(), kind: .number, unit: "cups"), FactorPlan(key: "calm", title: "Calm", kind: .scale, low: 0, high: 10, isNight: true), FactorPlan(key: "tea", title: "Tea")],
                        measurements: [MeasurementEntry(metric: metric, day: DayKey(number: 20_000), time: maybe { _ in ClockTime(minutes: 432) }, value: value, note: text()), MeasurementEntry(metric: .vo2Max, day: DayKey(number: 20_001), value: 41.7)],
                        journal: [PlanJournalEntry(day: DayKey(number: 20_000), factor: "coffee", answer: pick([.yes, .no, .number(2.5), .word("a lot")]), text: text()), PlanJournalEntry(day: DayKey(number: 20_000), text: "A, note"), PlanJournalEntry(day: DayKey(number: 20_000), text: "Another")],
                        labs: [RawRow(type: "lab", cells: ["date": "2027-01-10", "marker": "LDL", "value": "95", "unit": "mg/dl", "ref_high": "116", "lab": "Lab, A"])],
                        unknown: [RawRow(type: "hologram", cells: ["key": "x", "title": "Later", "shape": "round"])])
    }
}

@Suite("Export, import plan and saving")
struct FileTests {
    @Test("Everything that is exported comes back exactly the same", arguments: 1...60)
    func roundTrip(_ seed: UInt64) {
        var random = RandomFile(seed)
        let file = random.file()
        for allColumns in [false, true] {
            let reading = HeraFileImporter.read(file.csv(allColumns: allColumns))
            for (a, b) in zip(reading.file.programs, file.programs) {
                for (x, y) in zip(a.items, b.items) where x != y { Issue.record("\(x)\n\(y)") }
                #expect(a.items.count == b.items.count)
                #expect(a.targets == b.targets)
                #expect(a.rules == b.rules)
            }
            #expect(reading.file == file)
            #expect(reading.errors.isEmpty, "\(reading.errors)")
        }
    }

    @Test("A file starts with its version and has no empty columns")
    func header() {
        let csv = HeraFile(goals: [GoalPlan(key: "w", metric: .weight, goal: ValueGoal(.atMost, 78))]).csv()
        #expect(csv == "# Hera file v1\ntype,key,metric,compare,value\ngoal,w,weight,<=,78\n")
        #expect(HeraFile().csv() == "# Hera file v1\ntype\n")
    }

    @Test("The same file twice changes nothing")
    func twice() throws {
        var random = RandomFile(99)
        let file = random.file()
        let first = HeraFilePlan(file, existing: HeraFile())
        #expect(first.plan.creates == 15 && first.hasChanges)
        let saved = first.merged()
        #expect(saved == file)
        let second = HeraFilePlan(HeraFileImporter.read(file.csv()).file, existing: saved)
        #expect(!second.hasChanges)
        #expect(second.summary == "Unchanged: 15")
        #expect(second.merged() == saved)
    }

    @Test("A changed program is replaced, everything else stays")
    func update() throws {
        let old = read("type,key,title,metric,value,compare", "program,p,P,,,", "habit,a,A,,,", "habit,b,B,,,", "goal,g,Lighter,weight,78,<=").file
        let new = read("type,key,title,metric,value,compare", "program,P,P two,,,", "habit,a,A,,,", "habit,c,C,,,", "goal,h,Sleep,timeAsleep,8h,>=").file
        let plan = HeraFilePlan(new, existing: old)
        #expect(plan.summary == "New: 1 goal · Updated: 1 program")
        #expect(german { plan.summary } == "Neu: 1 Ziel · Aktualisiert: 1 Programm")
        #expect(plan.removedItems(of: new.programs[0]).map(\.key) == ["b"])
        let merged = plan.merged()
        #expect(merged.programs.map(\.title) == ["P two"])
        #expect(merged.goals.map(\.key) == ["g", "h"])
        #expect(plan.entries(.goal).map(\.record.title) == ["Sleep"])
        #expect(HeraFilePlan(HeraFile(), existing: old).summary == "Nothing to import.")
    }

    @Test("Saved data comes back, with version")
    func archive() throws {
        var random = RandomFile(5)
        var run = ProgramRun(program: "program-0", start: DayKey(number: 20_700))
        run.pause(from: DayKey(number: 20_710), reason: .travel)
        run.set(DoneMark(item: "item-1", day: DayKey(number: 20_701), state: .partly, count: 2, value: 1.5, seconds: 60, answers: ["a": "b"], at: Date(timeIntervalSince1970: 1_788_000_000.25), insteadOf: "item-2"))
        run.choose(.move(DayKey(number: 20_705)), item: "item-3", day: DayKey(number: 20_703))
        run.keep(random.program(0), before: DayKey(number: 20_712))
        let store = PlanStore(content: random.file(), runs: [run])
        let reading = try PlanArchive.decode(PlanStore.self, from: PlanArchive.encode(store))
        #expect(reading.content == store)
        #expect(reading.version == 1 && !reading.isNewer)
        #expect(reading.lost.isEmpty, "\(reading.lost)")
        #expect(store.run(of: store.content.programs[0]) == run)
        #expect(throws: PlanArchive.Failure.notReadable) { try PlanArchive.decode(PlanStore.self, from: Data("[]".utf8)) }
    }

    @Test("Data of a newer app: what is known is read, what is lost is named")
    func newerArchive() throws {
        let json = """
        {"version":3,"content":{"runs":[],"wishes":["x"],"content":{"programs":[{"key":"p","title":"P","days":14,"mood":"blue","items":[
        {"key":"a","kind":"habit","title":"A","schedule":{"days":"daily","times":["wake+30","moonrise"]}},{"key":"b","kind":"dream","title":"B"},{"key":"c","kind":"habit","title":"C"}],
        "rules":[{"key":"r","conditions":["recovery < 34","aura > 3"],"actions":["skip a"]}]}]}}}
        """
        let reading = try PlanArchive.decode(PlanStore.self, from: Data(json.utf8))
        #expect(reading.isNewer)
        let program = try #require(reading.content.content.programs.first)
        #expect(program.items.map(\.key) == ["a", "c"])
        #expect(program.items.first?.schedule.times == [.wake(30)])
        // A rule that lost a condition would apply too often, so it is left out as a whole.
        #expect(program.rules.isEmpty)
        #expect(reading.lost == ["content.content.programs.0.items.0.schedule.times.1", "content.content.programs.0.items.1", "content.content.programs.0.mood",
                                 "content.content.programs.0.rules.0", "content.wishes"])
    }

    @Test("The repair message names line, mistake and correction")
    func repair() throws {
        let reading = read("type,key,title,days,if,then", "program,p,P,,,", "habit,h,Walk,someday,,", "rule,r,,,recovry < 34,skip x")
        let message = try #require(reading.repairMessage)
        #expect(message.contains("- Line 3 (habit h): “someday” in days could not be read. Write: daily, mon;wed;fri, every 2 days, day 1-7, on demand"))
        #expect(message.contains("- Line 4 (rule r): Hera doesn't know the metric “recovry”. Did you mean recovery?"))
        #expect(message.contains("complete corrected file"))
        let deutsch = try #require(german { reading.repairMessage })
        #expect(deutsch.contains("Zeile 3 (habit h): „someday“ in days war nicht lesbar."))
        #expect(read("type,key,title", "program,p,P", "habit,h,Walk").repairMessage == nil)
    }

    @Test("Every problem has words in both languages")
    func problemTexts() {
        for code in FileProblem.Code.allCases {
            let problem = FileProblem(.error, code, lines: [1, 2, 3, 4, 5, 6, 7], row: "x", column: "c", value: "v", hint: "h")
            #expect(!problem.text.isEmpty && german { problem.text } != problem.text)
            #expect(problem.fix.isEmpty == german { problem.fix }.isEmpty)
            #expect(problem.place == "Lines 1, 2, 3, 4, 5 and 2 more (x)")
        }
    }

    @Test("Twenty thousand rows are read and planned in a few seconds")
    func speed() {
        let rows = (0..<19_990).map { "measurement,steps,\(DayKey(number: 1_000 + $0).text),\(5_000 + $0 % 7_000)" }
        let text = "type,metric,date,value\n" + rows.joined(separator: "\n")
        let time = WorkClock().measure {
            let file = HeraFileImporter.read(text).file
            #expect(file.measurements.count == 19_990)
            #expect(!HeraFilePlan(file, existing: file).hasChanges)
        }
        #expect(time < .seconds(20), "\(time)")
    }
}
