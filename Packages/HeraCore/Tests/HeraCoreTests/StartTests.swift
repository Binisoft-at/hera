import Foundation
import Testing
@testable import HeraCore
import HeraBase
import HeraGuide
import HeraJournal
import HeraLabs
import HeraPrograms

@Suite("George's training log")
struct StrengthFileTests {
    static let zone = TimeZone(identifier: "Europe/Vienna")!
    static let header = "date,session,program,type,duration_min,status,exercise,set,set_type,done,reps,weight,unit,duration,distance,rpe,target_reps,target_weight,started_at,effort,kcal,notes,part,phase,outcome,rir,stage_week"
    static let log = """
    \(header)
    2026-03-02,"Push, heavy",Base,gym,62,completed,Bankdrücken,1,warmup,yes,10,40,kg,,,,,,2026-03-02T18:05,7,410,,,,done,,
    2026-03-02,"Push, heavy",Base,gym,62,completed,Bankdrücken,2,working,yes,8,"82,5",kg,,,8,,,2026-03-02T18:05,7,410,,,,done,2,
    2026-03-02,"Push, heavy",Base,gym,62,completed,Seitheben,1,working,no,12,10,kg,,,,,,2026-03-02T18:05,7,410,,,,skipped,,
    2026-03-02,"Push, heavy",Base,gym,62,completed,Treadmill,1,working,yes,,,kg,600,,,,,2026-03-02T18:05,7,410,,cardio,steady,done,,
    2026-03-04,Legs,Base,gym,,partial,Back Squat,1,working,yes,5,225,lb,,,,,,,,,,,,done,1,
    2026-03-04,Legs,Base,gym,,partial,Mystery machine,1,working,yes,5,20,kg,,,,,,,,,,,,done,1,
    2026-03-05,Tennis,,tennis,90,completed,,,,,,,,,,,,,2026-03-05T10:00,6,700,,,,,,
    soon,Legs,Base,gym,,partial,Back Squat,1,working,yes,5,100,kg,,,,,,,,,,,,done,1,
    """

    @Test("Reads sessions, sets, muscles and units, and says what it left out")
    func reads() throws {
        #expect(StrengthFile.matches(Self.log))
        let reading = StrengthFile.read(Self.log, timeZone: Self.zone)
        #expect(reading.sessions.map(\.title) == ["Push, heavy", "Legs"])
        let push = try #require(reading.sessions.first), legs = try #require(reading.sessions.last)
        #expect(push.sets.count == 2 && push.sets[0].kind == .warmup && push.sets[1].weightKg == 82.5 && push.sets[1].rir == 2 && push.sets[1].rpe == 8)
        #expect(push.start == ClockTime(minutes: 18 * 60 + 5).date(on: DayKey(year: 2026, month: 3, day: 2), timeZone: Self.zone))
        #expect(push.end.timeIntervalSince(push.start) == 62 * 60 && push.effort == 7)
        #expect(push.sets[1].muscles.first == MuscleShare(.chest, 1))
        #expect(legs.sets[0].weightKg == 102.06 && DayKey(legs.start, timeZone: Self.zone) == DayKey(year: 2026, month: 3, day: 4))
        #expect(reading.otherActivities == 1 && reading.leftOutSets == 1 && reading.unknownExercises == ["Mystery machine"])
        #expect(reading.unreadableLines == [9])
    }

    @Test("The same file gives the same ids")
    func stable() {
        let first = StrengthFile.read(Self.log, timeZone: Self.zone), second = StrengthFile.read(Self.log, timeZone: Self.zone)
        #expect(first == second && Set(first.sessions.map(\.id)).count == 2)
    }

    @Test("What Hera writes, Hera reads again")
    func roundTrip() {
        let first = StrengthFile.read(Self.log, timeZone: Self.zone).sessions
        let again = StrengthFile.read(StrengthFile.write(first, timeZone: Self.zone), timeZone: Self.zone).sessions
        #expect(again.map(\.sets) == first.map(\.sets) && again.map(\.title) == first.map(\.title))
        #expect(again.map(\.start) == first.map(\.start) && again.map(\.end) == first.map(\.end) && again.map(\.effort) == first.map(\.effort))
    }

