import HeraBase

public extension MetricID {
    /// The metrics that belong together on a page, itself included. A score comes first, then what it is made of.
    var family: [MetricID] { Self.families.first { $0.contains(self) } ?? [self] }

    static let families: [[MetricID]] = [
        [.strain, .cardioPoints, .muscularPoints, .zones23Minutes, .zones45Minutes, .cardioMinutes, .strengthMinutes, .daytimeHeartRate],
        [.steps, .exerciseMinutes, .activeEnergy, .totalEnergy, .basalEnergy, .standHours, .flights, .distanceWalkRun, .distanceCycling, .distanceSwimming],
        [.cardioLoad, .muscularLoad, .hardSets, .liftedVolume],
        [.vo2Max, .heartRateRecovery, .walkingHeartRate, .walkingSpeed, .walkingSteadiness, .sixMinuteWalk],
        [.recovery, .hrv, .sleepingHeartRate, .restingHeartRate, .respiratoryRate, .wristTemperature, .oxygen, .breathingDisturbances],
        [.sleepScore, .timeAsleep, .sleepNeed, .sleepBank, .sleepRegularity, .bedtime, .wakeTime, .napMinutes],
        [.deepMinutes, .remMinutes, .coreMinutes, .awakeMinutes, .awakenings, .sleepLatency, .sleepEfficiency, .timeInBed, .heartRateDip, .nightNoise],
        [.stress, .energy, .daytimeStress, .sleepStress, .mindfulMinutes, .mood, .daylight],
        [.nutrition, .calories, .netEnergy, .macroBalance, .protein, .carbs, .fat, .fiber, .water],
        [.caffeine, .alcohol, .sugar, .saturatedFat, .sodium, .potassium],
        [.glucoseAverage, .glucoseFasting, .glucoseInRange, .glucoseVariability],
        [.weight, .bodyFat, .leanMass, .bodyMassIndex, .waist, .gripStrength],
        [.systolic, .diastolic, .bodyTemperature],
        [.tasksDone, .focusUnits, .spending],
        [.biologicalAge],
        [.healthScore, .bodyScore, .mindScore, .soulScore],
    ]
}
