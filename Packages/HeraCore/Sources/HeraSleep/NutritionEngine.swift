import Foundation
import HeraBase

/// The nutrition score: how good the food was, not how much of it. Nutrients are judged per 1,000 kcal or as a share
/// of the energy, so half a day can already be judged. Water, caffeine and glucose have their own cards and never count;
/// alcohol only takes a few points off.
public enum NutritionEngine {
    public static let version = "nutrition.v1"
    /// Extra driver, so the list adds up to the score. It has no weight.
    public static let alcoholDriver = "alcohol"

    /// Fewer known points say too little about a day. A running day can only judge 74 of the 100 points, so it needs the
    /// same share of those; otherwise the label values alone (35 points) would never give a score before the evening.
    static let minimumCoverage = 40.0
    static let minimumCoverageSoFar = 30.0
    /// Today's score starts at a third of the target (Bevel's rule).
    static let startShare = 1.0 / 3
    /// Less than 60 percent of a usual day's energy means something wasn't logged. Without this line forgetting
    /// meals would be rewarded.
    static let completeShare = 0.6
    /// Within ten percent of the target the energy part gives all its points, so that much is always a whole day, also with a
    /// target far below the usual energy.
    static let onTargetShare = 0.9
    /// The reference adult of EU food labels, for people without a target and without energy data.
    static let referenceCalories = 2_000.0
    /// 0.8 g per kg is the recommended minimum for adults.
    static let minimumProtein = 0.8

    public static func day(_ input: NutritionInput) -> NutritionDay {
        let facts = Facts(input)
        guard let calories = facts.calories else { return result(input, facts, facts.hasFood ? .noCalories : .noFood, needed: nil) }
        let target = facts.target ?? referenceCalories
        let started = target * startShare
        let complete = min((facts.usualExpenditure ?? target) * completeShare, target * onTargetShare)

        switch input.log {
        case .markedIncomplete:
            return result(input, facts, .halfLogged, needed: complete)
        case .running:
            guard calories >= started else { return result(input, facts, .started, needed: started) }
            return result(input, facts, .soFar, needed: nil)
        case .over:
            guard calories >= max(started, complete) else { return result(input, facts, .halfLogged, needed: max(started, complete)) }
            return result(input, facts, .complete, needed: nil)
        case .closed:
            guard calories >= started else { return result(input, facts, .halfLogged, needed: started) }
            return result(input, facts, .complete, needed: nil)
        }
    }

    // MARK: Numbers of the day

    private static let foodMetrics: [MetricID] = [.calories, .protein, .carbs, .fat, .saturatedFat, .fiber, .sugar, .sodium,
                                                  .potassium, .water, .caffeine, .alcohol]

    /// The input with everything unusable taken out.
    private struct Facts {
        var intake: [MetricID: Double] = [:]
        var calories: Double? { intake[.calories] }
        var caloriesFromMacros = false
        /// Something with nutrients was eaten. Water, coffee and minerals are no food.
        var hasFood: Bool {
            [.protein, .carbs, .fat, .saturatedFat, .fiber, .sugar].contains { (intake[$0] ?? 0) > 0 }
        }
        var expenditure: Double?
        var usualExpenditure: Double?
        var target: Double?
        var macros = MacroSplit()
        var proteinWeight: Double?
        /// Grams per kilogram. nil without a weight.
        var proteinPerKilogram: Double?
        private let input: NutritionInput

        init(_ input: NutritionInput) {
            self.input = input
            for id in foodMetrics { intake[id] = Self.usable(input.totals[id]) }
            macros.protein = intake[.protein]
            macros.carbs = intake[.carbs]
            macros.fat = intake[.fat]
            // Zero kcal is an empty log and not a fast; nobody logs a fast.
            intake[.calories] = Self.positive(intake[.calories])
            if intake[.calories] == nil, let protein = macros.protein, let carbs = macros.carbs, let fat = macros.fat {
                let energy = 4 * protein + 4 * carbs + 9 * fat + 7 * (intake[.alcohol] ?? 0)
                if energy > 0 { (intake[.calories], caloriesFromMacros) = (energy, true) }
            }
            if let basal = Self.positive(input.totals[.basalEnergy]) {
                expenditure = basal + (Self.usable(input.totals[.activeEnergy]) ?? 0)
            }
            usualExpenditure = Self.usualExpenditure(input, today: expenditure)
            target = Self.positive(input.targets.calories) ?? usualExpenditure.map {
                // No target below what the food labels' reference would call half a day.
                max($0 + (input.targets.calorieChange.isFinite ? input.targets.calorieChange : 0), 1_000)
            }

            proteinWeight = Self.proteinWeight(input.profile)
            let ownTarget = Self.positive(input.targets.protein)
            // 1.6 g per kg is where more protein stopped adding muscle in strength training (Morton 2018); 1.2 suits
            // active people without it.
            let perKilogram = input.strengthSessionsPerWeek >= 2 ? 1.6 : 1.2
            macros.proteinTarget = ownTarget ?? proteinWeight.map { $0 * perKilogram }
            if let proteinWeight { proteinPerKilogram = ownTarget.map { $0 / proteinWeight } ?? perKilogram }
            if let target, let protein = macros.proteinTarget {
                // 30 percent fat is the upper end of the WHO advice; carbs get the rest.
                let fat = Self.positive(input.targets.fat) ?? 0.3 * target / 9
                macros.fatTarget = fat
                macros.carbsTarget = Self.positive(input.targets.carbs) ?? max(0, (target - 4 * protein - 9 * fat) / 4)
            }
        }

