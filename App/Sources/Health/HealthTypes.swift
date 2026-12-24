#if os(iOS) || os(watchOS)
import Foundation
import HealthKit
import HeraCore

/// Every Apple Health type Hera reads, in one table. Names, units and scales are checked by `selfCheck()` at launch.
enum HealthTypes {
    /// A type that becomes one number a day.
    struct Daily: Sendable {
        let id: HKQuantityTypeIdentifier
        let metric: MetricID
        let unit: HKUnit
        /// Factor from `unit` to the metric's own unit.
        let scale: Double
        let options: HKStatisticsOptions

        init(_ id: HKQuantityTypeIdentifier, _ metric: MetricID, _ unit: HKUnit, scale: Double = 1,
             _ options: HKStatisticsOptions = .cumulativeSum) {
            self.id = id
            self.metric = metric
            self.unit = unit
            self.scale = scale
            self.options = options
        }

        var type: HKQuantityType { HKQuantityType(id) }
        /// HealthKit ends the app when a value is asked for in a unit of another kind, or when something is added up that can only
        /// be averaged. Better one value less.
        var isReadable: Bool { type.is(compatibleWith: unit) && options.contains(.cumulativeSum) == (type.aggregationStyle == .cumulative) }
    }

    static let bpm = HKUnit.count().unitDivided(by: .minute())
    static let milliseconds = HKUnit.secondUnit(with: .milli)
    static let milligrams = HKUnit.gramUnit(with: .milli)
    static let kilograms = HKUnit.gramUnit(with: .kilo)
    static let met = HKUnit.kilocalorie().unitDivided(by: kilograms.unitMultiplied(by: .hour()))
    static let vo2 = HKUnit.literUnit(with: .milli).unitDivided(by: kilograms.unitMultiplied(by: .minute()))
    static let glucose = milligrams.unitDivided(by: .literUnit(with: .deci))
    /// Apple counts US standard drinks: 14 g of alcohol each. The person's own glass size stays out of it on purpose, because the
    /// app that wrote the drinks has already turned the glass into standard drinks. It only applies to what is typed in here.
    static let gramsPerDrink = 14.0

    static let daily: [Daily] = [
        Daily(.stepCount, .steps, .count()),
        Daily(.appleExerciseTime, .exerciseMinutes, .minute()),
        Daily(.activeEnergyBurned, .activeEnergy, .kilocalorie()),
        Daily(.basalEnergyBurned, .basalEnergy, .kilocalorie()),
        Daily(.flightsClimbed, .flights, .count()),
        Daily(.distanceWalkingRunning, .distanceWalkRun, .meterUnit(with: .kilo)),
        Daily(.distanceCycling, .distanceCycling, .meterUnit(with: .kilo)),
        Daily(.distanceSwimming, .distanceSwimming, .meter()),
        Daily(.timeInDaylight, .daylight, .minute()),
        Daily(.walkingHeartRateAverage, .walkingHeartRate, bpm, .discreteAverage),
        // Apple's web page says "count", the SDK's header says count/min, and the header is right.
        Daily(.heartRateRecoveryOneMinute, .heartRateRecovery, bpm, .mostRecent),
        Daily(.vo2Max, .vo2Max, vo2, .mostRecent),
        Daily(.appleWalkingSteadiness, .walkingSteadiness, .percent(), scale: 100, .mostRecent),
        Daily(.walkingSpeed, .walkingSpeed, HKUnit.meterUnit(with: .kilo).unitDivided(by: .hour()), .discreteAverage),
        Daily(.sixMinuteWalkTestDistance, .sixMinuteWalk, .meter(), .mostRecent),
        Daily(.bodyMass, .weight, kilograms, .mostRecent),
        Daily(.bodyFatPercentage, .bodyFat, .percent(), scale: 100, .mostRecent),
        Daily(.leanBodyMass, .leanMass, kilograms, .mostRecent),
        Daily(.waistCircumference, .waist, .meterUnit(with: .centi), .mostRecent),
        Daily(.bloodPressureSystolic, .systolic, .millimeterOfMercury(), .discreteAverage),
        Daily(.bloodPressureDiastolic, .diastolic, .millimeterOfMercury(), .discreteAverage),
        Daily(.bodyTemperature, .bodyTemperature, .degreeCelsius(), .discreteAverage),
        Daily(.dietaryEnergyConsumed, .calories, .kilocalorie()),
        Daily(.dietaryProtein, .protein, .gram()),
        Daily(.dietaryCarbohydrates, .carbs, .gram()),
        Daily(.dietaryFatTotal, .fat, .gram()),
        Daily(.dietaryFatSaturated, .saturatedFat, .gram()),
        Daily(.dietaryFiber, .fiber, .gram()),
        Daily(.dietarySugar, .sugar, .gram()),
        Daily(.dietarySodium, .sodium, milligrams),
        Daily(.dietaryPotassium, .potassium, milligrams),
        Daily(.dietaryCaffeine, .caffeine, milligrams),
        Daily(.dietaryWater, .water, .literUnit(with: .milli)),
        Daily(.numberOfAlcoholicBeverages, .alcohol, .count(), scale: gramsPerDrink),
    ]

    /// Read sample by sample or minute by minute.
    static let detailed: [HKQuantityTypeIdentifier] = [
        .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .respiratoryRate, .oxygenSaturation,
        .appleSleepingWristTemperature, .appleSleepingBreathingDisturbances, .physicalEffort,
        .environmentalAudioExposure, .bloodGlucose, .height, .workoutEffortScore, .estimatedWorkoutEffortScore,
    ]

