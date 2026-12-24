import Foundation
import Testing
@testable import HeraCore

/// Suggestions for the Health Score: the same formulas, in the order that fits the person.
@Suite("Next steps")
struct HealthStepTests {
    typealias Base = HealthEngineTests
    private static let today = Base.today

    private func gain(_ id: HealthStepID, better: Double? = nil) throws -> Double {
        try #require(HealthSteps.gain(id, Base.standing(Base.everything), Base.everything, better: better))
    }

    @Test("What each step would bring after four weeks")
    func gains() throws {
        let wanted: [(HealthStepID, Double, Double?)] = [
            (.people, 1.10, nil), (.gratitude, 0.93, nil), (.stressDown, 0.83, nil), (.steps, 0.81, nil), (.nature, 0.77, nil), (.quiet, 0.66, nil),
            (.sleep, 0.60, 85), (.food, 0.41, 74), (.daylight, 0.34, nil), (.lessAlcohol, 0.19, nil), (.cardio, 0.12, nil),
        ]
        for (id, points, better) in wanted {
            let gain = try gain(id, better: better)
            #expect(abs(gain - points) <= 0.05, "\(id): \(gain)")
        }
    }

    @Test("The order follows the goals of the person")
    func order() throws {
        let gains = try HealthStepID.allCases.map { try HealthSteps.Candidate(id: $0, gain: gain($0, better: $0 == .sleep ? 85 : 74)) }
        func ranked(_ goal: MetricID?) -> [HealthStepID] {
            let plan = goal.map { GoalPlan(key: "goal", metric: $0, goal: ValueGoal(.atLeast, 1)) }
            return HealthSteps.rank(gains.map { step in
                var step = step
                if let plan, step.id.fits(plan.metric) { step.goal = plan }
                return step
            }).map(\.id)
        }
        #expect(ranked(nil) == [.people, .steps, .stressDown])
        #expect(ranked(.sleepScore) == [.sleep, .people, .stressDown])
        // This person already trains enough.
        #expect(ranked(.cardioMinutes) == [.people, .steps, .stressDown])
        // What stood there yesterday keeps a small lead, but no more than that.
        #expect(HealthSteps.rank(gains, shown: ["gratitude"]).map(\.id).first == .gratitude)
        #expect(HealthSteps.rank(gains, shown: ["daylight"]).map(\.id).first == .people)
        // Three steps for the Soul would hide that there is something to do elsewhere too, so another pillar comes second even with less.
        func candidate(_ id: HealthStepID, _ gain: Double, wanted: Bool = false) -> HealthSteps.Candidate {
            HealthSteps.Candidate(id: id, gain: gain, goal: wanted ? GoalPlan(key: "goal", metric: .fiber, goal: ValueGoal(.atLeast, 35)) : nil)
        }
        #expect(HealthSteps.rank([candidate(.people, 1.2), candidate(.quiet, 0.9), candidate(.nature, 0.8), candidate(.food, 0.16, wanted: true)]).map(\.id) == [.people, .food, .quiet])
        #expect(HeraFormat.signed(0.16, decimals: 1) == "+0.2")
        #expect(HealthSteps.rank([candidate(.food, 0.14, wanted: true), candidate(.steps, 0.4)]).isEmpty, "too small to say, even for a goal")
        for metric in [MetricID.weight, .bodyFat, .waist] { #expect(HealthStepID.steps.fits(metric) && !HealthStepID.food.fits(metric)) }
    }

    /// Ninety days of somebody with room everywhere.
    private static func inputs(_ change: (inout [MetricID: Double]) -> Void = { _ in }) -> HealthInputs {
        var values: [MetricID: Double] = [.sleepScore: 66, .recovery: 58, .restingHeartRate: 62, .steps: 5_200, .daytimeHeartRate: 74, .zones23Minutes: 10, .stress: 36, .daylight: 25,
                                          .nutrition: 60, .mood: 3.4, .alcohol: 22, .weight: 72]
        change(&values)
        let days = today.lastDays(90)
        var series = values.mapValues { value in MetricSeries(Dictionary(uniqueKeysWithValues: days.map { ($0, value) })) }
        // One day in three is a better one.
        for day in days where day.number % 3 == 0 { series[.sleepScore]?[day] = 82; series[.nutrition]?[day] = 78 }
        let yes = Dictionary(uniqueKeysWithValues: days.map { ($0, $0.number % 7 == 0 ? 1.0 : 0) }), middle = Dictionary(uniqueKeysWithValues: days.map { ($0, 3.0) })
        return HealthInputs(today: today, profile: Profile(birthDay: DayKey("1990-05-04"), sex: .female, heightCm: 170), series: series,
                            journal: ["socialTime": yes, "natureTime": yes, "gratitude": yes, "worthwhile": middle, "stressFelt": middle])
    }

    private func next(_ inputs: HealthInputs, _ context: HealthStepContext = HealthStepContext()) throws -> [HealthStep] {
        HealthSteps.next(try #require(HealthEngine.standing(on: Self.today, inputs)), inputs: inputs, context: context)
    }

    /// Everything that can come up at all, by saying "not now" until nothing is left.
    private func all(_ inputs: HealthInputs, _ context: HealthStepContext = HealthStepContext()) throws -> [HealthStepID: HealthStep] {
        var context = context, found: [HealthStepID: HealthStep] = [:]
        while true {
            let steps = try next(inputs, context)
            guard !steps.isEmpty else { return found }
            for step in steps { found[step.id] = step; context.choices.notNow[step.id.rawValue] = Self.today + 28 }
        }
    }

    @Test("At most three, one per part, and always the same ones")
    func few() throws {
        let inputs = Self.inputs(), steps = try next(inputs)
        #expect(steps.count == 3 && Set(steps.map(\.part)).count == 3)
        #expect(try next(inputs) == steps)
        #expect(steps.allSatisfy { $0.gain >= 0.5 && $0.goal == nil })
    }

    @Test("Not now stays away for four weeks, a running program isn't suggested again")
    func away() throws {
        let inputs = Self.inputs(), first = try #require(next(inputs).first)
        var context = HealthStepContext(choices: HealthChoices(notNow: [first.id.rawValue: Self.today + 1]))
        #expect(try !next(inputs, context).contains { $0.id == first.id })
        context.choices.notNow = [first.id.rawValue: Self.today]
        #expect(try next(inputs, context).first?.id == first.id)

        let before = try all(inputs)
        #expect(before[.steps]?.action == .program("move-more") && before[.sleep]?.action == .program("better-sleep"))
        let after = try all(inputs, HealthStepContext(runningPrograms: ["move-more", "better-sleep"]))
        #expect(after[.steps]?.action == .goal(.steps, 7_000) && after[.sleep] == nil)
    }

    @Test("Every step opens something that exists")
    func actions() throws {
        let programs = Set(BuiltInProgram.allCases.compactMap { program in
            program.csv(german: false).split(separator: "\n").first { $0.hasPrefix("program,") }.map { String($0.split(separator: ",")[1]) }
        })
        for id in HealthStepID.allCases { if let program = id.program { #expect(programs.contains(program), "\(program)") } }
        for step in try all(Self.inputs()).values {
            switch step.action {
            case .question(let id): #expect(JournalCatalog.factor(id) != nil)
            case .program(let key): #expect(programs.contains(key))
            default: break
            }
        }
    }

    @Test("Goals lead to what helps, in their direction")
    func helps() throws {
        for metric in [MetricID.recovery, .energy, .sleepingHeartRate, .daytimeStress, .sleepStress, .systolic, .diastolic, .biologicalAge, .leanMass, .gripStrength, .heartRateRecovery, .walkingHeartRate] {
            #expect(HealthStepID.allCases.contains { $0.fits(metric) }, "\(metric)")
        }
        #expect(HealthStepID.allCases.filter { $0.fits(.hardSets) } == [.strength] && !HealthStepID.strength.fits(.vo2Max))
        func fitting(_ metric: MetricID, _ comparison: Comparison, _ value: Double, now: Double) -> [HealthStepID] {
            let plan = GoalPlan(key: "goal", metric: metric, goal: ValueGoal(comparison, value))
            return HealthStepID.allCases.filter { $0.fits(plan, now: now) }
        }
        #expect(fitting(.weight, .atLeast, 80, now: 72) == [.strength] && fitting(.weight, .atMost, 68, now: 72) == [.steps])
        #expect(fitting(.weight, .equal, 80, now: 72) == [.strength] && fitting(.waist, .atLeast, 90, now: 80).isEmpty)
        let more = GoalPlan(key: "goal", metric: .weight, goal: ValueGoal(.atLeast, 80))
        #expect(try all(Self.inputs(), HealthStepContext(goals: [more])).values.allSatisfy { ($0.goal == nil) == ($0.id != .strength) })
    }

    @Test("Quiet days, pregnancy, low weight and hard times")
    func safety() throws {
        var inputs = Self.inputs()
        inputs.answers = BioAnswers([.smoking: .choice("never", on: Self.today - 10)])
        let usual = Set(try all(inputs).keys)
        #expect(usual.isSuperset(of: [.sleep, .steps, .cardio, .strength, .food, .stressDown, .daylight, .people, .nature]))
        #expect(Set(try all(inputs, HealthStepContext(isPausing: true)).keys) == usual.subtracting([.steps, .cardio, .intensity, .strength]))
        #expect(Set(try all(inputs, HealthStepContext(isPregnant: true)).keys) == usual.subtracting([.intensity, .strength]))
        // Less alcohol is a small number, so it only comes up for somebody who wants it. During a pregnancy the questionnaire speaks about it.
        let dry = GoalPlan(key: "dry", metric: .alcohol, goal: ValueGoal(.atMost, 0))
        #expect(try all(inputs, HealthStepContext(goals: [dry])).keys.contains(.lessAlcohol))
        #expect(try !all(inputs, HealthStepContext(goals: [dry], isPregnant: true)).keys.contains(.lessAlcohol))
        #expect(try next(inputs, HealthStepContext(isUrgent: true)).isEmpty)
        let kind = try all(inputs, HealthStepContext(needsKindWords: true)).keys
        #expect(Set(kind) == usual.filter { $0.part.pillar == .body })

        let light = Self.inputs { $0[.weight] = 51 }
        #expect(Set(try all(light).keys).isDisjoint(with: [.food, .steps, .cardio, .intensity]))
        var losing = inputs
        for day in Self.today.lastDays(20) { losing.series[.weight]?[day] = 66 }
        #expect(Set(try all(losing).keys).isDisjoint(with: [.food, .steps, .cardio, .intensity]))
        // A low Mind needs kind words and no exercises.
        let low = Self.inputs { $0[.mood] = 1.2; $0[.stress] = 66; $0[.daylight] = 0 }
        #expect(try all(low).keys.allSatisfy { $0.part.pillar == .body })
    }

    @Test("Without a total nothing is suggested")
    func nothing() throws {
        var inputs = Self.inputs()
        inputs.series = inputs.series.filter { $0.key == .steps }
        #expect(try next(inputs).isEmpty)
    }

    @Test("Who is older or hasn't started yet begins gently")
    func gentle() throws {
        var inputs = Self.inputs()
        inputs.series[.zones23Minutes] = nil
        #expect(try all(inputs)[.cardio]?.text.en.hasPrefix("Start easy.") == true)
        inputs = Self.inputs()
        #expect(try all(inputs)[.cardio]?.text.en.hasPrefix("Start easy.") == false)
        inputs.profile.birthDay = DayKey("1955-05-04")
        #expect(try all(inputs)[.strength]?.text.de.hasPrefix("Fang leicht an.") == true)
    }

    @Test("A goal comes first and is named, a tip of the other app takes the sentence")
    func goalsAndTips() throws {
        var inputs = Self.inputs()
        let goal = GoalPlan(key: "sleep", title: "Besser schlafen", metric: .sleepScore, goal: ValueGoal(.atLeast, 85))
        let step = try #require(next(inputs, HealthStepContext(goals: [goal])).first { $0.id == .sleep })
        #expect(step.goal?.de == "Besser schlafen")
        // Reached: no reason to push.
        let reached = GoalPlan(key: "sleep", title: "Besser schlafen", metric: .sleepScore, goal: ValueGoal(.atLeast, 40))
        #expect(try all(inputs, HealthStepContext(goals: [reached]))[.sleep]?.goal == nil)

        let url = try #require(URL(string: "maria://breathe")), tip = SisterTip(text: LocalText("Two minutes of breathing.", "Zwei Minuten atmen."), url: url)
        inputs.states[.mind] = [Self.today - 3: SisterScore(kind: .mind, day: Self.today - 3, value: 55, confidence: .high, tip: tip)]
        let hers = try #require(all(inputs)[.stressDown])
        #expect(hers.text == tip.text && hers.action == .sister(.maria, url) && hers.title.de == "Pausen, die beruhigen")
        inputs.states[.mind] = [Self.today - 15: SisterScore(kind: .mind, day: Self.today - 15, value: 55, confidence: .high, tip: tip)]
        #expect(try all(inputs)[.stressDown]?.action == .program("stress-down"))
    }

    @Test("What the food lacks comes from the finished days, not from today's breakfast")
    func weakestFood() throws {
        func day(_ ago: Int, _ greens: Double, _ fibre: Double, isRunning: Bool = false) -> SisterScore {
            SisterScore(kind: .nutrition, day: Self.today - ago, value: 60, confidence: .high, isRunning: isRunning, parts: [
                SisterScorePart(id: "greens", value: greens, weight: 50, title: LocalText("Vegetables", "Gemüse")),
                SisterScorePart(id: "fibre", value: fibre, weight: 50, title: LocalText("Fibre", "Ballaststoffe"))])
        }
        func text(_ days: [SisterScore]) throws -> String? {
            var inputs = Self.inputs()
            inputs.states[.nutrition] = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0) })
            return try all(inputs)[.food]?.text.en
        }
        let usual = [day(1, 80, 40), day(2, 20, 40), day(3, 80, 40)], fibre = HealthStepID.food.text(weakest: LocalText("Fibre", "Ballaststoffe")).en
        #expect(try text(usual) == fibre)
        #expect(try text(usual + [day(0, 0, 100, isRunning: true)]) == fibre)
        #expect(try text([day(0, 0, 100, isRunning: true)]) == HealthStepID.food.text(weakest: nil).en)
    }

    @Test("Never a word about losing weight or eating less")
    func words() {
        let forbidden = ["weight", "calorie", "diet", "lose", "eat less", "abnehm", "gewicht", "kalorie", "diät", "weniger essen", "schuld", "failed", "versagt"]
        for id in HealthStepID.allCases {
            let text = id.text(weakest: LocalText("Vegetables", "Gemüse"))
            for line in [id.title.en, id.title.de, text.en, text.de] {
                #expect(!line.isEmpty && !forbidden.contains { line.lowercased().contains($0) }, "\(line)")
            }
        }
    }
}
