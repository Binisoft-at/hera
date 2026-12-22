import Foundation
import HeraBase

/// What the weekly rule needs to know about inputs: what is worth storing, and what counts as new between two Mondays.
extension BioInputs {
    /// Only what a result can use, in a fixed order, and only finite numbers (JSON can't hold others). Values from after
    /// `day` are typing errors or belong to a later result.
    func cleaned(until day: DayKey, week: DayKey) -> BioInputs {
        func clean(_ sample: BioSample?) -> BioSample? { sample.flatMap { $0.value.isFinite ? $0 : nil } }
        func clean(_ measurement: BioMeasurement?) -> BioMeasurement? {
            measurement.flatMap { $0.value.isFinite && $0.day <= day ? $0 : nil }
        }
        func clean(_ number: Double?) -> Double? { number.flatMap { $0.isFinite ? $0 : nil } }
        var result = self
        result.heightCm = clean(heightCm)
        for path in [\BioInputs.sleepHours, \.sleepRegularity, \.stepsPerDay, \.strengthMinutesPerWeek, \.restingHeartRate,
                     \.sleepingHeartRate, \.hrv, \.vo2Max, \.nutritionScore, \.alcoholGramsPerDay, \.cigarettesPerDay] {
            result[keyPath: path] = clean(self[keyPath: path])
        }
        for path in [\BioInputs.waistCm, \.bodyFatPercent, \.weightKg, \.gripKg] { result[keyPath: path] = clean(self[keyPath: path]) }
        if let zones = zoneMinutesPerWeek, ![zones.zone2, zones.zone3, zones.zone45].allSatisfy(\.isFinite) {
            result.zoneMinutesPerWeek = nil
        }
        if let pressure = bloodPressure {
            result.bloodPressure = pressure.systolic.isFinite && pressure.lastDay <= day ? pressure : nil
            result.bloodPressure?.diastolic = clean(pressure.diastolic)
        }
        if let latest = latestBloodPressure {
            result.latestBloodPressure = latest.systolic.isFinite && latest.day <= day ? latest : nil
            result.latestBloodPressure?.diastolic = clean(latest.diastolic)
        }
        result.blood = Set(blood.filter { value in
            guard BioBlood.markers.contains(value.marker), value.value.isFinite, value.day <= day else { return false }
            // Lp(a) is inherited and never expires.
            return value.marker.hasPrefix("lpa") || week - value.day < BioQuality.lastDay
        }).sorted { a, b in
            (a.day, a.marker, a.value, a.isBelowLimit ? 1 : 0) < (b.day, b.marker, b.value, b.isBelowLimit ? 1 : 0)
        }
        result.answers.values = answers.values.filter { $0.value.answeredOn <= day && $0.value.number?.isFinite != false }
        return result
    }

    /// Things the person did on purpose. They count at once; averages of the watch wait for Monday. `week` is the Monday of both.
    func eventChanges(since old: BioInputs, week: DayKey) -> Set<BioUpdateReason> {
        var result: Set<BioUpdateReason> = []
        if blood != old.blood { result.insert(.blood) }
        if answers != old.answers { result.insert(.answers) }
        // A very high blood pressure is said at once, and so is the normal one after it. The average waits for Monday.
        // A high one after another high one that was no news any more is said as well.
        let isUrgent = latestBloodPressure?.isUrgent(on: week) ?? false, wasUrgent = old.latestBloodPressure?.isUrgent(on: week) ?? false
        if waistCm != old.waistCm || gripKg != old.gripKg || isUrgent != wasUrgent {
            result.insert(.measurement)
        }
        if birthDay != old.birthDay || sex != old.sex || heightCm != old.heightCm || usesWheelchair != old.usesWheelchair
            || countsHistory != old.countsHistory { result.insert(.person) }
        return result
    }

    /// These inputs with the other's events: the watch averages stay those of Monday.
    func replacingEvents(from new: BioInputs) -> BioInputs {
        var result = self
        result.blood = new.blood
        result.answers = new.answers
        result.waistCm = new.waistCm
        result.gripKg = new.gripKg
        result.latestBloodPressure = new.latestBloodPressure
        result.birthDay = new.birthDay
        result.sex = new.sex
        result.heightCm = new.heightCm
        result.usesWheelchair = new.usesWheelchair
        result.countsHistory = new.countsHistory
        return result
    }

    /// The newest reading decides, and only while it is news: the text speaks about today. `week` is the Monday of the result,
    /// so no reading is older than two weeks when its warning goes.
    func hasVeryHighBloodPressure(on week: DayKey) -> Bool {
        let median = bloodPressure.map { BioPressureReading(day: $0.lastDay, systolic: $0.systolic, diastolic: $0.diastolic) }
        guard let reading = latestBloodPressure ?? median else { return false }
        return reading.isUrgent(on: week)
    }

    /// Days with watch data ever. Without that number, the largest count of any daily value.
    var knownDays: Int {
        daysWithData ?? [sleepHours, sleepRegularity, stepsPerDay, strengthMinutesPerWeek, restingHeartRate, sleepingHeartRate]
            .compactMap { $0?.count }.reduce(zoneDays, max)
    }
}
