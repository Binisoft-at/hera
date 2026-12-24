import Foundation
import HeraBase
import HeraBio
import HeraJournal
import HeraLabs
import HeraPrograms
import HeraReadiness

/// Everything a made-up person has in Hera: Apple Health, the other apps' day files, answers, lab reports and plans.
/// For screenshots, the tour's practice page and tests. Nothing in here comes from a real person.
public struct DemoWorld: Sendable {
    public static let days = 120

    /// The apps something of the made-up person comes from.
    public static let apps: Set<SiblingApp> = [.george, .nina, .maria, .theo, .finn]

    /// Made once per launch, for the current day. Whoever doesn't have an app doesn't read its name in the tour either.
    public static let shared = DemoWorld(now: Date(), timeZone: .current, apps: SiblingApps.known)

    public let health: DemoHealth
    public let files: [ExchangeDayFile]
    public let person: Person
    public let answers: [JournalAnswer]
    public let checkIns: [DayKey: CheckIn]
    public let modes: [DayKey: DayMode]
    public let reports: [LabReport]
    public let measurements: [MeasurementEntry]
    public let running: [(program: Program, run: ProgramRun)]
    public let goals: [GoalPlan]
    public let experiment: (plan: ExperimentPlan, start: DayKey)
    public let customFactor: JournalFactor
    let sisters: DemoSisters

    /// - Parameter apps: what this person has. Everything else comes from Apple Health, the journal and Hera herself.
    public init(now: Date, timeZone: TimeZone, count: Int = Self.days, apps: Set<SiblingApp> = Self.apps) {
        let today = DayKey(now, timeZone: timeZone), first = today - (count - 1)
        health = DemoHealth(count: count, now: now, timeZone: timeZone, hasEarlyStart: true, hasGeorge: apps.contains(.george))
        sisters = DemoSisters(health.days, today: today, now: now, apps: apps)
        var person = Person(profile: DemoHealth.profile, answers: Self.questionnaire(on: today - 40), startedOn: today - 75)
        person.name = "Alex"
        person.nutrition.water = 2_500
        self.person = person
        let green = JournalFactor.custom("green-tea", answer: .yesNo, slot: .daytime)
        customFactor = {
            var factor = green
            factor.title = LocalText("Green tea", "Grüner Tee")
            return factor
        }()

        // Answers follow the body a little, so the patterns page has something true to find.
        let sick = Set((12...16).map { today - $0 }), rest = Self.rest(health.days, without: sick)
        var answers: [JournalAnswer] = [], checkIns: [DayKey: CheckIn] = [:], modes: [DayKey: DayMode] = [:], files: [ExchangeDayFile] = []
        for day in DayKey.range(first, today) {
            var dice = DemoHealth.Dice(day.number &* 131 &+ 7)
            for _ in 0..<4 { _ = dice.next() }
            let isWeekend = day.weekday >= 5, at = min(now, day.start(in: timeZone).addingTimeInterval(20 * 3_600))
            func answer(_ id: String, _ value: JournalValue) { answers.append(JournalAnswer(day: day, factorID: id, value: value, changedAt: at)) }
            let isSick = sick.contains(day)
            if isSick { modes[day] = .sick }
            let energy = isSick ? 2 : Int(Stats.clamp(dice.around(3.7, 0.9).rounded(), 1, 5))
            checkIns[day] = CheckIn(energy: energy, body: isSick ? 2 : Int(Stats.clamp(dice.around(3.6, 0.9).rounded(), 1, 5)),
                                    mood: Int(Stats.clamp(dice.around(isWeekend ? 4.2 : 3.6, 0.7).rounded(), 1, 5)))
            var evening = Evening(day, isWeekend: isWeekend)
            // Today's questions are still open, apart from the check-in and a dinner that is over.
            guard day < today else {
                let meal = evening.lastMeal(isLate: false)
                if meal.date(on: day, timeZone: timeZone) <= now { answer("lastMeal", .time(meal)) }
                continue
            }
            let next = rest[day + 1] ?? 0
            let drinks = dice.next() < (isWeekend ? 0.55 : 0.2) - 0.5 * next && !isSick ? (dice.next() * 3).rounded(.up) : 0
            answer("alcohol", .amount(drinks))
            let isLate = dice.next() < 0.35 - 0.5 * next
            answer("lateMeal", isLate ? .yes : .no)
            // The last days belong to the running experiment, with one miss.
            answer("magnesium", day >= today - 5 ? (day == today - 3 ? .no : .yes) : dice.next() < 0.3 ? .yes : .no)
            answer("readInBed", dice.next() < 0.45 + 0.6 * next ? .yes : .no)
            answer("screenTime", dice.next() < 0.5 ? .yes : .no)
            answer("sauna", day.weekday == 7 && dice.next() < 0.7 ? .yes : .no)
            answer(green.id, dice.next() < 0.4 ? .yes : .no)
            answer("stressFelt", .scale(Int(Stats.clamp(dice.around(isWeekend ? 1.8 : 2.9, 0.9).rounded(), 1, 5))))
            for (id, value) in evening.answers(isLate: isLate, isSick: isSick) { answer(id, value) }
        }
        for day in DayKey.range(max(first, today - 60), today) {
            files += Self.files(day, now: now, timeZone: timeZone).filter { file in apps.contains { $0.rawValue == file.source } }
        }
        self.answers = answers
        self.checkIns = checkIns
        self.modes = modes
        self.files = files

        reports = Self.reports(today: today)
        var measured: [MeasurementEntry] = []
        for age in [90, 60, 32, 4] {
            // In half centimetres, as a tape is read.
            let waist: Double = ((84 - Double(90 - age) / 30) * 2).rounded() / 2
            measured.append(MeasurementEntry(metric: .waist, day: today - age, value: waist))
        }
        for age in [45, 24, 10, 3] {
            let upper: Double = 130 - Double(45 - age) / 9
            measured.append(MeasurementEntry(metric: .systolic, day: today - age, value: upper.rounded()))
            measured.append(MeasurementEntry(metric: .diastolic, day: today - age, value: 81))
        }
        measurements = measured
        running = Self.programs(today: today, now: now)
        goals = [
            GoalPlan(key: "demo-vo2", title: tr("VO₂max above 48", "VO₂max über 48"), metric: .vo2Max, from: 45.6, goal: ValueGoal(.atLeast, 48), by: today + 70),
            GoalPlan(key: "demo-sleep", title: tr("Asleep for 7 ½ hours", "7 ½ Stunden Schlaf"), metric: .timeAsleep, from: 412, goal: ValueGoal(.atLeast, 450), by: today + 30),
            GoalPlan(key: "demo-quiet", title: tr("15 quiet minutes a day", "15 ruhige Minuten am Tag"), metric: .mindfulMinutes, from: 8, goal: ValueGoal(.atLeast, 15), by: today + 45),
            GoalPlan(key: "demo-fibre", title: tr("35 g of fibre a day", "35 g Ballaststoffe am Tag"), metric: .fiber, from: 26, goal: ValueGoal(.atLeast, 35), by: today + 60),
        ]
        experiment = (ExperimentPlan(key: "demo-magnesium", question: tr("Do I sleep deeper with magnesium?", "Schlafe ich mit Magnesium tiefer?"),
                                     factor: "magnesium", outcome: .deepMinutes, baselineDays: 14, testDays: 14), today - 19)
    }

