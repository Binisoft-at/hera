import Foundation
import HeraBase
import Testing
@testable import HeraSleep

@Suite("Nutrition score")
struct NutritionTests {
    static let day = DayKey(year: 2026, month: 11, day: 22)
    static let man = Profile(birthDay: DayKey(year: 1990, month: 1, day: 1), sex: .male, heightCm: 180, weightKg: 80)

    /// N1: a good day with everything known.
    static func good() -> NutritionInput {
        NutritionInput(day: day, totals: [.calories: 2_400, .protein: 128, .carbs: 290, .fat: 80, .fiber: 31, .saturatedFat: 27, .sodium: 2_900],
                       log: .closed, profile: man, targets: NutritionTargets(calories: 2_500), workoutHours: 1,
                       strengthSessionsPerWeek: 3, freeSugar: 36, unsaturatedFat: 58,
                       pattern: FoodPattern(loggedDays: 7, vegetableGrams: 210, fruitGrams: 150, wholeGrainGrams: 60,
                                            nutLegumeServings: 0.6, redMeatServings: 0.5, differentPlants: 22))
    }

    /// N2: a poor day, with the label values only.
    static func poor() -> NutritionInput {
        NutritionInput(day: day, totals: [.calories: 3_100, .protein: 95, .fiber: 16, .sugar: 165, .saturatedFat: 52, .sodium: 4_800, .alcohol: 40],
                       log: .closed, profile: man, targets: NutritionTargets(calories: 2_500), strengthSessionsPerWeek: 3,
                       unsaturatedFat: 60)
    }

    private func check(_ day: NutritionDay, _ expected: [NutritionPart: Double], location: SourceLocation = #_sourceLocation) {
        for (part, value) in expected {
            #expect(abs((day.quality(part) ?? -1) - value) < 0.006, "\(part)", sourceLocation: location)
        }
    }

    @Test func aGoodDay() {
        let day = NutritionEngine.day(Self.good())
        #expect(day.score.rounded == 89 && abs((day.score.value ?? 0) - 88.89) < 0.005 && day.coverage == 100)
        #expect(day.score.state == .ready && day.score.confidence == .high && day.log == .complete && day.band == .excellent)
        check(day, [.energy: 100, .protein: 100, .fibre: 100, .sugar: 95, .saturatedFat: 73.44, .fatQuality: 72.93, .sodium: 100,
                    .vegetables: 87.5, .fruit: 93.75, .wholeGrains: 66.67, .nutsLegumes: 60, .redMeat: 66.67, .diversity: 68])
    }

    @Test func aPoorDay() {
        let day = NutritionEngine.day(Self.poor())
        #expect(day.score.rounded == 33 && day.alcoholPoints == 12 && day.coverage == 65 && day.usesTotalSugar)
        #expect(abs((day.score.value ?? 0) + 12 - 44.58) < 0.005)
        check(day, [.energy: 53.33, .protein: 74.22, .fibre: 22.75, .sugar: 81.72, .saturatedFat: 11.29, .fatQuality: 0, .sodium: 50.18])
        #expect(day.band == .needsWork && day.score.state == .ready)
        #expect(day.driver(.vegetables)?.isAvailable == false)
        #expect(day.score.drivers.last?.id == NutritionEngine.alcoholDriver && day.score.drivers.last?.effect == -12)
    }

    @Test func aRunningDay() {
        let input = NutritionInput(day: Self.day, totals: [.calories: 1_200, .protein: 60, .fiber: 16, .saturatedFat: 11, .sodium: 1_300],
                                   log: .running, profile: Self.man, targets: NutritionTargets(calories: 2_500), strengthSessionsPerWeek: 3,
                                   freeSugar: 12, unsaturatedFat: 26, pattern: FoodPattern(loggedDays: 7, vegetableGrams: 240, fruitGrams: 160))
        let day = NutritionEngine.day(input)
        #expect(day.score.rounded == 99 && abs((day.score.value ?? 0) - 98.80) < 0.005 && day.coverage == 56)
        #expect(day.score.state == .provisional && day.log == .soFar && day.score.confidence == .low)
        #expect(day.quality(.energy) == nil && day.quality(.protein) == nil)
        #expect(day.headline.contains("so far"))
        #expect(day.metrics[.netEnergy] == nil)
    }