        static func usable(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        static func positive(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }

        /// A nutrient's grams for the whole day, taken from the foods that carry it.
        func nutrient(_ id: MetricID, _ value: Double? = nil) -> Double? {
            guard let amount = Self.usable(value ?? input.totals[id]) else { return nil }
            guard let share = input.knownShare[id] else { return amount }
            // With less than 80 percent of the energy covered, the rest could be anything.
            return share >= 0.8 ? amount / min(share, 1) : nil
        }

        /// Mean of the last 14 complete days from seven days on, otherwise the best guess there is.
        private static func usualExpenditure(_ input: NutritionInput, today: Double?) -> Double? {
            let earlier = input.earlierExpenditure.compactMap(positive).suffix(14)
            if earlier.count >= 7 { return Stats.mean(Array(earlier)) }
            if input.isDayOver, let today { return today }
            return Stats.mean(Array(earlier)) ?? formula(input)
        }

        /// Mifflin-St Jeor times 1.4, a day with little sport. Only until there is a first day of energy data.
        private static func formula(_ input: NutritionInput) -> Double? {
            guard let kilograms = positive(input.profile.weightKg), let height = positive(input.profile.heightCm),
                  let age = input.profile.age(on: input.day) else { return nil }
            // Without a sex: the middle of the two constants (+5 and −161).
            let constant = input.profile.sex.map { $0 == .male ? 5.0 : -161 } ?? -78
            return positive((10 * kilograms + 6.25 * height - 5 * Double(age) + constant) * 1.4)
        }

        /// Fat tissue needs little protein: above a BMI of 30 the weight at BMI 25 plus a quarter of the rest counts.
        private static func proteinWeight(_ profile: Profile) -> Double? {
            guard let kilograms = positive(profile.weightKg) else { return nil }
            guard let height = positive(profile.heightCm), kilograms / (height / 100 * height / 100) > 30 else { return kilograms }
            let healthy = 25 * height / 100 * height / 100
            return healthy + 0.25 * (kilograms - healthy)
        }
    }

    // MARK: Parts

    private static func curve(_ x: Double, _ anchors: [(x: Double, y: Double)]) -> Double { Stats.interpolate(x, anchors) ?? 0 }