    /// What Alex writes down in the evening about people, nature and meaning. From its own dice, so the other days and answers stay as they are.
    private struct Evening {
        private var dice: DemoHealth.Dice
        private let isWeekend: Bool

        init(_ day: DayKey, isWeekend: Bool) {
            dice = DemoHealth.Dice(day.number &* 173 &+ 11)
            for _ in 0..<4 { _ = dice.next() }
            self.isWeekend = isWeekend
        }

        mutating func lastMeal(isLate: Bool) -> ClockTime {
            // To five minutes, as people say it. Late means less than three hours before going to bed.
            ClockTime(minutes: Int((dice.around(isLate ? 21 * 60 + 35 : 19 * 60 + 10, 14) / 5).rounded()) * 5)
        }

        mutating func answers(isLate: Bool, isSick: Bool) -> [(String, JournalValue)] {
            var result: [(String, JournalValue)] = [("lastMeal", .time(lastMeal(isLate: isLate)))]
            result.append(("worthwhile", .scale(Int(Stats.clamp(dice.around(isSick ? 2.6 : isWeekend ? 4.1 : 3.6, 0.8).rounded(), 1, 5)))))
            // Somebody in bed with a cold meets nobody and stays inside.
            for (id, usual, free) in [("gratitude", 0.25, 0.35), ("socialTime", 0.08, 0.3), ("familyTime", 0.05, 0.28), ("natureTime", 0.12, 0.4)] {
                let isDone = dice.next() < (isWeekend ? free : usual)
                result.append((id, isDone && (!isSick || id == "gratitude") ? .yes : .no))
            }
            return result
        }
    }

