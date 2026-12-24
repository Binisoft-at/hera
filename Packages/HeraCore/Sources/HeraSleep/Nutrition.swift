import Foundation
import HeraBase

/// The thirteen parts of the nutrition score. The raw value is the `ScoreDriver.id`.
/// Weights and curves follow the published diet indices (HEI-2020, AHEI-2010) and WHO/EFSA advice; how they are put
/// together is a design choice and no medical instrument.
public enum NutritionPart: String, Codable, CaseIterable, Sendable, Identifiable {
    case energy, protein, fibre, sugar, saturatedFat, fatQuality, sodium
    case vegetables, fruit, wholeGrains, nutsLegumes, redMeat, diversity

    public var id: String { rawValue }

    /// Points of 100 when every part is known.
    public var weight: Double {
        switch self {
        case .energy: 12
        case .protein, .fibre: 14
        case .sugar: 10
        case .saturatedFat, .sodium: 8
        case .vegetables: 7
        case .fruit, .wholeGrains, .redMeat: 5
        case .fatQuality, .nutsLegumes, .diversity: 4
        }
    }

    /// The metric that opens when the row is tapped. Food groups have none.
    public var metric: MetricID? {
        switch self {
        case .energy: .calories
        case .protein: .protein
        case .fibre: .fiber
        case .sugar: .sugar
        case .saturatedFat: .saturatedFat
        case .sodium: .sodium
        case .fatQuality, .vegetables, .fruit, .wholeGrains, .nutsLegumes, .redMeat, .diversity: nil
        }
    }

    /// Food logs give these from the label. Food groups need tags few logs have, so their absence is normal.
    public var isNutrient: Bool { metric != nil }

    /// What can count for this person. Only Nina knows the food groups; without her they would be missing every single day.
    public static var possible: [NutritionPart] { allCases.filter { $0.isNutrient || SiblingApps.knows(.nina) } }
}

/// Averages per day over the last seven logged days, because one steak is not a pattern.
public struct FoodPattern: Codable, Equatable, Sendable {
    /// Logged days behind the averages. Fewer than three and the pattern is left out.
    public var loggedDays: Int
    public var vegetableGrams: Double?
    public var fruitGrams: Double?
    public var wholeGrainGrams: Double?
    public var nutLegumeServings: Double?
    /// Red meat in portions of 113 g and processed meat in portions of 43 g, added up.
    public var redMeatServings: Double?
    /// Different plants within the seven days, not per day.
    public var differentPlants: Double?

    public init(loggedDays: Int, vegetableGrams: Double? = nil, fruitGrams: Double? = nil, wholeGrainGrams: Double? = nil,
                nutLegumeServings: Double? = nil, redMeatServings: Double? = nil, differentPlants: Double? = nil) {
        self.loggedDays = loggedDays
        self.vegetableGrams = vegetableGrams
        self.fruitGrams = fruitGrams
        self.wholeGrainGrams = wholeGrainGrams
        self.nutLegumeServings = nutLegumeServings
        self.redMeatServings = redMeatServings
        self.differentPlants = differentPlants
    }
}

/// The owner's targets. What Nina provides wins; everything else is worked out from expenditure and weight.
public struct NutritionTargets: Codable, Equatable, Sendable {
    public var calories: Double?
    /// Grams.
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    /// Millilitres.
    public var water: Double?
    /// kcal per day on top of the expenditure when `calories` is unknown: 0 keeps the weight, −250…−750 loses,
    /// +150…+400 gains.
    public var calorieChange: Double

    public init(calories: Double? = nil, protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, water: Double? = nil,
                calorieChange: Double = 0) {
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.water = water
        self.calorieChange = calorieChange
    }
}

/// Whether the food log of a day can still grow.
public enum FoodDay: String, Codable, CaseIterable, Sendable {
    /// Today.
    case running
    /// The day is over; whether everything was logged is judged from the amount.
    case over
    /// This was everything: the person closed the day. Nina's "logged" is not that: she sends it from the first bite on.
    case closed
    /// Nobody vouches for the log: the person marked it as incomplete ("Log Is Incomplete" in Nina), or Nina was paused.
    case markedIncomplete
}