    @Test("Other tables are not a training log")
    func others() {
        #expect(!StrengthFile.matches("type,key,title,text\nprogram,a,A,B"))
        #expect(!StrengthFile.matches("date,marker,value,unit\n2026-01-01,LDL,100,mg/dl"))
        #expect(!StrengthFile.matches(""))
        #expect(!StrengthFile.matches("\n\n# only a comment"))
        #expect(StrengthFile.read("").sessions.isEmpty)
    }

    @Test("Exercise names in both languages", arguments: [
        ("Barbell Bench Press - Medium Grip", MuscleGroup.chest), ("Schrägbankdrücken", .chest), ("Romanian Deadlift", .hamstrings), ("Kreuzheben", .lowerBack),
        ("Pull-Ups", .lats), ("Seated Cable Rows", .upperBack), ("Langhantelrudern", .upperBack), ("Lying Leg Curls", .hamstrings), ("Hammer Curls", .biceps),
        ("Leg Press", .quads), ("Kniebeugen", .quads), ("Barbell Hip Thrust", .glutes), ("Wadenheben", .calves), ("Triceps Pushdown", .triceps), ("Dips", .triceps),
        ("Schulterdrücken", .shoulders), ("Side Lateral Raise", .shoulders), ("Face Pull", .upperBack), ("Plank", .abs), ("Russian Twist", .obliques),
    ])
    func muscles(_ name: String, _ muscle: MuscleGroup) {
        #expect(MuscleWords.muscles(of: name).first?.muscle == muscle, "\(name)")
    }

    @Test("A word inside another word doesn't count")
    func noAccidents() {
        #expect(MuscleWords.muscles(of: "Throwdown").isEmpty)
        #expect(MuscleWords.isLight("Hip Flexor Stretch") && !MuscleWords.isLight("Back Squat"))
    }
}

@Suite("What a file brings, before anything is saved")
struct ImportReviewTests {
    static let today = DayKey(year: 2026, month: 6, day: 15)

    static func context(known: HeraFile = HeraFile(), answers: [JournalAnswer] = [], notes: [DayKey: String] = [:], modes: [DayKey: DayModeChoice] = [:], reports: [LabReport] = [], strength: [StrengthSession] = []) -> ImportContext {
        ImportContext(known: known, factors: FactorBook(), answers: answers, notes: notes, modes: modes,
                      parser: LabReportParser(person: LabPerson(DemoHealth.profile), today: today), reports: reports, strength: strength,
                      timeZone: StrengthFileTests.zone)
    }

    static let file = """
    # Hera file v1
    type,key,title,text,kind,metric,value,date,time,factor
    factor,green-tea,Green tea,,toggle,,,,,
    measurement,,,,,weight,81.4,2026-06-01,07:30,
    journal,,,,,,2,2026-06-01,,alcohol
    journal,,,,,,yes,2026-06-01,,green-tea
    journal,,,,,,yes,2026-06-01,,moon-phase
    journal,,,Slept by the lake.,,,,2026-06-02,,
    """

    @Test("New things are chosen, unknown questions are named")
    func newFile() throws {
        let review = ImportReview.read(Self.file, context: Self.context())
        #expect(review.kinds == [.factor, .measurement, .journal], "\(review.problems.map(\.text))")
        #expect(review.count(.new) == 5 && review.chosenCount == 5)
        #expect(review.remarks.count == 1 && review.remarks[0].contains("moon-phase"))
        let chosen = review.chosenFile
        #expect(chosen.journal.count == 3 && chosen.measurements.count == 1 && chosen.factors.count == 1)
    }

    @Test("The second time everything is already there")
    func again() throws {
        let first = ImportReview.read(Self.file, context: Self.context()).chosenFile
        let now = Date(timeIntervalSince1970: 1_780_000_000), day = DayKey(year: 2026, month: 6, day: 1)
        let green = try #require(first.factors.first).journalFactor
        var known = HeraFile()
        known.factors = first.factors
        known.measurements = first.measurements
        var context = Self.context(known: known, answers: [JournalAnswer(day: day, factorID: "alcohol", value: .amount(2), source: .imported, changedAt: now),
                                                           JournalAnswer(day: day, factorID: green.id, value: .yes, source: .imported, changedAt: now)],
                                   notes: [day + 1: "Slept by the lake. Good."])
        context.factors = FactorBook(custom: [green])
        let review = ImportReview.read(Self.file, context: context)
        #expect(review.count(.same) == 5 && review.chosenCount == 0, "\(review.items.map { "\($0.title) \($0.change)" })")
    }