    /// How restful each night was compared with the two weeks around it, from its heart rate variability: above 0 = better. Slow ups
    /// and downs stay out, because the patterns page doesn't count them either.
    private static func rest(_ days: [HealthDay], without sick: Set<DayKey>) -> [DayKey: Double] {
        let nights = days.filter { !$0.hrv.isEmpty && !sick.contains($0.day) }.map { ($0.day, $0.hrv.map(\.milliseconds).reduce(0, +) / Double($0.hrv.count)) }
        guard nights.count > 1 else { return [:] }
        let changes = nights.map { day, value in
            let around = nights.filter { abs($0.0 - day) <= 7 }.map(\.1)
            return (day, value - around.reduce(0, +) / Double(around.count))
        }
        let spread = (changes.map { $0.1 * $0.1 }.reduce(0, +) / Double(changes.count)).squareRoot()
        guard spread > 0 else { return [:] }
        return Dictionary(changes.map { ($0.0, Stats.clamp($0.1 / spread, -1.5, 1.5)) }) { a, _ in a }
    }

    // MARK: Questionnaire

    private static func questionnaire(on day: DayKey) -> BioAnswers {
        var answers = BioAnswers()
        answers.prefill(from: DemoHealth.profile, on: day)
        let choices: [(BioQuestionID, String)] = [
            (.smoking, "never"), (.otherNicotine, "none"), (.binges, "rarely"), (.vegetables, "to4"), (.wholeGrains, "sometimes"), (.nuts, "often"),
            (.fish, "once"), (.processedMeat, "sometimes"), (.sweetDrinks, "rarely"), (.readyMeals, "sometimes"), (.strengthSessions, "often"),
            (.stress, "some"), (.support, "several"), (.lonely, "rarely"), (.motherAlive, "yes"), (.fatherAlive, "yes"),
            (.motherEarlyHeartAttack, "no"), (.fatherEarlyHeartAttack, "no"), (.outdoors, "to60"),
        ]
        for (id, choice) in choices { answers[id] = .choice(choice, on: day) }
        for (id, number) in [(BioQuestionID.waist, 83.0), (.alcoholDays, 1.5), (.beers, 1), (.wines, 1), (.spirits, 0), (.strengthMinutes, 60),
                             (.motherAge, 66), (.fatherAge, 69), (.sunburns, 1)] { answers[id] = .number(number, on: day) }
        for id in [BioQuestionID.conditions, .medicines] { answers[id] = .choices(["none"], on: day) }
        answers[.supplements] = .choices(["creatine"], on: day)
        return answers
    }

    // MARK: Lab reports

    /// Three made-up check-ups, printed like an Austrian report. The numbers here are in the canonical unit of each marker.
    /// This laboratory prints a strict LDL limit, so that the demo also has a value outside its range.
    private static func reports(today: DayKey) -> [LabReport] {
        let library = LabLibrary.shared, engine = LabStatusEngine(library: library, person: LabPerson(DemoHealth.profile))
        let values: [(String, [Double])] = [
            ("leukocytes", [5.9, 5.4, 5.2]), ("erythrocytes", [4.9, 5.0, 5.0]), ("hemoglobin", [148, 151, 152]), ("hematocrit", [43.8, 44.6, 44.9]),
            ("mcv", [88.4, 88.9, 89.1]), ("rdw_cv", [13.1, 12.8, 12.7]), ("platelets", [231, 224, 228]), ("lymphocytes_pct", [31.5, 33.2, 34.0]),
            ("total_cholesterol", [5.35, 4.95, 4.62]), ("ldl", [3.42, 3.05, 2.71]), ("hdl", [1.31, 1.42, 1.49]), ("triglycerides", [1.24, 1.02, 0.91]),
            ("apob", [1.02, 0.93, 0.84]), ("glucose", [5.27, 5.05, 4.94]), ("hba1c", [5.4, 5.3, 5.2]), ("creatinine", [84, 86, 85]),
            ("albumin", [44.8, 45.6, 46.1]), ("alp", [66, 62, 60]), ("alt", [34, 28, 25]), ("ggt", [27, 22, 19]), ("hs_crp", [1.4, 0.8, 0.6]),
            ("ferritin", [92, 108, 121]), ("vitamin_d", [46, 71, 88]), ("vitamin_b12", [295, 340, 372]), ("tsh", [2.1, 1.9, 1.8]),
            ("testosterone_total", [17.6, 18.9, 19.8]), ("magnesium", [0.80, 0.83, 0.85]),
        ]
        return [250, 128, 24].enumerated().map { index, age in
            let results = values.enumerated().compactMap { number, entry -> LabResult? in
                guard let marker = library[entry.0] else { return nil }
                let hex = String(format: "%012x", index * 256 + number), unit = marker.shownUnit, range = engine.generalRange(of: marker, on: today - age)
                func printed(_ canonical: Double) -> Double {
                    let digits = pow(10, Double(marker.decimals))
                    return (unit.fromCanonical(canonical) * digits).rounded() / digits
                }
                // Laboratories print the round limit of the guideline: 150 for triglycerides and not 151.
                func limit(_ canonical: Double) -> Double { printed(unit.toCanonical(marker.limitValue(canonical, in: unit))) }
                return LabResult(id: UUID(uuidString: "DE300000-0000-4000-9000-" + hex) ?? UUID(), markerId: entry.0, printedName: marker.names.text,
                                 printedValue: marker.number(entry.1[index]), value: printed(entry.1[index]), unit: unit.unit, canonical: entry.1[index],
                                 low: range?.low.map(limit), high: entry.0 == "ldl" ? 100 : range?.high.map(limit))
            }
            return LabReport(id: UUID(uuidString: "DE300000-0000-4000-A000-00000000000\(index)") ?? UUID(), day: today - age, lab: "Labor Beispiel",
                             fasting: true, results: results)
        }
    }

