import Foundation
import Testing
@testable import HeraCore

/// The numbers of the Health Score. All of them are made up.
@Suite("Health Score")
struct HealthEngineTests {
    static let today = DayKey("2026-12-22")!
    static let nobody = Sisters(HealthInputs(today: today))

    /// Somebody of whom everything is known.
    static var everything: HealthWindow {
        var window = HealthWindow(age: 35, sex: .female)
        (window.sleep, window.vo2, window.restingRate, window.cardio, window.strength) = (Known(78), Known(70), Known(56), Known(210), Known(75))
        (window.steps, window.nutrition, window.recovery, window.waistRatio) = (Known(8_200), Known(66), Known(59), Known(0.47))
        (window.systolic, window.diastolic, window.ldl, window.hba1c) = (Known(121), Known(74), Known(2.71), Known(5.2))
        (window.smoking, window.smokingCoverage, window.alcohol) = (BioSmoking(), 1, Known(70))
        (window.mood, window.pressure, window.vigour, window.stress, window.daylight) = (Known(3.8), Known(2.5), Known(3.6), Known(29), Known(52))
        (window.people, window.support, window.worthwhile) = (Known(1.5), Known(92.5, 0.6), Known(3.6, 0.75))
        (window.quiet, window.gratitude, window.nature) = (Known(25), Known(1), Known(1))
        return window
    }

    /// Somebody who only wears a watch.
    static var watchOnly: HealthWindow {
        var window = HealthWindow(age: 35, sex: .female)
        (window.sleep, window.vo2, window.restingRate, window.cardio, window.strength) = (Known(71), Known(45), Known(62), Known(120), Known(20))
        (window.steps, window.recovery, window.stress, window.daylight) = (Known(6_500), Known(58), Known(27), Known(35))
        return window
    }

    static func standing(_ window: HealthWindow, _ sisters: Sisters = nobody, leftOut: Set<String> = []) throws -> HealthStanding {
        try #require(HealthEngine.standing(on: today, window, sisters, leftOut: leftOut))
    }