    @Test("A changed value is a change, and single things can be left out")
    func choosing() throws {
        var known = HeraFile()
        known.measurements = [MeasurementEntry(metric: .weight, day: DayKey(year: 2026, month: 6, day: 1), value: 80)]
        var review = ImportReview.read(Self.file, context: Self.context(known: known))
        let weight = try #require(review.items(.measurement).first)
        #expect(weight.change == .changed && weight.isChosen)
        review.choose(weight.id, false)
        #expect(review.chosenFile.measurements.isEmpty)
        review.chooseAll(.journal, false)
        #expect(review.chosenFile.journal.isEmpty && review.chosenCount == 1)
    }

    @Test("Lab tables, with and without the word lab")
    func labs() throws {
        let table = "date,marker,value,unit\n2026-05-04,LDL,101,mg/dl\n2026-05-04,HDL,52,mg/dl"
        let review = ImportReview.read(table, context: Self.context())
        #expect(review.kinds == [.lab] && review.count(.new) == 2, "\(review.remarks)")
        let reports = try #require(review.chosenLabs).apply(to: [])
        #expect(reports.count == 1 && reports[0].results.count == 2)
        let again = ImportReview.read(table, context: Self.context(reports: reports))
        #expect(again.count(.same) == 2 && again.chosenLabs == nil)
        let changed = ImportReview.read(table.replacingOccurrences(of: "101", with: "99"), context: Self.context(reports: reports))
        #expect(changed.count(.changed) == 1)
        let replaced = try #require(changed.chosenLabs).apply(to: reports)
        #expect(replaced.count == 1 && replaced[0].results.contains { $0.printedValue == "99" } && replaced[0].results.count == 2)
    }

    @Test("Gym sessions, also when another file brought them")
    func strength() throws {
        let review = ImportReview.read(StrengthFileTests.log, context: Self.context())
        #expect(review.kinds == [.strength] && review.chosenStrength.count == 2 && review.chosenFile.isEmpty)
        #expect(review.remarks.count == 4)
        var other = review.chosenStrength[0]
        other.id = UUID()
        let again = ImportReview.read(StrengthFileTests.log, context: Self.context(strength: [other, review.chosenStrength[1]]))
        #expect(again.count(.same) == 2)
    }

    @Test("Nonsense finds nothing and says so")
    func nonsense() {
        let review = ImportReview.read("Hello, how are you?", context: Self.context())
        #expect(review.isEmpty && !review.problems.isEmpty && !review.looksLikeReport)
        #expect(ImportReview.read("LDL-Cholesterin 101 mg/dl 0 - 130\nHDL-Cholesterin 52 mg/dl > 40\nTriglyceride 90 mg/dl < 150", context: Self.context()).looksLikeReport)
    }

    @Test("The example of every prompt imports without a problem", arguments: HeraPrompt.allCases)
    func examples(_ prompt: HeraPrompt) {
        for german in [true, false] {
            let review = ImportReview.read(prompt.exampleFile(german: german), context: Self.context())
            #expect(!review.isEmpty && review.problems.filter { $0.severity == .error }.isEmpty, "\(prompt) \(german)")
        }
    }

    @Test("The journal in a file and back")
    func journal() {
        let day = Self.today, now = Date(timeIntervalSince1970: 1_780_000_000)
        let answers = [JournalAnswer(day: day, factorID: "alcohol", value: .amount(1), changedAt: now), JournalAnswer(day: day, factorID: "steps", value: .yes, source: .automatic, changedAt: now),
                       JournalAnswer(day: day, factorID: "alcohol", value: .amount(2), source: .imported, changedAt: now.addingTimeInterval(60))]
        let entries = JournalFile.entries(answers, notes: [day - 1: "Rain", day: ""])
        #expect(entries == [PlanJournalEntry(day: day - 1, text: "Rain"), PlanJournalEntry(day: day, factor: "alcohol", answer: .number(1))])
    }