    @Test func theLabelValuesAloneAreEnoughForARunningDay() {
        // 35 points: fibre, sugar at half weight, saturated fat, sodium.
        var input = Self.poor()
        input.unsaturatedFat = nil
        input.log = .running
        let day = NutritionEngine.day(input)
        #expect(day.coverage == 35 && day.score.value != nil && day.score.state == .provisional)
        input.totals[.fiber] = nil
        let less = NutritionEngine.day(input)
        #expect(less.score.value == nil && less.score.state == .tooEarly(have: 21, need: 30) && less.log == .fewNutrients)
    }

    @Test func tooLittleToJudge() {
        var input = Self.good()
        input.totals = [.calories: 700]
        input.freeSugar = nil
        input.pattern = nil
        input.log = .running
        var day = NutritionEngine.day(input)
        #expect(day.score.value == nil && day.log == .started && day.score.state == .tooEarly(have: 700, need: 834))
        #expect(day.headline.contains("700") && day.headline.contains("833"))
        input.totals = [.calories: 2_400, .protein: 120]
        input.log = .closed
        day = NutritionEngine.day(input)
        #expect(day.coverage == 26 && day.score.value == nil && day.log == .fewNutrients)
        #expect(day.score.state == .tooEarly(have: 26, need: 40) && day.score.drivers.isEmpty)
    }

    @Test func noFoodIsNoData() {
        for totals in [[:], [.calories: 0], [.water: 1_500], [.calories: -200], [.calories: .nan], [.protein: 0, .carbs: 0, .fat: 0]] as [[MetricID: Double]] {
            for log in FoodDay.allCases {
                let day = NutritionEngine.day(NutritionInput(day: Self.day, totals: totals, log: log, profile: Self.man))
                #expect(day.score == .missing(.nutrition, .noFoodLogged, engine: NutritionEngine.version) || log == .markedIncomplete)
                #expect(day.log == .noFood && day.calories == nil && day.netEnergy == nil && day.metrics[.nutrition] == nil)
            }
        }
        let water = NutritionEngine.day(NutritionInput(day: Self.day, totals: [.water: 1_500], log: .over, profile: Self.man))
        #expect(water.metrics == [.water: 1_500])
    }

    @Test func aHalfLoggedDayIsRecognised() {
        // A usual day of 2,700 kcal: under 1,620 kcal something is missing.
        var input = Self.good()
        input.log = .over
        input.earlierExpenditure = Array(repeating: 2_700, count: 20)
        input.totals[.basalEnergy] = 1_900
        input.totals[.activeEnergy] = 800
        input.totals[.calories] = 1_619
        var day = NutritionEngine.day(input)
        #expect(day.log == .halfLogged && day.score.value == nil && day.score.state == .tooEarly(have: 1_619, need: 1_620))
        #expect(day.netEnergy == -1_081 && !day.isNetEnergyFinal && day.metrics[.netEnergy] == nil && day.metrics[.macroBalance] == nil)
        #expect(day.metrics[.calories] == 1_619 && day.metrics[.totalEnergy] == 2_700)
        input.totals[.calories] = 1_620
        day = NutritionEngine.day(input)
        #expect(day.log == .complete && day.score.value != nil && day.metrics[.netEnergy] == -1_080)
        // The person knows better.
        input.totals[.calories] = 1_300
        input.log = .closed
        #expect(NutritionEngine.day(input).log == .complete)
        input.totals[.calories] = 2_400
        input.log = .markedIncomplete
        day = NutritionEngine.day(input)
        #expect(day.log == .halfLogged && day.score.value == nil && day.headline.contains("marked"))
    }

    /// Closed in the evening: all the food is known, but the body goes on burning energy until midnight.
    @Test func aDayClosedBeforeMidnightIsNoFinalBalance() {
        var input = Self.good()
        input.isToday = true
        input.totals[.basalEnergy] = 1_300
        input.totals[.activeEnergy] = 400
        let day = NutritionEngine.day(input)
        #expect(day.log == .complete && day.score.value != nil && !day.isOver && !day.isNetEnergyFinal)
        #expect(day.metrics[.netEnergy] == nil && day.metrics[.calories] == 2_400)
        #expect(day.usualExpenditure != 1_700, "half a day isn't a usual day")
        input.earlierExpenditure = Array(repeating: 2_700, count: 14)
        #expect(NutritionEngine.day(input).usualExpenditure == 2_700)
        input.isToday = false
        #expect(NutritionEngine.day(input).metrics[.netEnergy] == 700)
    }