    /// 0…100 for every part that can be judged, and its weight.
    private static func parts(_ input: NutritionInput, _ facts: Facts, whole: Bool)
        -> (values: [NutritionPart: (quality: Double, weight: Double)], usesTotalSugar: Bool) {
        guard let calories = facts.calories else { return ([:], false) }
        let thousands = calories / 1_000
        var found: [NutritionPart: Double] = [:]
        var usesTotalSugar = false

        // Half a day says nothing about energy and protein.
        if whole {
            if let target = facts.target {
                // Wide on purpose: food logs and watches are both off by about ten percent.
                found[.energy] = curve(abs(calories - target) / target, [(0.10, 100), (0.40, 0)])
            }
            if let protein = facts.nutrient(.protein) { found[.protein] = proteinQuality(protein, facts) }
        }
        if let fibre = facts.nutrient(.fiber) {
            // WHO and EFSA: 25 g a day, at 2,000 kcal.
            found[.fibre] = curve(fibre / thousands, [(3, 0), (12.5, 100)])
        }
        if let free = facts.nutrient(.sugar, input.freeSugar), input.freeSugar != nil {
            // WHO: under 10 percent of the energy, better under 5. Zero points as in HEI-2020.
            found[.sugar] = curve(400 * free / calories, [(5, 100), (10, 75), (26, 0)])
        } else if let sugar = facts.nutrient(.sugar) {
            // 18 percent is the reference on EU labels: 90 g at 2,000 kcal, fruit and milk included.
            found[.sugar] = curve(400 * sugar / calories, [(18, 100), (36, 0)])
            usesTotalSugar = true
        }
        if let saturated = facts.nutrient(.saturatedFat) {
            // HEI-2020.
            found[.saturatedFat] = curve(900 * saturated / calories, [(8, 100), (16, 0)])
            if let unsaturated = Facts.usable(input.unsaturatedFat), saturated > 0 || unsaturated > 0 {
                // HEI-2020's ratio of unsaturated to saturated fat.
                found[.fatQuality] = saturated <= 0 ? 100 : curve(unsaturated / saturated, [(1.2, 0), (2.5, 100)])
            }
        }
        if let sodium = facts.nutrient(.sodium) {
            // HEI-2020. An hour of training costs about 460 mg in sweat; more than two hours aren't credited.
            let sweat = 460 * Stats.clamp(input.workoutHours.isFinite ? input.workoutHours : 0, 0, 2)
            found[.sodium] = curve(max(0, sodium - sweat) / thousands, [(1_100, 100), (2_000, 0)])
        }
        if let pattern = input.pattern, pattern.loggedDays >= 3 {
            func add(_ part: NutritionPart, _ value: Double?, _ anchors: [(x: Double, y: Double)]) {
                if let value = Facts.usable(value) { found[part] = curve(value, anchors) }
            }
            // WHO: 400 g of vegetables and fruit, split 240 to 160.
            add(.vegetables, pattern.vegetableGrams, [(0, 0), (240, 100)])
            add(.fruit, pattern.fruitGrams, [(0, 0), (160, 100)])
            // AHEI-2010: 90 g for men, 75 g for women; without a sex the higher one.
            add(.wholeGrains, pattern.wholeGrainGrams, [(0, 0), (input.profile.sex == .female ? 75 : 90, 100)])
            add(.nutsLegumes, pattern.nutLegumeServings, [(0, 0), (1, 100)])
            add(.redMeat, pattern.redMeatServings, [(0, 100), (1.5, 0)])
            // The "30 plants a week" idea of the American Gut Project; it has little weight.
            add(.diversity, pattern.differentPlants, [(5, 0), (30, 100)])
        }

        var result: [NutritionPart: (quality: Double, weight: Double)] = [:]
        for (part, quality) in found where !input.switchedOff.contains(part) {
            // Total sugar says less than free sugar, so it counts half.
            result[part] = (quality, part == .sugar && usesTotalSugar ? part.weight / 2 : part.weight)
        }
        return (result, usesTotalSugar && result[.sugar] != nil)
    }

    private static func proteinQuality(_ protein: Double, _ facts: Facts) -> Double? {
        guard let weight = facts.proteinWeight, let goal = facts.proteinPerKilogram else {
            // Without a weight only an own target can be judged, with the proportions of the usual curve.
            return facts.macros.proteinTarget.map { curve(protein / $0, [(0.25, 0), (0.5, 50), (1, 100)]) }
        }
        // More than the target costs nothing. An own target below the minimum is respected.
        guard goal > minimumProtein else { return curve(protein / weight, [(goal / 2, 0), (goal, 100)]) }
        return curve(protein / weight, [(0.4, 0), (minimumProtein, 50), (goal, 100)])
    }

    // MARK: Result

    private static func result(_ input: NutritionInput, _ facts: Facts, _ state: FoodLogState, needed: Double?) -> NutritionDay {
        let isJudged = state == .soFar || state == .complete
        let (parts, usesTotalSugar) = isJudged ? parts(input, facts, whole: state == .complete) : ([:], false)
        let coverage = parts.values.reduce(0) { $0 + $1.weight }
        let hasScore = isJudged && coverage >= (state == .soFar ? minimumCoverageSoFar : minimumCoverage)
        // More than 50 g don't take off more: the score is about food.
        let alcoholPoints = hasScore ? min(15, 0.3 * (facts.intake[.alcohol] ?? 0)) : 0
        let log: FoodLogState = isJudged && !hasScore ? .fewNutrients : state

        return NutritionDay(
            day: input.day, log: log, isOver: input.isDayOver,
            score: score(input, facts, log: log, parts: parts, coverage: coverage, hasScore: hasScore,
                         alcoholPoints: alcoholPoints, needed: needed),
            intake: facts.intake, calorieTarget: facts.target, usualExpenditure: facts.usualExpenditure,
            expenditure: facts.expenditure, neededCalories: needed, macros: facts.macros, proteinWeight: facts.proteinWeight,
            alcoholPoints: alcoholPoints,
            waterTarget: Facts.positive(input.targets.water) ?? Hydration.target(sex: input.profile.sex, workoutHours: input.workoutHours,
                                                                                 maximumTemperature: input.maximumTemperature),
            usesTotalSugar: usesTotalSugar, caloriesFromMacros: facts.caloriesFromMacros, coverage: coverage)
    }