    @Test("Own questions, goals and kinds of day are the same after a way through a file")
    func ownThings() throws {
        let day = Self.today, now = Date(timeIntervalSince1970: 1_780_000_000)
        let factors = [FactorPlan(key: "last-tea", title: "Last tea", kind: .time), FactorPlan(key: "tea", title: "Tea", kind: .number, unit: "cups", high: 12),
                       FactorPlan(key: "calm", title: "Calm", kind: .scale, low: 1, high: 7, isNight: true)].map(\.journalFactor)
        #expect(factors[0].answer == .time && FactorPlan(factors[1]).journalFactor == factors[1])
        let answers = [JournalAnswer(day: day, factorID: factors[0].id, value: .time(ClockTime(minutes: 870)), changedAt: now)]
        var known = HeraFile()
        known.factors = factors.map { FactorPlan($0) }
        // The start value of a goal comes from Apple Health and is never stored.
        known.goals = [GoalPlan(key: "w", metric: .weight, goal: ValueGoal(.atMost, 78), by: day + 90)]
        var file = known
        file.goals[0].from = 82.4
        file.journal = JournalFile.entries(answers, modes: [day: DayModeChoice(.travel), day - 1: DayModeChoice(.sick)])
        #expect(file.journal.count == 3)
        var context = Self.context(known: known, answers: answers, modes: [day: DayModeChoice(.travel)])
        context.factors = FactorBook(custom: factors)
        let review = ImportReview.read(file.csv(), context: context)
        #expect(review.problems.isEmpty, "\(review.problems.map(\.text))")
        #expect(review.count(.same) == 6 && review.count(.new) == 1, "\(review.items.map { "\($0.title) \($0.change)" })")
        let chosen = review.chosenFile
        #expect(chosen.journal.compactMap(\.dayMode) == [DayModeChoice(.sick)] && chosen.journal.count == 1)
        #expect(ImportReview.read(file.csv(), context: Self.context()).chosenFile.goals.first?.from == nil)
    }

    @Test("A file that asks a question in another way brings answers of that kind")
    func otherKind() throws {
        let day = Self.today, old = FactorPlan(key: "walk", title: "Walk", kind: .toggle)
        var known = HeraFile()
        known.factors = [old]
        var context = Self.context(known: known, answers: [JournalAnswer(day: day, factorID: old.journalFactor.id, value: .yes, changedAt: Date(timeIntervalSince1970: 1_780_000_000))])
        context.factors = FactorBook(custom: [old.journalFactor])
        var file = HeraFile()
        file.factors = [FactorPlan(key: "walk", title: "Walk", kind: .number, unit: "km", low: 1, high: 20)]
        file.journal = [PlanJournalEntry(day: day, factor: "walk", answer: .number(5))]
        let review = ImportReview.read(file.csv(), context: context)
        #expect(review.count(.changed) == 2, "\(review.items.map { "\($0.title) \($0.change)" })")
        #expect(review.chosenFile.journal.map(\.answer) == [.number(5)])
    }
}

@Suite("Everything in one file")
struct FileContentsTests {
    @Test("Lab reports survive the way through a Hera file")
    func labs() throws {
        let reports = DemoWorld(now: Date(timeIntervalSince1970: 1_781_000_000), timeZone: StrengthFileTests.zone, count: 5).reports
        var file = HeraFile(goals: [GoalPlan(key: "a", metric: .steps, goal: ValueGoal(.atLeast, 8_000))])
        file.labs = HeraFile.labRows(reports)
        #expect(file.count(.lab) == reports.map(\.results.count).reduce(0, +) && file.count(.goal) == 1)
        #expect(file.only(.lab).goals.isEmpty && file.only(.goal).labs.isEmpty)
        let review = ImportReview.read(file.csv(), context: ImportReviewTests.context(reports: reports))
        #expect(review.count(.new) == 1 && review.count(.changed) == 0 && review.items(.lab).count == file.labs.count, "\(review.remarks)")
    }
}

@Suite("The guide's table of contents and search")
struct GuideIndexTests {
    @Test("Finds scores, metrics, words and pages", arguments: [
        ("Erholung", GuideFinds.Kind.scores), ("recovery", .scores), ("ruhepuls", .metrics), ("HRV", .metrics), ("zone 2", .basics), ("Oura", .basics), ("Ø", .basics), ("Abkürzungen", .basics), ("≈", .basics), ("nüchtern", .basics), ("blood test", .basics),
    ])
    func finds(_ query: String, _ kind: GuideFinds.Kind) {
        #expect(GuideIndex.finds(for: query).contains { $0.kind == kind }, "\(query)")
    }

