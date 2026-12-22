import Foundation
import HeraBase

/// The daily values this module owns, for the metric store and the charts.
public enum SignalMetrics {
    /// Everything known about a day. Missing values are left out, never 0.
    public static func values(night: NightSignals?, recovery: RecoveryDay? = nil, stress: StressDay? = nil,
                              energy: EnergyDay? = nil) -> [MetricID: Double] {
        var result: [MetricID: Double] = [:]
        if let night {
            let kind = recovery?.hrvKind ?? night.hrv.first?.kind
            for metric in signals { result[metric] = value(metric, night: night, hrvKind: kind) }
            result[.breathingDisturbances] = night.breathingDisturbances
        }
        result[.recovery] = recovery?.score.value
        result[.stress] = stress?.score.value
        result[.daytimeStress] = stress?.daytimeStress
        result[.sleepStress] = stress?.sleepStress
        result[.energy] = energy?.score.value
        return result
    }

    /// One body signal over all nights. HRV needs the kind to follow: kinds are never mixed in one series.
    public static func series(_ metric: MetricID, nights: [DayKey: NightSignals], hrvKind: HRVKind?) -> [DayKey: Double] {
        nights.compactMapValues { value(metric, night: $0, hrvKind: hrvKind) }
    }

    private static let signals: [MetricID] = [.hrv, .sleepingHeartRate, .restingHeartRate, .respiratoryRate, .oxygen,
                                              .wristTemperature]

    static func value(_ metric: MetricID, night: NightSignals, hrvKind: HRVKind?) -> Double? {
        switch metric {
        case .hrv: night.hrv(hrvKind)?.milliseconds
        case .sleepingHeartRate: night.sleepingHeartRate
        case .restingHeartRate: night.restingHeartRate
        case .respiratoryRate: night.respiratoryRate
        case .oxygen: night.oxygen
        case .wristTemperature: night.wristTemperature
        case .breathingDisturbances: night.breathingDisturbances
        default: nil
        }
    }
}
