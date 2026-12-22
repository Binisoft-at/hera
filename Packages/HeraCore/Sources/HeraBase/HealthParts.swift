import Foundation

/// A part of a `HealthDay` that Apple Health is asked for on its own, so one query that fails says nothing about the others.
public enum HealthPart: Hashable, Sendable {
    case total(MetricID)
    case heartRate, motion, steps, effort, restingHeartRate
    case sleep, hrv(HRVKind), respiratoryRate, oxygen, wristTemperature, breathingDisturbances, sound
    case workouts, workoutDetails, mindful, mood, caffeine, daylight

    public var title: String {
        switch self {
        case .total(let metric): metric.title
        case .heartRate, .motion: MetricID.daytimeHeartRate.title
        case .steps: MetricID.steps.title
        case .effort: tr("Physical effort", "Körperliche Anstrengung")
        case .restingHeartRate: MetricID.restingHeartRate.title
        case .sleep: tr("Sleep", "Schlaf")
        case .hrv: MetricID.hrv.title
        case .respiratoryRate: MetricID.respiratoryRate.title
        case .oxygen: MetricID.oxygen.title
        case .wristTemperature: MetricID.wristTemperature.title
        case .breathingDisturbances: MetricID.breathingDisturbances.title
        case .sound: MetricID.nightNoise.title
        case .workouts: tr("Workouts", "Trainings")
        case .workoutDetails: tr("Effort and pulse of workouts", "Anstrengung und Puls bei Trainings")
        case .mindful: MetricID.mindfulMinutes.title
        case .mood: MetricID.mood.title
        case .caffeine: MetricID.caffeine.title
        case .daylight: MetricID.daylight.title
        }
    }
}

public extension Set<HealthPart> {
    /// With what is made from these parts: the fasting glucose needs the end of the night. It is read again together with the night, and
    /// without the night it isn't right either. Workouts that are read again need their details again.
    var withDependents: Set<HealthPart> {
        var all = self
        if contains(.sleep) { all.insert(.total(.glucoseFasting)) }
        if contains(.workouts) { all.insert(.workoutDetails) }
        return all
    }
}

public extension HealthDay {
    /// Takes over what an earlier reading knew about parts that couldn't be read this time. Without it a failed query would
    /// replace good values with a hole.
    mutating func keep(_ parts: Set<HealthPart>, from earlier: HealthDay) {
        for part in parts.withDependents {
            switch part {
            case .total(let metric): totals[metric] = earlier.totals[metric]
            case .heartRate: keep(\.heartRate, from: earlier)
            case .motion: keep(\.motion, from: earlier)
            case .steps: keep(\.steps, from: earlier)
            case .effort: keep(\.effort, from: earlier)
            case .restingHeartRate:
                restingHeartRate = earlier.restingHeartRate
                totals[.restingHeartRate] = earlier.totals[.restingHeartRate]
            case .sleep: sleep = earlier.sleep
            case .hrv(let kind): hrv = hrv.filter { $0.kind != kind } + earlier.hrv.filter { $0.kind == kind }
            case .respiratoryRate: respiratoryRate = earlier.respiratoryRate
            case .oxygen: oxygen = earlier.oxygen
            case .wristTemperature: wristTemperature = earlier.wristTemperature
            case .breathingDisturbances: breathingDisturbances = earlier.breathingDisturbances
            case .sound: sound = earlier.sound
            case .workouts: workouts = earlier.workouts
            case .workoutDetails:
                for index in workouts.indices {
                    guard let known = earlier.workouts.first(where: { $0.id == workouts[index].id }) else { continue }
                    workouts[index].effort = workouts[index].effort ?? known.effort
                    workouts[index].estimatedEffort = workouts[index].estimatedEffort ?? known.estimatedEffort
                    workouts[index].peakHeartRate = workouts[index].peakHeartRate ?? known.peakHeartRate
                }
            case .mindful: mindful = earlier.mindful
            case .mood: mood = earlier.mood
            case .caffeine: caffeine = earlier.caffeine
            case .daylight: daylight = earlier.daylight
            }
        }
    }

    /// Minute by minute, because the day may have become longer since, for example on a flight.
    private mutating func keep(_ track: WritableKeyPath<HealthDay, MinuteTrack>, from earlier: HealthDay) {
        var kept = MinuteTrack(count: self[keyPath: track].count)
        for minute in 0..<min(kept.count, earlier[keyPath: track].count) { kept[minute] = earlier[keyPath: track][minute] }
        self[keyPath: track] = kept
    }
}

public extension [DateInterval] {
    /// Minutes covered by at least one of them. Overlapping recordings of two apps count once.
    var coveredMinutes: Double {
        var seconds = 0.0, end = Date.distantPast
        for interval in sorted(by: { $0.start < $1.start }) {
            seconds += Swift.max(0, interval.end.timeIntervalSince(Swift.max(interval.start, end)))
            end = Swift.max(end, interval.end)
        }
        return seconds / 60
    }
}