    @Test("An app of ours is found by those who have it")
    func siblings() {
        func isFound() -> Bool { GuideIndex.finds(for: "George").contains { $0.kind == .basics } }
        #expect(SiblingApps.$forced.withValue([.george]) { isFound() } && !SiblingApps.$forced.withValue([]) { isFound() })
        SiblingApps.$forced.withValue([]) { #expect(GuideIndex.groups.allSatisfy { !$0.preview.isEmpty }) }
    }

    @Test("Nothing for an empty or senseless question")
    func nothing() {
        #expect(GuideIndex.finds(for: "  ").isEmpty && GuideIndex.finds(for: "xyzzyx").isEmpty)
    }

    @Test("Every line leads somewhere and every source is there once")
    func contents() {
        let rows = GuideIndex.scores + GuideIndex.groups + GuideIndex.basics + GuideIndex.more
        #expect(rows.contains { $0.topic == .signs })
        #expect(Set(rows.map(\.topic)).count == rows.count && rows.allSatisfy { !$0.title.isEmpty && !$0.preview.isEmpty })
        #expect(Set(GuideIndex.sources.map(\.address)).count == GuideIndex.sources.count && GuideIndex.sources.count > 50)
    }
}

@Suite("What another AI may know")
struct PersonFactTests {
    @Test("Only known things, the wish first")
    func facts() {
        let today = ImportReviewTests.today
        let hours = Dictionary(uniqueKeysWithValues: (1...20).map { (today - $0, 420.0) })
        let facts = PersonFact.known(profile: Profile(), series: [.timeAsleep: MetricSeries(hours)], goals: ["Zehn Kilometer"], today: today)
        #expect(facts.map(\.id) == [MetricID.timeAsleep.rawValue, "goals"])
        let lines = HeraPrompt.aboutMe(wish: " Drei Tage \n pro Woche ", facts: facts)
        #expect(lines.count == 3 && lines[0].hasSuffix(": Drei Tage pro Woche"))
        #expect(HeraPrompt.aboutMe(wish: " \n", facts: []).isEmpty)
    }
}

@Suite("The other Binisoft apps")
struct AppsBoardTests {
    static let now = Date(timeIntervalSince1970: 1_781_000_000)

    @Test("Connected, quiet and never seen")
    func rows() throws {
        let problem = ExchangeScan.Problem(app: "Nina", file: "2026-06-01.json", reason: "Broken"), strange = ExchangeScan.Problem(app: "Otto", file: "source.json", reason: "Broken")
        let board = AppsBoard(sources: ["nina": Self.now.addingTimeInterval(-3_600), "theo": Self.now.addingTimeInterval(-30 * 86_400), "thalia": Self.now.addingTimeInterval(-90 * 86_400)],
                              problems: [problem, strange], now: Self.now)
        #expect(board.rows.map(\.app) == SiblingApp.allCases && board.connectedCount == 3 && board.problemCount == 2)
        func row(_ app: SiblingApp) throws -> AppsBoard.Row { try #require(board.rows.first { $0.app == app }) }
        #expect(try row(.nina).status == .active && row(.nina).problems == [problem])
        #expect(try row(.theo).status == .quiet && row(.thalia).status == .active && row(.george).status == .neverSeen)
        #expect(problem.place.contains("2026") && strange.place != "source.json")
        let report = board.report(version: "1.0 (1)", lastScan: Self.now, hasFolder: true)
        #expect(report.contains("George: never seen") && report.contains("Nina/2026-06-01.json: Broken") && report.contains("Problems: 2"))
    }

    @Test("Every app has its page in the guide and addresses are valid")
    func guide() {
        #expect(Set(SetupGuide.allApps.map(\.id)) == Set(SiblingApp.allCases.map(\.rawValue)))
        SiblingApps.$forced.withValue([.nina]) { #expect(SetupGuide.apps.map(\.id) == ["nina"]) }
        SiblingApps.$forced.withValue([]) { #expect(SetupGuide.apps.isEmpty && GuideIndex.finds(for: "Power-Hour").isEmpty) }
        #expect(SiblingApp.nina.url?.scheme == "nina" && SiblingApp.george.url == nil)
    }
}