    // MARK: Programs

    private static func programs(today: DayKey, now: Date) -> [(program: Program, run: ProgramRun)] {
        let wanted: [(BuiltInProgram, Int)] = [(.betterSleep, 9), (.zone2, 16)]
        return wanted.compactMap { item, age -> (program: Program, run: ProgramRun)? in
            guard let program = item.program(german: HeraLanguage.isGerman) else { return nil }
            var run = ProgramRun(program: program.key, start: today - age)
            func agenda(_ day: DayKey) -> Agenda {
                Agenda([ActiveProgram(program: program, run: run)], on: day, today: today, values: [:], clock: DayClock(wake: ClockTime(minutes: 412), bed: ClockTime(minutes: 1_395)))
            }
            // Most of the past days are ticked. Of today only what belongs to the morning, so the afternoon isn't a list of nothing done.
            for day in DayKey.range(today - age, today - 1) {
                for planned in agenda(day).items where planned.state != .done && (day.number * 7 + planned.item.key.count) % 5 != 0 {
                    run.set(planned.mark(at: day.start().addingTimeInterval(19 * 3_600)))
                }
            }
            for planned in agenda(today).items where planned.state == .open {
                guard let minute = planned.minute, minute < 10 * 60 else { continue }
                let moment = today.start().addingTimeInterval(Double(minute) * 60)
                if moment < now { run.set(planned.mark(at: moment)) }
            }
            return (program, run)
        }
    }

    /// The demo person has been here for months, so most patterns aren't new. The last one is.
    public static func known(_ run: InsightRun) -> InsightRun {
        var run = run
        let order = run.findings.map(\.id)
        for index in run.results.indices {
            guard let place = order.firstIndex(of: run.results[index].id) else { continue }
            run.results[index].foundSince = run.today - (place == order.count - 1 ? 2 : max(9, 40 - 8 * place))
        }
        return run
    }

    // MARK: Other apps

    private static func files(_ day: DayKey, now: Date, timeZone: TimeZone) -> [ExchangeDayFile] {
        var dice = DemoHealth.Dice(day.number &* 77 &+ 3)
        for _ in 0..<4 { _ = dice.next() }
        let isWorkday = day.weekday <= 5
        let moment = min(now, day.start(in: timeZone).addingTimeInterval(19 * 3_600)), stamp = ExchangeDate.string(moment, timeZone: timeZone)
        let share = Stats.clamp(now.timeIntervalSince(day.start(in: timeZone).addingTimeInterval(8 * 3_600)) / (11 * 3_600), 0, 1)
        guard share > 0 else { return [] }
        let done = Int((dice.between(isWorkday ? 4 : 1, isWorkday ? 11 : 5) * share).rounded()), titles = ["E-Mails", "Präsentation", "Einkauf", "Rechnung", "Anruf"]
        var theo = (0..<done).map { ExchangeFact(id: "task-\(day.number)-\($0)", kind: "task.done", ref: "list", refTitle: "Liste", title: titles[$0 % titles.count], at: stamp) }
        if isWorkday { theo.append(ExchangeFact(id: "ph-\(day.number)", kind: "ph", ref: "focus", refTitle: "Fokus", value: (dice.between(1, 4.5) * share * 2).rounded() / 2, at: stamp)) }
        var finn = [ExchangeFact(id: "logged-\(day.number)", kind: "habit.done", ref: "logged", refTitle: "Erfasst", at: stamp)]
        if dice.next() < 0.6 { finn.append(ExchangeFact(id: "eat-\(day.number)", kind: "spending", ref: "eating-out", refTitle: "Restaurant", value: dice.between(9, 42).rounded(), currency: "EUR", at: stamp)) }
        return [ExchangeDayFile(source: "theo", day: day.text, generatedAt: stamp, facts: theo),
                ExchangeDayFile(source: "finn", day: day.text, generatedAt: stamp, facts: finn)]
    }
}