/// One day for the nutrition engine.
public struct NutritionInput: Sendable {
    public var day: DayKey
    /// Day totals in the units of `MetricID.info`, from one source: Nina's day if there is one, otherwise Apple Health.
    /// Read are the food metrics, activeEnergy and basalEnergy.
    public var totals: [MetricID: Double]
    public var log: FoodDay
    /// The calendar day is still running, so its energy burned isn't complete, even when the log is already closed.
    public var isToday: Bool
    public var profile: Profile
    public var targets: NutritionTargets
    /// Resting plus active energy of the complete days before, oldest first. The last 14 are used.
    public var earlierExpenditure: [Double]
    /// Hours of training on the day; sweat takes salt and water.
    public var workoutHours: Double
    /// Strength sessions per week lately; from two on the body can use more protein.
    public var strengthSessionsPerWeek: Double
    /// Highest temperature of the day in °C.
    public var maximumTemperature: Double?
    /// Grams. Better than total sugar, which includes fruit and milk; Apple Health only knows the total.
    public var freeSugar: Double?
    /// Mono- and polyunsaturated fat together, grams.
    public var unsaturatedFat: Double?
    public var pattern: FoodPattern?
    /// Share of the day's kcal from foods that carry a nutrient, 0…1. Below 0.8 the nutrient counts as unknown,
    /// otherwise an unknown value would look like a low one. Left out = everything carries it.
    public var knownShare: [MetricID: Double]
    /// Parts the person doesn't want in the score.
    public var switchedOff: Set<NutritionPart>

    public init(day: DayKey, totals: [MetricID: Double], log: FoodDay, isToday: Bool = false, profile: Profile,
                targets: NutritionTargets = NutritionTargets(),
                earlierExpenditure: [Double] = [], workoutHours: Double = 0, strengthSessionsPerWeek: Double = 0,
                maximumTemperature: Double? = nil, freeSugar: Double? = nil, unsaturatedFat: Double? = nil,
                pattern: FoodPattern? = nil, knownShare: [MetricID: Double] = [:], switchedOff: Set<NutritionPart> = []) {
        self.day = day
        self.totals = totals
        self.log = log
        self.isToday = isToday
        self.profile = profile
        self.targets = targets
        self.earlierExpenditure = earlierExpenditure
        self.workoutHours = workoutHours
        self.strengthSessionsPerWeek = strengthSessionsPerWeek
        self.maximumTemperature = maximumTemperature
        self.freeSugar = freeSugar
        self.unsaturatedFat = unsaturatedFat
        self.pattern = pattern
        self.knownShare = knownShare
        self.switchedOff = switchedOff
    }

    var isDayOver: Bool { log != .running && !isToday }
}

/// How much of the day's food is known.
public enum FoodLogState: String, Codable, CaseIterable, Sendable {
    case noFood
    /// Food was logged, but nobody knows its energy.
    case noCalories
    /// Today, but less than a third of the calorie target so far.
    case started
    /// Today, with a score that can still change. Calories and protein aren't judged yet.
    case soFar
    /// The day is over, but too little was logged to be all of it.
    case halfLogged
    /// Enough food, but too few nutrients known for a score.
    case fewNutrients
    case complete
}

/// Protein, carbs and fat: eaten and planned.
public struct MacroSplit: Codable, Equatable, Sendable {
    /// Grams.
    public var protein: Double?
    public var carbs: Double?
    public var fat: Double?
    /// Planned grams. nil without a calorie target.
    public var proteinTarget: Double?
    public var carbsTarget: Double?
    public var fatTarget: Double?

    public init(protein: Double? = nil, carbs: Double? = nil, fat: Double? = nil, proteinTarget: Double? = nil,
                carbsTarget: Double? = nil, fatTarget: Double? = nil) {
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.proteinTarget = proteinTarget
        self.carbsTarget = carbsTarget
        self.fatTarget = fatTarget
    }

    /// Percent of the energy from protein, carbs and fat. nil unless all three are known.
    public var shares: (protein: Double, carbs: Double, fat: Double)? { Self.shares(protein, carbs, fat) }
    public var targetShares: (protein: Double, carbs: Double, fat: Double)? { Self.shares(proteinTarget, carbsTarget, fatTarget) }

    private static func shares(_ protein: Double?, _ carbs: Double?, _ fat: Double?) -> (Double, Double, Double)? {
        guard let protein, let carbs, let fat else { return nil }
        let energy = 4 * protein + 4 * carbs + 9 * fat
        guard energy > 0 else { return nil }
        return (400 * protein / energy, 400 * carbs / energy, 900 * fat / energy)
    }