    private func expect(_ standing: HealthStanding, body: Double?, mind: Double?, soul: Double?, total: Double?, sourceLocation: SourceLocation = #_sourceLocation) {
        for (value, wanted) in [(standing[.body]?.value, body), (standing[.mind]?.value, mind), (standing[.soul]?.value, soul), (standing.value, total)] {
            guard let wanted else { #expect(value == nil, sourceLocation: sourceLocation); continue }
            #expect(abs((value ?? -1) - wanted) <= 0.06, "\(value ?? -1) instead of \(wanted)", sourceLocation: sourceLocation)
        }
    }

    // MARK: Reference numbers

    @Test("Everything known")
    func reference() throws {
        let standing = try Self.standing(Self.everything)
        expect(standing, body: 79.6, mind: 68.4, soul: 68.8, total: 73.0)
        let parts: [(StandingPartID, Double)] = [
            (.sleep, 78), (.fitness, 85), (.movement, 84.2), (.nutrition, 66), (.recovery, 76.4), (.bodyValues, 96.7), (.substances, 74.1), (.wellbeing, 66.8),
            (.stress, 67.2), (.daylight, 77.1), (.connection, 71.8), (.calm, 66.3), (.nature, 68),
        ]
        for (id, wanted) in parts { #expect(abs((standing[id]?.value ?? -1) - wanted) <= 0.06, "\(id): \(standing[id]?.value ?? -1)") }
        #expect(standing.confidence == .high && standing.word == .stable)
        #expect(abs(standing.pillars.flatMap(\.parts).reduce(0) { $0 + $1.share } - 1) < 1e-9)
        #expect(abs((standing[.sleep]?.share ?? 0) - 0.1) < 1e-9)
    }

    @Test("A watch alone, then with the questionnaire")
    func watch() throws {
        var window = Self.watchOnly
        let alone = try Self.standing(window)
        expect(alone, body: 68.5, mind: 69.5, soul: nil, total: 68.7)
        #expect(alone.confidence == .low)
        #expect(abs((alone[.body]?.coverage ?? 0) - 0.70) < 0.005 && abs((alone[.mind]?.coverage ?? 0) - 0.45) < 0.005 && abs((alone[.mind]?.influence ?? 0) - 0.4) < 0.005)

        (window.nutritionAnswer, window.alcoholAnswer, window.smoking, window.smokingCoverage) = (Known(60, 0.35), Known(56, 0.35), BioSmoking(), 1)
        (window.stressAnswer, window.support) = (Known(65, 0.35), Known(92.5, 0.6))
        let asked = try Self.standing(window)
        expect(asked, body: 69.5, mind: 68.1, soul: nil, total: 68.9)
        #expect(abs((asked[.body]?.coverage ?? 0) - 0.80) < 0.006 && abs((asked[.mind]?.coverage ?? 0) - 0.64) < 0.006 && abs((asked[.soul]?.coverage ?? 0) - 0.16) < 0.006)
    }

    @Test("Scores of the other apps, and twelve cigarettes a day")
    func sistersAndSmoke() throws {
        let day = Self.today - 1
        let parts = HeraFitnessParts.trained(.init(cardio: 74, strength: 74, consistency: 74), goal: "fitness")
        let states: [SisterScoreKind: [DayKey: SisterScore]] = [
            .fitness: [day: SisterScore(kind: .fitness, day: day, value: 60, confidence: .high, parts: parts)],
            .mind: [day: SisterScore(kind: .mind, day: day, value: 63, confidence: .high)],
            .soul: [day: SisterScore(kind: .soul, day: day, value: 58, confidence: .high,
                                     parts: [SisterScorePart(id: "connection", value: 50, weight: 30, title: LocalText("People", "Menschen"))])],
        ]
        var window = Self.everything
        window.nutrition = Known(71)
        let standing = try Self.standing(window, Sisters(HealthInputs(today: Self.today, states: states)))
        expect(standing, body: 78.1, mind: 66.4, soul: 59.5, total: 69.0)
        // The people are in Maria's Soul: no second number and no weight of their own.
        #expect(standing[.connection]?.value == nil && standing[.connection]?.share == 0 && standing[.connection]?.source == .app(.maria, day: day))
        #expect(standing[.calm]?.value == 58 && standing[.wellbeing]?.own != nil)

        window = Self.everything
        window.smoking = BioSmoking(cigarettesPerDay: 12)
        expect(try Self.standing(window), body: 75.2, mind: 68.4, soul: 68.8, total: 71.2)
    }

    @Test("Nothing and everything", arguments: [0.0, 100])
    func ends(points: Double) {
        let parts = StandingPartID.allCases.map { StandingPart(id: $0, value: points, coverage: 1) }
        let result = HealthEngine.combine(parts, leftOut: [])
        #expect(result.value == points && result.pillars.allSatisfy { $0.value == points } && result.confidence == .high)
    }

    // MARK: Curves and direction

    @Test("Every curve goes one way and stays between 0 and 100")
    func curves() {
        let rising: [HealthCurve] = [.vo2, .cardio, .strength, .steps, .steps60, .recovery, .quit, .daylight, .people, .quiet, .gratitude, .nature, .fiveSteps]
        let falling: [HealthCurve] = [.restingRate, .waist, .systolic, .diastolic, .ldl, .hba1c, .cigarettes, .alcohol, .stress]
        for (curves, sign) in [(rising, 1.0), (falling, -1.0)] {
            for curve in curves {
                #expect(zip(curve.points, curve.points.dropFirst()).allSatisfy { $0.x < $1.x && ($1.y - $0.y) * sign >= 0 })
                #expect(curve.points.allSatisfy { (0...100).contains($0.y) })
                #expect(curve(-1e9) == curve.points.first?.y && curve(1e9) == curve.points.last?.y)
            }
        }
        #expect(HealthCurve.bmi(20) == 100 && HealthCurve.bmi(25) == 100 && HealthCurve.bmi(18) < 80 && HealthCurve.bmi(17) < HealthCurve.bmi(18) && HealthCurve.bmi(27) < 100)
    }

    private static let better: [(name: String, change: (inout HealthWindow) -> Void)] = {
        func more(_ path: WritableKeyPath<HealthWindow, Known?>, _ step: Double) -> (inout HealthWindow) -> Void {
            { window in window[keyPath: path] = window[keyPath: path]?.with { $0 + step } }
        }
        return [
            ("sleep", more(\.sleep, 4)), ("recovery", more(\.recovery, 4)), ("vo2", more(\.vo2, 5)), ("pulse", more(\.restingRate, -3)), ("cardio", more(\.cardio, 30)),
            ("strength", more(\.strength, 10)), ("steps", more(\.steps, 700)), ("food", more(\.nutrition, 5)), ("waist", more(\.waistRatio, -0.02)),
            ("systolic", more(\.systolic, -5)), ("diastolic", more(\.diastolic, -4)), ("ldl", more(\.ldl, -0.3)), ("sugar", more(\.hba1c, -0.2)), ("alcohol", more(\.alcohol, -20)),
            ("smoke", { $0.smoking?.cigarettesPerDay *= 0.5 }), ("quit", { $0.smoking?.yearsSinceQuitting = 0 }), ("mood", more(\.mood, 0.3)), ("pressure", more(\.pressure, -0.3)),
            ("vigour", more(\.vigour, 0.3)), ("stress", more(\.stress, -4)), ("daylight", more(\.daylight, 10)), ("people", more(\.people, 0.5)), ("support", more(\.support, 5)),
            ("worthwhile", more(\.worthwhile, 0.3)), ("quiet", more(\.quiet, 10)), ("gratitude", more(\.gratitude, 0.5)), ("nature", more(\.nature, 0.5)),
        ]
    }()

    @Test("Something better never lowers anything")
    func direction() throws {
        var busy = Self.everything
        (busy.sleep, busy.steps, busy.stress, busy.waistRatio, busy.systolic) = (Known(48), Known(3_100), Known(52), Known(0.61), Known(144))
        busy.smoking = BioSmoking(cigarettesPerDay: 1)
        var strong = Self.everything
        (strong.age, strong.steps, strong.cardio, strong.stress, strong.quiet) = (68, Known(12_000), Known(400), Known(12), Known(150))
        for person in [Self.everything, busy, strong] {
            let before = try Self.standing(person)
            for (name, change) in Self.better {
                var window = person
                change(&window)
                let after = try Self.standing(window)
                #expect((after.value ?? 0) >= (before.value ?? 0) - 1e-9, "\(name)")
                for id in StandingPartID.allCases { #expect((after[id]?.value ?? 0) >= (before[id]?.value ?? 0) - 1e-9, "\(name): \(id)") }
                for id in HealthPillar.allCases { #expect((after[id]?.value ?? 0) >= (before[id]?.value ?? 0) - 1e-9, "\(name): \(id)") }
            }
        }
    }

    // MARK: What isn't known

    @Test("A part without weight is as if it weren't there")
    func missing() throws {
        var without = Self.everything
        without.nature = nil
        let parts = HealthEngine.ownParts(Self.everything).filter { $0.id != .nature }
        #expect(try abs((Self.standing(without).value ?? 0) - (HealthEngine.combine(parts + [StandingPart(id: .nature)], leftOut: []).value ?? 1)) < 1e-9)
        #expect(try Self.standing(without)[.nature] == StandingPart(id: .nature))
    }

    @Test("Growing knowledge never makes a jump")
    func fading() throws {
        for id in StandingPartID.allCases {
            var parts = HealthEngine.ownParts(Self.everything), last: Double?
            let index = try #require(parts.firstIndex { $0.id == id })
            for step in 0...20 {
                parts[index].coverage = Double(step) / 20
                let value = try #require(HealthEngine.combine(parts, leftOut: []).value)
                if let last { #expect(abs(value - last) < 1, "\(id)") }
                last = value
            }
        }
    }

    @Test("What the person leaves out is gone, with a total of the rest")
    func leftOut() throws {
        let all = try Self.standing(Self.everything), withoutSoul = try Self.standing(Self.everything, leftOut: ["soul"])
        #expect(withoutSoul[.soul]?.value == nil && withoutSoul[.body] != nil)
        let expected = (40 * (all[.body]?.value ?? 0) + 30 * (all[.mind]?.value ?? 0)) / 70
        #expect(abs((withoutSoul.value ?? 0) - expected) < 1e-9 && withoutSoul.confidence == .high)
        let withoutFood = try Self.standing(Self.everything, leftOut: ["nutrition"])
        #expect((withoutFood.value ?? 0) > (all.value ?? 0) && withoutFood[.nutrition]?.share == 0 && withoutFood[.nutrition]?.value != nil)
        #expect(try Self.standing(Self.everything, leftOut: ["calm", "connection", "nature"]).value == withoutSoul.value)
        #expect(try Self.standing(Self.everything, leftOut: ["body", "mind", "soul"]).value == nil)
    }

    @Test("From 18 on")
    func age() {
        var window = Self.everything
        window.age = 17.99
        #expect(HealthEngine.standing(on: Self.today, window, Self.nobody) == nil)
        window.age = 18
        #expect(HealthEngine.standing(on: Self.today, window, Self.nobody) != nil)
        window.age = nil
        #expect(HealthEngine.standing(on: Self.today, window, Self.nobody) == nil)
        for steps in stride(from: 1_000.0, through: 12_000, by: 500) {
            let years = stride(from: 54.0, through: 66, by: 0.25).map { HealthEngine.steps(steps, age: $0) }
            #expect(zip(years, years.dropFirst()).allSatisfy { abs($0 - $1) < 1 })
        }
    }

    // MARK: Six weeks

    private struct Dice {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 33) / Double(UInt64(1) << 31)
        }
        mutating func around(_ middle: Double, _ width: Double) -> Double { middle + width * (next() + next() + next() - 1.5) / 1.5 }
    }

    /// `count` days until today of somebody who wears a watch and answers the journal.
    private static func person(_ count: Int, seed: UInt64 = 7, scatter: Double = 1, watchOnly: Bool = false) -> HealthInputs {
        var dice = Dice(state: seed), series: [MetricID: [DayKey: Double]] = [:], journal: [String: [DayKey: Double]] = [:]
        let usual: [(MetricID, Double, Double)] = [
            (.sleepScore, 74, 24), (.recovery, 58, 30), (.restingHeartRate, 58, 6), (.steps, 7_800, 4_500), (.daytimeHeartRate, 74, 8), (.zones23Minutes, 18, 18),
            (.zones45Minutes, 4, 4), (.strengthMinutes, 9, 9), (.stress, 30, 16), (.daylight, 50, 40),
        ]
        for day in (today).lastDays(count) {
            for (metric, middle, width) in usual { series[metric, default: [:]][day] = max(0, dice.around(middle, width * scatter)) }
            series[.vo2Max, default: [:]][day] = 41
            guard !watchOnly else { continue }
            series[.nutrition, default: [:]][day] = dice.around(66, 20 * scatter)
            series[.mood, default: [:]][day] = min(5, max(1, dice.around(3.7, 1.3 * scatter)))
            for id in ["worthwhile", "stressFelt", "energyFelt"] { journal[id, default: [:]][day] = min(5, max(1, dice.around(3.4, 1.5 * scatter).rounded())) }
            for id in ["gratitude", "socialTime", "natureTime"] { journal[id, default: [:]][day] = dice.next() < 0.3 ? 1 : 0 }
        }
        return HealthInputs(today: today, profile: Profile(birthDay: DayKey("1990-05-04"), sex: .female), series: series.mapValues(MetricSeries.init), journal: journal)
    }

    @Test("Ordinary days move it slowly")
    func calm() throws {
        for seed in [7, 21] as [UInt64] {
            let started = ContinuousClock.now
            let history = HealthEngine.history(Self.person(700, seed: seed)), took = ContinuousClock.now - started
            let values = (history.series[.healthScore] ?? MetricSeries()).readings(until: Self.today, within: 600).map(\.value)
            #expect(values.count == 600 && history.standings.count == 45 && history.today?.day == Self.today)
            let steps = zip(values, values.dropFirst()).map { abs($0 - $1) }
            #expect((Stats.mean(steps) ?? 9) < 0.5 && (steps.max() ?? 9) < 2, "\(Stats.mean(steps) ?? 0), \(steps.max() ?? 0)")
            // Two years at once, in a debug build. The real one takes a small part of it.
            #expect(took < .seconds(6), "\(took)")
        }
    }

    @Test("One bad night is one of forty-two")
    func oneNight() throws {
        var inputs = Self.person(60, scatter: 0)
        for day in Self.today.lastDays(60) { inputs.series[.sleepScore]?[day] = 78 }
        let before = try #require(HealthEngine.standing(on: Self.today, inputs))
        inputs.series[.sleepScore]?[Self.today] = 20
        let after = try #require(HealthEngine.standing(on: Self.today, inputs))
        let drop = (before.value ?? 0) - (after.value ?? 0), sleep = (before[.sleep]?.value ?? 0) - (after[.sleep]?.value ?? 0)
        #expect(abs(sleep - 3.2) <= 0.1)
        #expect(drop <= 0.4)
        #expect(HealthEngine.history(inputs).today == after)
    }

    @Test("It stands still while the day goes on")
    func stable() throws {
        var inputs = Self.person(60)
        let morning = HealthEngine.standing(on: Self.today, inputs)
        for metric in [MetricID.steps, .stress, .nutrition, .daylight, .mood, .zones23Minutes, .mindfulMinutes] { inputs.series[metric, default: MetricSeries()][Self.today] = 1 }
        inputs.journal["gratitude"]?[Self.today] = 1
        #expect(HealthEngine.standing(on: Self.today, inputs) == morning)
    }

    /// Nobody writes down the glass they didn't have.
    @Test("Two evenings with a glass are two evenings, not seven")
    func dryDays() throws {
        var inputs = Self.person(60, scatter: 0)
        func grams() -> Double? { HealthEngine.standing(on: Self.today, inputs)?[.substances]?.measures.first { $0.metric == .alcohol }?.value }
        #expect(grams() == nil)
        for day in Self.today.lastDays(60) where [2, 5].contains(day.weekday) { inputs.series[.alcohol, default: MetricSeries()][day] = 40 }
        #expect(abs(try #require(grams()) - 80) < 8, "\(grams() ?? 0)")

        let first = Self.today - 40, entries = [first: 20.0, first + 3: 0, Self.today: 10]
        let sparse = AlcoholDays.grams(entries, logged: [first + 30], today: Self.today)
        #expect(sparse[first - 1] == nil && sparse[first + 1] == 0 && sparse[first + 17] == 0 && sparse[first + 18] == nil && sparse[first + 30] == 0)
        #expect(entries.allSatisfy { sparse[$0.key] == $0.value } && sparse[Self.today - 1] == nil)
        #expect(AlcoholDays.grams([Self.today: 10], logged: [], today: Self.today) == [Self.today: 10] && AlcoholDays.grams([:], logged: [first], today: Self.today).isEmpty)
    }

    @Test("A sick day says nothing")
    func sick() throws {
        var inputs = Self.person(60, scatter: 0)
        let before = try #require(HealthEngine.standing(on: Self.today, inputs))
        for day in [Self.today - 5, Self.today - 4] {
            for (metric, value) in [(MetricID.sleepScore, 20.0), (.recovery, 10), (.steps, 300), (.stress, 80)] { inputs.series[metric]?[day] = value }
            inputs.sickDays.insert(day)
        }
        let after = try #require(HealthEngine.standing(on: Self.today, inputs))
        for id in [StandingPartID.sleep, .recovery, .movement, .stress] { #expect(abs((before[id]?.value ?? 0) - (after[id]?.value ?? 9)) < 1e-6, "\(id)") }
    }

    @Test("Never meditated weighs nothing, stopped fades out")
    func practice() {
        var inputs = Self.person(120, scatter: 0)
        func quiet() -> HealthMeasure? { HealthEngine.standing(on: Self.today, inputs)?[.calm]?.measures.first { $0.metric == .mindfulMinutes } }
        #expect(quiet() == nil)
        func practise(until last: DayKey) { inputs.series[.mindfulMinutes] = MetricSeries(Dictionary(uniqueKeysWithValues: last.lastDays(40).map { ($0, 10.0) })) }
        practise(until: Self.today - 1)
        #expect(abs((quiet()?.value ?? 0) - 70) < 25 && (quiet()?.points ?? 0) > 90)
        practise(until: Self.today - 40)
        #expect(quiet() != nil)
        practise(until: Self.today - 57)
        #expect(quiet() == nil)
    }

    @Test("A watch alone needs ten nights and days")
    func firstDays() throws {
        for (count, isThere) in [(5, false), (10, false), (11, true)] {
            var inputs = Self.person(count, scatter: 0, watchOnly: true)
            // The first night belongs to the second day.
            for metric in [MetricID.sleepScore, .recovery, .restingHeartRate] { inputs.series[metric]?[Self.today - (count - 1)] = nil }
            let history = HealthEngine.history(inputs), today = try #require(history.today)
            #expect((today.value != nil) == isThere, "\(count): \(today.pillars.map(\.coverage))")
            #expect(history.daysToGo == (isThere ? nil : 11 - count), "\(count): \(history.daysToGo ?? -1)")
        }
        // A telephone alone is never enough, and nobody hears a wrong promise.
        let steps = HealthInputs(today: Self.today, profile: Profile(birthDay: DayKey("1990-05-04")),
                                 series: [.steps: MetricSeries(Dictionary(uniqueKeysWithValues: Self.today.lastDays(90).map { ($0, 6_000.0) }))])
        #expect(HealthEngine.history(steps).today?.value == nil && HealthEngine.history(steps).daysToGo == nil)
        #expect(HealthEngine.history(HealthInputs(today: Self.today)).today == nil)
    }

    @Test("Strange numbers never get in")
    func nonsense() throws {
        var dice = Dice(state: 99)
        let odd = [Double.nan, .infinity, -.infinity, -1e12, 1e12, -1, 0, 101]
        for round in 0..<60 {
            var inputs = Self.person(20 + round, seed: UInt64(round + 1), scatter: 2)
            for metric in MetricID.healthInputs {
                for _ in 0..<4 { inputs.series[metric, default: MetricSeries()][Self.today - Int(dice.next() * 40)] = odd[Int(dice.next() * 7.99)] }
            }
            for id in HealthJournal.ids { inputs.journal[id, default: [:]][Self.today - Int(dice.next() * 40)] = odd[Int(dice.next() * 7.99)] }
            inputs.blood = [BioBloodValue(marker: "ldl", value: odd[round % 8], day: Self.today - 3)]
            let standing = try #require(HealthEngine.standing(on: Self.today, inputs))
            for value in [standing.value] + standing.pillars.map(\.value) + standing.pillars.flatMap(\.parts).map(\.value) {
                if let value { #expect((0...100).contains(value), "\(round)") }
            }
            #expect(standing.pillars.flatMap(\.parts).allSatisfy { (0...1).contains($0.coverage) && $0.measures.allSatisfy { (0...100).contains($0.points) } })
        }
    }

    @Test("Values that are measured now and then grow old")
    func body() throws {
        var inputs = Self.person(60, scatter: 0)
        inputs.profile.heightCm = 170
        inputs.series[.waist] = MetricSeries([Self.today - 100: 84])
        inputs.series[.weight] = MetricSeries([Self.today - 10: 90])
        inputs.series[.systolic] = MetricSeries([Self.today - 200: 160, Self.today - 20: 122, Self.today - 10: 118, Self.today - 3: 126])
        var part = try #require(HealthEngine.standing(on: Self.today, inputs)?[.bodyValues])
        // The waist says more than the weight.
        #expect(part.measures.map(\.id) == ["waistRatio", "bloodPressure"] && part.coverage == 1)
        #expect(abs((part.measures.first?.value ?? 0) - 84.0 / 170) < 1e-6)
        inputs.answers = BioAnswers([.pregnant: .choice("yes", on: Self.today)])
        part = try #require(HealthEngine.standing(on: Self.today, inputs)?[.bodyValues])
        #expect(part.measures.map(\.id) == ["bloodPressure"])
        inputs.answers = BioAnswers([.medicines: .choices([BioMedicine.betaBlocker.rawValue], on: Self.today)])
        #expect(HealthEngine.standing(on: Self.today, inputs)?[.fitness]?.measures.contains { $0.metric == .restingHeartRate } == false)
        // Muscle is no overweight.
        inputs.series[.waist] = nil
        inputs.series[.bodyFat] = MetricSeries([Self.today - 10: 18])
        #expect(HealthEngine.standing(on: Self.today, inputs)?[.bodyValues]?.measures.first?.points == 100)
    }

    @Test("Stopping never costs points")
    func tobacco() {
        for perDay in [1.0, 3, 8, 20] {
            #expect(HealthEngine.tobacco(BioSmoking(cigarettesPerDay: perDay, yearsSinceQuitting: 0)) >= HealthEngine.tobacco(BioSmoking(cigarettesPerDay: perDay)))
        }
        #expect(HealthEngine.tobacco(BioSmoking()) == 100 && HealthEngine.tobacco(BioSmoking(vaping: .daily)) == 40 && HealthEngine.tobacco(BioSmoking(usesPouches: true)) == 70)
    }

    // MARK: What changed

    @Test("The changes add up to the difference")
    func changes() throws {
        let old = try Self.standing(Self.everything)
        var window = Self.everything
        (window.sleep, window.stress, window.nature, window.people, window.nutrition) = (Known(84), Known(35), nil, Known(2.5), Known(60, 0.4))
        let new = try Self.standing(window), changes = HealthEngine.changes(from: old, to: new)
        #expect(abs(changes.reduce(0) { $0 + $1.points } - ((new.value ?? 0) - (old.value ?? 0))) < 0.001)
        #expect((changes.first { $0.id == .sleep }?.points ?? 0) > 0 && (changes.first { $0.id == .stress }?.points ?? 0) < 0)
        #expect(HealthEngine.changes(from: old, to: old).allSatisfy { abs($0.points) < 1e-9 })
    }

    @Test("It travels to the Mac without its lines")
    func coding() throws {
        var history = HealthEngine.history(Self.person(60))
        history.fitness = FitnessState(day: Self.today, score: 72, change: 4)
        let back = try JSONDecoder().decode(HealthHistory.self, from: JSONEncoder().encode(history))
        #expect(back.standings == history.standings && back.series.isEmpty && back.fitness == history.fitness && back.engine == HealthEngine.version)
        #expect(!HealthHistory.key.hasPrefix("local."))
        #expect(back.change != nil && back.strongestChanges.count <= 13)
    }

    @Test("What the buddy hears")
    func facts() throws {
        var history = HealthEngine.history(Self.person(60))
        history.fitness = FitnessState(day: Self.today, score: 72, change: 4)
        let facts = history.buddyFacts
        #expect(facts.allSatisfy { $0.id.hasPrefix("health.") && $0.isHealthData } && Set(facts.map(\.id)).count == facts.count)
        #expect(["health.total", "health.pillar.body", "health.fitness", "health.part.body.sleep"].allSatisfy { id in facts.contains { $0.id == id } })
        HeraLanguage.$forced.withValue(true) { #expect(facts.first { $0.id == "health.fitness" }?.valueText == "72, Stark, +4 seit deinem Start") }
        #expect(HealthHistory.empty.buddyFacts.isEmpty)
        let waiting = HealthEngine.history(Self.person(6, watchOnly: true)).buddyFacts
        #expect(waiting.contains { $0.id == "health.missing" } && !waiting.contains { $0.id == "health.total" })
    }

    @Test("Every line on a page can be read")
    func texts() throws {
        let standing = try Self.standing(Self.everything)
        for german in [false, true] {
            HeraLanguage.$forced.withValue(german) {
                for measure in standing.pillars.flatMap(\.parts).flatMap(\.measures) where measure.id != "answers" && measure.id != "smoking" && measure.id != "vo2Max" {
                    #expect(measure.valueText?.isEmpty == false, "\(measure.id)")
                }
            }
        }
        HeraLanguage.$forced.withValue(true) {
            #expect(standing[.fitness]?.measures.first { $0.metric == .cardioMinutes }?.valueText == "3h 30m pro Woche")
            #expect(standing[.nature]?.measures.first?.valueText == "1 Tag pro Woche")
            #expect(standing[.connection]?.measures.first?.valueText == "1,5 Tage pro Woche")
        }
    }

    @Test("A score of the day isn't said twice, neither as a text nor as the only line")
    func noNumberTwice() {
        func measure(_ metric: MetricID, _ value: Double, points: Double) -> HealthMeasure {
            HealthMeasure(id: metric.rawValue, title: LocalText("a", "a"), kind: .metric, metric: metric, value: value, points: points, share: 1)
        }
        let nutrition = measure(.nutrition, 83.2, points: 83.2), recovery = measure(.recovery, 83, points: 83), stress = measure(.stress, 12, points: 88), steps = measure(.steps, 8_200, points: 83)
        #expect([nutrition, recovery].allSatisfy { $0.ownText == nil && $0.valueText != nil } && stress.ownText == stress.valueText && steps.ownText == steps.valueText)
        func shown(_ measures: [HealthMeasure]) -> Int {
            StandingPart(id: .nutrition, value: 83.4, coverage: 1, share: 0.1, source: .hera, measures: measures).shownMeasures.count
        }
        // The questionnaire says where the number comes from, so it stays.
        #expect(shown([HealthMeasure(id: "answers", title: LocalText("a", "a"), kind: .answer, points: 83.4, share: 1)]) == 1)
        #expect(shown([nutrition]) == 0 && shown([recovery]) == 0 && shown([steps]) == 1 && shown([nutrition, recovery]) == 2)
    }
}