    static var read: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKObjectType.workoutType(), HKSeriesType.heartbeat(), HKObjectType.stateOfMindType(),
            HKCategoryType(.sleepAnalysis), HKCategoryType(.mindfulSession), HKCategoryType(.appleStandHour),
            HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex), HKCharacteristicType(.wheelchairUse),
        ]
        for item in daily { types.insert(item.type) }
        for id in detailed { types.insert(HKQuantityType(id)) }
        if let native = nativeRMSSD { types.insert(native) }
        return types
    }

    /// What the watch asks for: the types behind `HealthPart.night`.
    static var night: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis), HKCategoryType(.mindfulSession), HKObjectType.workoutType(), HKSeriesType.heartbeat()]
        let quantities: [HKQuantityTypeIdentifier] = [
            .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .respiratoryRate, .oxygenSaturation, .appleSleepingWristTemperature,
            .appleSleepingBreathingDisturbances, .physicalEffort, .stepCount, .activeEnergyBurned, .basalEnergyBurned, .appleExerciseTime,
            .workoutEffortScore, .estimatedWorkoutEffortScore,
        ]
        for id in quantities { types.insert(HKQuantityType(id)) }
        if let native = nativeRMSSD { types.insert(native) }
        return types
    }

    /// Everything that has values with a date. Without the height, which belongs to the profile and to no day.
    static let kinds: [HKSampleType] = read.compactMap { $0 as? HKSampleType }.filter { $0 != HKQuantityType(.height) }
        .sorted { $0.identifier < $1.identifier }

    /// These say how far back a history goes: somebody wore or carried something.
    static let everyday: Set<HKSampleType> = [
        HKQuantityType(.stepCount), HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate), HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(),
    ]

    /// Kinds with few values a day that often arrive or change days later: from a scale or a watch that syncs once a week, or when
    /// something wrong is deleted. Apple Health is asked what is new or gone, whatever day it belongs to.
    static let watched: [HKSampleType] = [
        HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.bodyMass),
        HKQuantityType(.bodyFatPercentage), HKQuantityType(.waistCircumference), HKQuantityType(.bloodPressureSystolic), HKCategoryType(.mindfulSession),
    ]

    /// Hera writes only what the owner logs in Hera itself.
    static var write: Set<HKSampleType> { [HKCategoryType(.mindfulSession), HKObjectType.stateOfMindType()] }

    /// Heart rate variability the newest watches write themselves (iOS 27). Looked up by name, so Hera also builds with
    /// the iOS 26 SDK; nil where the system doesn't know it.
    static let nativeRMSSD: HKQuantityType? =
        HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD"))

    static func kind(_ type: HKWorkoutActivityType) -> ActivityKind {
        switch type {
        case .traditionalStrengthTraining: .strength
        case .functionalStrengthTraining: .functionalStrength
        case .coreTraining: .core
        case .highIntensityIntervalTraining, .crossTraining, .jumpRope: .hiit
        case .mixedCardio: .mixedCardio
        case .flexibility: .stretching
        case .yoga: .yoga
        case .pilates, .barre: .pilates
        case .cooldown, .preparationAndRecovery: .mobility
        case .walking, .wheelchairWalkPace: .walking
        case .hiking: .hiking
        case .running, .trackAndField, .wheelchairRunPace: .running
        case .cycling, .handCycling: .cycling
        case .swimming, .waterFitness, .waterPolo, .surfingSports: .swimming
        case .rowing, .paddleSports: .rowing
        case .stairClimbing, .stairs, .stepTraining: .stairs
        case .elliptical: .elliptical
        case .crossCountrySkiing: .crossCountrySkiing
        case .downhillSkiing, .snowboarding, .snowSports, .skatingSports: .downhillSkiing
        case .tennis: .tennis
        case .badminton, .squash, .tableTennis, .racquetball, .pickleball: .racket
        case .soccer, .americanFootball, .australianFootball, .rugby, .handball, .hockey, .lacrosse: .football
        case .basketball: .basketball
        case .volleyball: .volleyball
        case .climbing: .climbing
        case .cardioDance, .socialDance: .dance
        case .boxing, .kickboxing, .martialArts, .wrestling, .fencing: .martialArts
        case .golf: .golf
        case .mindAndBody, .taiChi: .mindAndBody
        default: .other
        }
    }

    static func stage(_ value: Int) -> SleepStageKind? {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: .inBed
        case .awake: .awake
        case .asleepREM: .rem
        case .asleepCore: .core
        case .asleepDeep: .deep
        case .asleepUnspecified: .unspecified
        default: nil
        }
    }

    /// Types that are left out because the table is wrong about them. Empty, unless Apple changes something.
    static func selfCheck() -> [String] {
        var problems = daily.filter { !$0.isReadable }.map(\.id.rawValue)
        let others: [(HKQuantityTypeIdentifier, HKUnit)] = [
            (.heartRate, bpm), (.restingHeartRate, bpm), (.heartRateVariabilitySDNN, milliseconds), (.respiratoryRate, bpm),
            (.oxygenSaturation, .percent()), (.appleSleepingWristTemperature, .degreeCelsius()),
            (.appleSleepingBreathingDisturbances, .count()), (.physicalEffort, met),
            (.environmentalAudioExposure, .decibelAWeightedSoundPressureLevel()), (.bloodGlucose, glucose),
            (.height, .meterUnit(with: .centi)), (.workoutEffortScore, .appleEffortScore()),
        ]
        problems += others.filter { !HKQuantityType($0.0).is(compatibleWith: $0.1) }.map(\.0.rawValue)
        return problems
    }
}
#endif