    /// 100 minus the distance between the eaten and the planned split, added up in percentage points: 10 points more
    /// protein and 10 points fewer carbs give 80. The spec only names this value, so the formula is Hera's own.
    public var balance: Double? {
        guard let shares, let targetShares else { return nil }
        let distance = abs(shares.protein - targetShares.protein) + abs(shares.carbs - targetShares.carbs)
            + abs(shares.fat - targetShares.fat)
        return max(0, 100 - distance)
    }
}

/// A day's food with its score. Holds codes and numbers only.
public struct NutritionDay: Codable, Equatable, Sendable, Identifiable {
    public var day: DayKey
    public var log: FoodLogState
    /// The calendar day has ended. Before that the energy burned still grows, also when the food log is closed.
    public var isOver: Bool
    public var score: ScoreResult
    /// The known amounts of the day (calories, macros, nutrients, water, caffeine, alcohol) in the units of
    /// `MetricID.info`.
    public var intake: [MetricID: Double]
    /// kcal the day should have.
    public var calorieTarget: Double?
    /// kcal a usual day burns.
    public var usualExpenditure: Double?
    /// Resting plus active energy of this day, so far.
    public var expenditure: Double?
    /// kcal that were needed for a score, when too few were logged.
    public var neededCalories: Double?
    public var macros: MacroSplit
    /// Weight the protein is judged by. Above a BMI of 30 it is less than the real weight.
    public var proteinWeight: Double?
    /// Points taken off for alcohol.
    public var alcoholPoints: Double
    /// Millilitres.
    public var waterTarget: Double
    /// The sugar part used total sugar, which includes fruit and milk.
    public var usesTotalSugar: Bool
    /// The calories come from the macros because no food had its energy.
    public var caloriesFromMacros: Bool
    /// Points of 100 that could be judged.
    public var coverage: Double
    /// Nina judged this day. The names of the parts only she knows, by their id. nil when it was Hera.
    public var ninasParts: [String: LocalText]?

    public init(day: DayKey, log: FoodLogState, isOver: Bool, score: ScoreResult, intake: [MetricID: Double],
                calorieTarget: Double? = nil, usualExpenditure: Double? = nil, expenditure: Double? = nil,
                neededCalories: Double? = nil, macros: MacroSplit, proteinWeight: Double? = nil,
                alcoholPoints: Double, waterTarget: Double, usesTotalSugar: Bool, caloriesFromMacros: Bool,
                coverage: Double) {
        self.day = day
        self.log = log
        self.isOver = isOver
        self.score = score
        self.intake = intake
        self.calorieTarget = calorieTarget
        self.usualExpenditure = usualExpenditure
        self.expenditure = expenditure
        self.neededCalories = neededCalories
        self.macros = macros
        self.proteinWeight = proteinWeight
        self.alcoholPoints = alcoholPoints
        self.waterTarget = waterTarget
        self.usesTotalSugar = usesTotalSugar
        self.caloriesFromMacros = caloriesFromMacros
        self.coverage = coverage
    }

    public var id: DayKey { day }
    /// kcal eaten. nil without food, or when its energy isn't known.
    public var calories: Double? { intake[.calories] }

    /// Eaten minus burned. Today it is only a snapshot, and with a half-logged day it means nothing.
    public var netEnergy: Double? {
        guard let calories, let expenditure else { return nil }
        return calories - expenditure
    }

    /// Whether `netEnergy` stands for the whole day.
    public var isNetEnergyFinal: Bool { netEnergy != nil && isOver && (log == .complete || log == .fewNutrients) }

    public func driver(_ part: NutritionPart) -> ScoreDriver? { score.drivers.first { $0.id == part.rawValue } }

    /// 0…100 for one part. nil when it couldn't be judged.
    public func quality(_ part: NutritionPart) -> Double? { driver(part).flatMap(quality) }

    public func quality(_ driver: ScoreDriver) -> Double? {
        guard driver.isAvailable, driver.weight > 0 else { return nil }
        return Stats.clamp(100 + driver.effect / driver.weight, 0, 100)
    }

    /// The day's values for the daily history, in the units of `MetricID.info`. Unknown values are left out.
    public var metrics: [MetricID: Double] {
        var result = intake
        result[.nutrition] = score.value
        result[.totalEnergy] = expenditure
        // A half-logged day would look like a big deficit.
        if isNetEnergyFinal { result[.netEnergy] = netEnergy }
        if log == .soFar || log == .complete || log == .fewNutrients { result[.macroBalance] = macros.balance }
        return result
    }
}