    private static func score(_ input: NutritionInput, _ facts: Facts, log: FoodLogState,
                              parts: [NutritionPart: (quality: Double, weight: Double)], coverage: Double, hasScore: Bool,
                              alcoholPoints: Double, needed: Double?) -> ScoreResult {
        guard log != .noFood else { return .missing(.nutrition, .noFoodLogged, engine: version) }
        guard log != .noCalories else { return .missing(.nutrition, .noCalories, engine: version) }
        guard hasScore else {
            // Progress towards a score: kcal logged of kcal needed, or known points of the 40 needed.
            let state: ScoreState = needed.map { .tooEarly(have: whole(facts.calories ?? 0), need: whole($0.rounded(.up))) }
                ?? .tooEarly(have: whole(coverage), need: whole(input.log == .running ? minimumCoverageSoFar : minimumCoverage))
            return ScoreResult(kind: .nutrition, value: nil, state: state, confidence: .low, engine: version)
        }
        var drivers = NutritionPart.allCases.map { part -> ScoreDriver in
            let amount = value(of: part, input, facts)
            guard let known = parts[part] else {
                return ScoreDriver(id: part.rawValue, metric: part.metric, value: amount, isAvailable: false)
            }
            let weight = known.weight / coverage
            return ScoreDriver(id: part.rawValue, metric: part.metric, value: amount,
                               effect: -(100 - known.quality) * weight, weight: weight)
        }
        if let alcohol = facts.intake[.alcohol], alcohol > 0 {
            drivers.append(ScoreDriver(id: alcoholDriver, metric: .alcohol, value: alcohol, effect: -alcoholPoints))
        }
        let raw = NutritionPart.allCases.compactMap { parts[$0] }.reduce(0) { $0 + $1.weight * $1.quality } / coverage
        let missing = NutritionPart.allCases.filter { $0.isNutrient && parts[$0] == nil && !input.switchedOff.contains($0) }
        let state: ScoreState = log == .soFar ? .provisional : missing.isEmpty ? .ready : .partial(missing: missing.map(\.rawValue))
        // The nutrients of a usual label are worth 61 of 100 points; high needs some of the food groups too.
        let confidence: Confidence = log == .soFar || coverage < 50 ? .low : coverage < 75 ? .medium : .high
        return ScoreResult(kind: .nutrition, value: Stats.clamp(raw - alcoholPoints, 0, 100), state: state, drivers: drivers,
                           confidence: confidence, engine: version)
    }

    /// What was measured for a part, in the unit of its metric; food groups in grams or portions per day.
    private static func value(of part: NutritionPart, _ input: NutritionInput, _ facts: Facts) -> Double? {
        switch part {
        case .energy: facts.calories
        case .protein, .fibre, .saturatedFat, .sodium: part.metric.flatMap { facts.intake[$0] }
        case .sugar: Facts.usable(input.freeSugar) ?? facts.intake[.sugar]
        case .fatQuality: Facts.usable(input.unsaturatedFat)
        case .vegetables: Facts.usable(input.pattern?.vegetableGrams)
        case .fruit: Facts.usable(input.pattern?.fruitGrams)
        case .wholeGrains: Facts.usable(input.pattern?.wholeGrainGrams)
        case .nutsLegumes: Facts.usable(input.pattern?.nutLegumeServings)
        case .redMeat: Facts.usable(input.pattern?.redMeatServings)
        case .diversity: Facts.usable(input.pattern?.differentPlants)
        }
    }

    /// Absurd amounts must not overflow an Int.
    private static func whole(_ value: Double) -> Int { Int(Stats.clamp(value, 0, 1_000_000)) }
}

/// Drinks for the day. A target, never a score.
public enum Hydration {
    /// Millilitres of drinks: EFSA's 2.5 l (men) and 2.0 l (women) of water a day, of which about 80 percent comes from
    /// drinks; half a litre more per hour of training and a quarter litre on days from 28 °C. All drinks without
    /// alcohol count. Without a sex: the middle.
    public static func target(sex: BiologicalSex?, workoutHours: Double = 0, maximumTemperature: Double? = nil) -> Double {
        let base = sex.map { $0 == .male ? 2_000.0 : 1_600 } ?? 1_800
        let hours = workoutHours.isFinite ? max(0, workoutHours) : 0
        let heat = maximumTemperature.map { $0 >= 28 ? 250.0 : 0 } ?? 0
        return Stats.clamp(((base + 500 * hours + heat) / 50).rounded() * 50, 1_500, 4_500)
    }
}
