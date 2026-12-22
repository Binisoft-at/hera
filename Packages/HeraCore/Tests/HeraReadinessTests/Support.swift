import Foundation
import HeraBase
@testable import HeraReadiness

/// Made-up data shared by the tests.
enum Sample {
    static let vienna = TimeZone(identifier: "Europe/Vienna")!
    /// The day the worked examples are about.
    static let day = DayKey(year: 2026, month: 12, day: 22)

    static let heartRate: [Double] = [54, 57, 52, 58, 55, 53, 60, 54, 51, 56]
    static let hrv: [Double] = [42, 50, 35, 55, 40, 46, 33, 48, 38, 44]
    static let breaths = [14.6, 15.2, 14.1, 15.6, 14.7, 14.9, 14.2, 15.4, 14.5, 14.8]
    static let temperature = [35.4, 35.7, 35.2, 35.8, 35.4, 35.5, 35.1, 35.3, 35.6, 35.4]
    static let oxygen: [Double] = [96, 97, 95, 96, 96, 97, 95, 96, 96, 97]
    static let sleep: [Double] = [84, 79, 88, 75, 90, 82, 86, 71, 85, 83]

    static func sixty(_ values: [Double]) -> [Double] { (0..<60).map { values[$0 % values.count] } }

    static func night(_ day: DayKey, hrv: Double? = nil, readings: Int = 4, spread: Double? = 0.30, kind: HRVKind = .sdnn,
                      heartRate: Double? = nil, breaths: Double? = 14.8, temperature: Double? = 35.5,
                      oxygen: Double? = 96) -> NightSignals {
        NightSignals(day: day, asleepMinutes: 450,
                     hrv: hrv.map { [NightHRV(kind: kind, lnMedian: log($0), readings: readings, lnSpread: spread)] } ?? [],
                     sleepingHeartRate: heartRate, respiratoryRate: breaths, oxygen: oxygen, wristTemperature: temperature)
    }

    /// `count` nights that end the day before `day`, the lists repeated in order.
    static func history(_ count: Int = 60, before day: DayKey = Sample.day, kind: HRVKind = .sdnn) -> [DayKey: NightSignals] {
        var result: [DayKey: NightSignals] = [:]
        for index in 0..<count {
            let date = day - (count - index), i = index % 10
            result[date] = night(date, hrv: hrv[i], kind: kind, heartRate: heartRate[i], breaths: breaths[i],
                                 temperature: temperature[i], oxygen: oxygen[i])
        }
        return result
    }

    static func sleepScores(_ count: Int = 60, today: Double?) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        for index in 0..<count { result[day - (count - index)] = sleep[index % 10] }
        result[day] = today
        return result
    }

    static func date(_ day: DayKey, _ time: String, _ zone: TimeZone = vienna) -> Date {
        ClockTime(time)!.date(on: day, timeZone: zone)
    }

    static func healthDay(_ day: DayKey, zone: TimeZone = vienna) -> HealthDay {
        HealthDay(day: day, timeZoneID: zone.identifier, minuteCount: day.minuteCount(in: zone))
    }
}

/// The same numbers on every run.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func roll(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }
}

func isClose(_ a: Double?, _ b: Double, _ tolerance: Double = 0.001) -> Bool {
    guard let a else { return false }
    return abs(a - b) <= tolerance
}