    /// 3,000 kcal burned, 1,700 planned: the plan is less than 60 % of a usual day, and keeping to it is no half day.
    @Test func eatingTheTargetIsAWholeDay() {
        var input = Self.good()
        input.log = .over
        input.targets.calories = 1_700
        input.earlierExpenditure = Array(repeating: 3_000, count: 14)
        input.totals[.calories] = 1_700
        var day = NutritionEngine.day(input)
        #expect(day.log == .complete && day.quality(.energy) == 100)
        input.totals[.calories] = 1_530
        #expect(NutritionEngine.day(input).log == .complete)
        input.totals[.calories] = 1_529
        day = NutritionEngine.day(input)
        #expect(day.log == .halfLogged && day.score.state == .tooEarly(have: 1_529, need: 1_530))
    }

    @Test func foodWithoutCaloriesIsNotNoFood() {
        let day = NutritionEngine.day(NutritionInput(day: Self.day, totals: [.protein: 60, .fiber: 9], log: .over, profile: Self.man))
        #expect(day.log == .noCalories && day.score.state == .noData(.noCalories) && day.calories == nil && day.netEnergy == nil)
        #expect(day.metrics[.protein] == 60 && day.metrics[.nutrition] == nil)
        #expect(day.headline.contains("no calories"))
        HeraLanguage.$forced.withValue(true) { #expect(day.headline.contains("fehlen die Kalorien")) }
    }

    @Test func alcoholHasEnergyToo() {
        let day = NutritionEngine.day(NutritionInput(day: Self.day, totals: [.protein: 100, .carbs: 200, .fat: 70, .alcohol: 40], log: .over, profile: Self.man))
        #expect(day.calories == 2_110, "1,830 from the macros and 280 from the alcohol")
    }

    @Test func energyAndMacros() throws {
        let day = NutritionEngine.day(Self.good())
        #expect(day.macros.proteinTarget == 128)
        #expect(abs((day.macros.fatTarget ?? 0) - 83.33) < 0.01 && abs((day.macros.carbsTarget ?? 0) - 309.5) < 0.01)
        // Split 21/48/30 percent against 20/50/30.
        let shares = try #require(day.macros.shares)
        #expect(abs(shares.protein + shares.carbs + shares.fat - 100) < 1e-9)
        #expect((day.macros.balance ?? 0) > 95)
        #expect(MacroSplit(protein: 125, carbs: 375, fat: 0, proteinTarget: 125, carbsTarget: 375, fatTarget: 0).balance == 100)
        // Ten points more protein, ten fewer carbs.
        #expect(abs((MacroSplit(protein: 30, carbs: 40, fat: 120.0 / 9, proteinTarget: 20, carbsTarget: 50, fatTarget: 120.0 / 9).balance ?? 0) - 80) < 1e-9)
        #expect(MacroSplit(protein: 100, carbs: 0, fat: 0, proteinTarget: 0, carbsTarget: 100, fatTarget: 0).balance == 0)
        #expect(MacroSplit(protein: 100, carbs: 200, proteinTarget: 1, carbsTarget: 1, fatTarget: 1).balance == nil)
        #expect(MacroSplit(protein: 0, carbs: 0, fat: 0, proteinTarget: 1, carbsTarget: 1, fatTarget: 1).balance == nil)
    }

    @Test func theTargetComesFromWhatIsKnown() {
        var input = NutritionInput(day: Self.day, totals: [.calories: 2_000], log: .running, profile: Profile())
        #expect(NutritionEngine.day(input).calorieTarget == nil)
        // The first days: a formula from the body, then the few days there are, then two weeks.
        input.profile = Self.man
        #expect(NutritionEngine.day(input).calorieTarget == (800 + 1_125 - 180 + 5) * 1.4)
        input.profile.sex = nil
        #expect(NutritionEngine.day(input).calorieTarget == (800 + 1_125 - 180 - 78) * 1.4)
        input.earlierExpenditure = [2_600, 2_800]
        #expect(NutritionEngine.day(input).calorieTarget == 2_700)
        input.earlierExpenditure = [9_999] + Array(repeating: 2_500, count: 14)
        input.targets.calorieChange = -500
        #expect(NutritionEngine.day(input).calorieTarget == 2_000 && NutritionEngine.day(input).usualExpenditure == 2_500)
        input.targets.calorieChange = -5_000
        #expect(NutritionEngine.day(input).calorieTarget == 1_000)
        input.targets.calories = 2_200
        #expect(NutritionEngine.day(input).calorieTarget == 2_200)
    }

    @Test func caloriesFromMacros() {
        let day = NutritionEngine.day(NutritionInput(day: Self.day, totals: [.protein: 100, .carbs: 250, .fat: 70, .fiber: 25, .sugar: 60, .saturatedFat: 20, .sodium: 2_000],
                                                     log: .closed, profile: Self.man))
        #expect(day.calories == 2_030 && day.caloriesFromMacros && day.score.value != nil)
    }

    @Test func proteinWithoutAWeightAndWithALotOfWeight() {
        var input = Self.good()
        input.profile = Profile()
        #expect(NutritionEngine.day(input).quality(.protein) == nil)
        #expect(NutritionEngine.day(input).score.state == .partial(missing: ["protein"]))
        input.targets.protein = 256
        #expect(NutritionEngine.day(input).quality(.protein) == 50)
        // 130 kg at 1.80 m: 81 kg plus a quarter of the other 49.
        input.profile = Profile(heightCm: 180, weightKg: 130)
        #expect(NutritionEngine.day(input).proteinWeight == 93.25)
        input.profile = Profile(heightCm: 180, weightKg: 97)
        #expect(NutritionEngine.day(input).proteinWeight == 97)
    }

    @Test func nutrientsKnownForMostOfTheFood() {
        var input = Self.good()
        let full = NutritionEngine.day(input)
        input.totals[.fiber] = 31 * 0.8
        input.knownShare = [.fiber: 0.8]
        #expect(NutritionEngine.day(input).quality(.fibre) == full.quality(.fibre))
        input.knownShare = [.fiber: 0.79]
        #expect(NutritionEngine.day(input).quality(.fibre) == nil)
        #expect(NutritionEngine.day(input).score.state == .partial(missing: ["fibre"]))
    }

    @Test func partsCanBeSwitchedOff() {
        var input = Self.good()
        input.switchedOff = [.redMeat, .diversity, .sodium]
        let day = NutritionEngine.day(input)
        #expect(day.coverage == 83 && day.score.state == .ready && day.quality(.redMeat) == nil)
        #expect(abs(day.score.drivers.reduce(0) { $0 + $1.weight } - 1) < 1e-9)
    }

    @Test func aPatternNeedsThreeDays() {
        var input = Self.good()
        input.pattern?.loggedDays = 2
        #expect(NutritionEngine.day(input).quality(.vegetables) == nil && NutritionEngine.day(input).coverage == 70)
    }

    @Test func waterCaffeineAndTheClockDontCount() {
        var input = Self.good()
        let score = NutritionEngine.day(input).score
        input.totals[.water] = 300
        input.totals[.caffeine] = 900
        #expect(NutritionEngine.day(input).score == score)
        #expect(NutritionEngine.day(input).waterText == "0.3\u{00A0}/\u{00A0}2.5\u{00A0}l")
    }

    private struct Golden: Decodable {
        var kcal, target, weight, proteinTarget: Double
        var protein, fibre, freeSugar, totalSugar, saturated, unsaturated, sodium: Double?
        var vegetables, fruit, wholeGrains, nuts, meat, plants: Double?
        var workoutHours, alcohol: Double
        var male, final: Bool
        var raw, coverage: Double?
        var score: Int?
    }

    /// 120 made-up days, worked out with the reference script of the research.
    @Test func referenceDays() throws {
        let url = try #require(Bundle.module.url(forResource: "nutrition-golden", withExtension: "json", subdirectory: "Fixtures"))
        let days = try JSONDecoder().decode([Golden].self, from: Data(contentsOf: url))
        #expect(days.count == 120)
        for (index, golden) in days.enumerated() {
            var totals: [MetricID: Double] = [.calories: golden.kcal, .alcohol: golden.alcohol]
            totals[.protein] = golden.protein
            totals[.fiber] = golden.fibre
            totals[.sugar] = golden.totalSugar
            totals[.saturatedFat] = golden.saturated
            totals[.sodium] = golden.sodium
            let day = NutritionEngine.day(NutritionInput(
                day: Self.day, totals: totals, log: golden.final ? .closed : .running,
                profile: Profile(sex: golden.male ? .male : .female, weightKg: golden.weight),
                targets: NutritionTargets(calories: golden.target, protein: golden.proteinTarget * golden.weight),
                workoutHours: golden.workoutHours, freeSugar: golden.freeSugar, unsaturatedFat: golden.unsaturated,
                pattern: FoodPattern(loggedDays: 7, vegetableGrams: golden.vegetables, fruitGrams: golden.fruit,
                                     wholeGrainGrams: golden.wholeGrains, nutLegumeServings: golden.nuts,
                                     redMeatServings: golden.meat, differentPlants: golden.plants)))
            #expect(day.score.rounded == golden.score, "day \(index)")
            if let raw = golden.raw, let value = day.score.value, value > 0 {
                #expect(abs(value + day.alcoholPoints - raw) < 0.006 && day.coverage == golden.coverage, "day \(index)")
            }
        }
    }

    @Test func anythingGoesInAndNothingBreaks() {
        var random = TestRandom(11)
        let odd: [Double] = [0, -1, .nan, .infinity, -.infinity, 1e300, 1e-300, 5, 80, 2_000]
        func value() -> Double { odd.randomElement(using: &random)! }
        for _ in 0..<3_000 {
            var totals: [MetricID: Double] = [:]
            for id in [MetricID.calories, .protein, .carbs, .fat, .saturatedFat, .fiber, .sugar, .sodium, .water, .alcohol, .basalEnergy, .activeEnergy]
            where Bool.random(using: &random) { totals[id] = value() }
            let input = NutritionInput(
                day: Self.day, totals: totals, log: FoodDay.allCases.randomElement(using: &random)!,
                profile: Profile(birthDay: Self.day - 9_000, sex: nil, heightCm: value(), weightKg: value()),
                targets: NutritionTargets(calories: value(), protein: value(), carbs: value(), fat: value(), water: value(), calorieChange: value()),
                earlierExpenditure: (0..<9).map { _ in value() }, workoutHours: value(), strengthSessionsPerWeek: value(),
                maximumTemperature: value(), freeSugar: value(), unsaturatedFat: value(),
                pattern: FoodPattern(loggedDays: 4, vegetableGrams: value(), fruitGrams: value(), redMeatServings: value()),
                knownShare: [.fiber: value(), .sodium: value()])
            let day = NutritionEngine.day(input)
            if let score = day.score.value { #expect((0...100).contains(score)) }
            #expect(day.score.value != nil || !day.score.state.hasNumber)
            #expect((1_500...4_500).contains(day.waterTarget) || input.targets.water == day.waterTarget)
            #expect(!day.headline.isEmpty && NutritionPart.allCases.allSatisfy { !day.text(for: $0).explanation.isEmpty })
            #expect(!day.netEnergyText.isEmpty && !day.waterText.isEmpty)
        }
    }

    @Test func driversExplainTheScore() throws {
        for input in [Self.good(), Self.poor()] {
            let day = NutritionEngine.day(input)
            let sum = 100 + day.score.drivers.reduce(0) { $0 + $1.effect }
            #expect(abs(sum - (try #require(day.score.value))) < 1e-9)
        }
    }

    @Test func moreFibreNeverHurtsAndMoreSaltNeverHelps() throws {
        var last = -1.0
        for fibre in stride(from: 0.0, through: 60, by: 5) {
            var input = Self.good()
            input.totals[.fiber] = fibre
            let value = try #require(NutritionEngine.day(input).score.value)
            #expect(value >= last)
            last = value
        }
        last = 101
        for sodium in stride(from: 0.0, through: 9_000, by: 500) {
            var input = Self.good()
            input.totals[.sodium] = sodium
            let value = try #require(NutritionEngine.day(input).score.value)
            #expect(value <= last)
            last = value
        }
    }

    @Test func savedAndReadAgain() throws {
        for input in [Self.good(), Self.poor()] {
            let day = NutritionEngine.day(input)
            #expect(try JSONDecoder().decode(NutritionDay.self, from: JSONEncoder().encode(day)) == day)
        }
    }

    @Test func water() {
        #expect(Hydration.target(sex: .male) == 2_000)
        #expect(Hydration.target(sex: .male, workoutHours: 1.5, maximumTemperature: 30) == 3_000)
        #expect(Hydration.target(sex: .female, workoutHours: 0.75) == 2_000)
        #expect(Hydration.target(sex: nil) == 1_800 && Hydration.target(sex: .female, maximumTemperature: 27.9) == 1_600)
        #expect(Hydration.target(sex: .male, workoutHours: 40) == 4_500 && Hydration.target(sex: .male, workoutHours: .nan) == 2_000)
        #expect(Hydration.target(sex: .male, workoutHours: -3) == 2_000)
    }
}
