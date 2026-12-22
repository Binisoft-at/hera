import Foundation
import HeraBase

/// Heart rate variability of one night, for one way of measuring it.
public struct NightHRV: Codable, Equatable, Sendable {
    public var kind: HRVKind
    /// Median of ln(ms). HRV is compared on this scale because its ups and downs are proportional.
    public var lnMedian: Double
    public var readings: Int
    /// Spread of the readings inside the night in ln units; nil with fewer than three.
    public var lnSpread: Double?

    public init(kind: HRVKind, lnMedian: Double, readings: Int, lnSpread: Double? = nil) {
        self.kind = kind
        self.lnMedian = lnMedian
        self.readings = readings
        self.lnSpread = lnSpread
    }

    public var milliseconds: Double { exp(lnMedian) }
}

/// What the body showed during the main sleep, stored with the day the person woke up. Codes and numbers only.
public struct NightSignals: Codable, Equatable, Sendable {
    /// The wake-up day.
    public var day: DayKey
    public var asleepMinutes: Double
    /// One entry per way of measuring, best one first. They are never mixed or converted.
    public var hrv: [NightHRV]
    /// Median of the 5-minute means while asleep, bpm. The whole night, because hard days show most clearly there
    /// (Nuuttila 2022).
    public var sleepingHeartRate: Double?
    /// 5-minute pieces with a heart rate, also when there were too few for a value.
    public var heartRatePieces: Int
    /// Mean breaths per minute.
    public var respiratoryRate: Double?
    public var respiratoryReadings: Int
    /// Median percent.
    public var oxygen: Double?
    public var oxygenReadings: Int
    /// °C.
    public var wristTemperature: Double?
    /// Events per hour, for the info row only.
    public var breathingDisturbances: Double?
    /// Apple's resting heart rate of the wake-up day. Stands in, with its own baseline, when the night has no heart rate.
    public var restingHeartRate: Double?

    public init(day: DayKey, asleepMinutes: Double = 0, hrv: [NightHRV] = [], sleepingHeartRate: Double? = nil,
                heartRatePieces: Int = 0, respiratoryRate: Double? = nil, respiratoryReadings: Int = 0,
                oxygen: Double? = nil, oxygenReadings: Int = 0, wristTemperature: Double? = nil,
                breathingDisturbances: Double? = nil, restingHeartRate: Double? = nil) {
        self.day = day
        self.asleepMinutes = asleepMinutes
        self.hrv = hrv
        self.sleepingHeartRate = sleepingHeartRate
        self.heartRatePieces = heartRatePieces
        self.respiratoryRate = respiratoryRate
        self.respiratoryReadings = respiratoryReadings
        self.oxygen = oxygen
        self.oxygenReadings = oxygenReadings
        self.wristTemperature = wristTemperature
        self.breathingDisturbances = breathingDisturbances
        self.restingHeartRate = restingHeartRate
    }

    public func hrv(_ kind: HRVKind?) -> NightHRV? { hrv.first { $0.kind == kind } }

    /// Reads the night out of the days it touches: normally the day before and the wake-up day. nil without sleep.
    public init?(day: DayKey, asleep: [DateInterval], days: [HealthDay]) {
        typealias C = ReadinessConstants.Night
        typealias P = ReadinessConstants.Plausible
        let asleep = TimeGrid.merged(asleep)
        guard let first = asleep.first, let last = asleep.last else { return nil }
        let mindful = TimeGrid.merged(days.flatMap(\.mindful))
        self.init(day: day, asleepMinutes: asleep.reduce(0) { $0 + $1.duration } / 60)

        let pieces = Self.heartRatePieces(asleep: asleep, days: days)
        heartRatePieces = pieces.count
        if pieces.count >= C.minimumPieces { sleepingHeartRate = Stats.median(pieces) }

        // Slow, paced breathing raises HRV for a while (Shao 2024), so readings inside a mindful session don't count.
        let readings = days.flatMap(\.hrv).filter {
            P.hrv.plausible($0.milliseconds) != nil && TimeGrid.contains(asleep, $0.date) && !TimeGrid.contains(mindful, $0.date)
        }
        hrv = HRVKind.allCases.compactMap { kind in
            let values = readings.filter { $0.kind == kind }.map { log($0.milliseconds) }
            guard let median = Stats.median(values) else { return nil }
            return NightHRV(kind: kind, lnMedian: median, readings: values.count,
                            lnSpread: values.count >= 3 ? Stats.sd(values) : nil)
        }

        func inNight(_ samples: [TimedSample], _ range: ClosedRange<Double>) -> [Double] {
            samples.filter { sample in
                range.plausible(sample.value) != nil
                    && asleep.contains { $0.start <= max(sample.start, sample.end) && sample.start <= $0.end }
            }.map(\.value)
        }
        let breaths = inNight(days.flatMap(\.respiratoryRate), P.respiratoryRate)
        respiratoryReadings = breaths.count
        respiratoryRate = Stats.mean(breaths)
        let oxygens = inNight(days.flatMap(\.oxygen), P.oxygen)
        oxygenReadings = oxygens.count
        if oxygens.count >= C.minimumOxygenReadings { oxygen = Stats.median(oxygens) }

        // One value per night: the one that covers most of this night, so a nap's value can't slip in.
        let night = DateInterval(start: first.start, end: last.end)
        func perNight(_ samples: [TimedSample]) -> Double? {
            samples.filter { $0.start <= night.end && max($0.start, $0.end) >= night.start }
                .max { TimeGrid.overlap(night, $0.start, $0.end) < TimeGrid.overlap(night, $1.start, $1.end) }?.value
        }
        wristTemperature = perNight(days.flatMap(\.wristTemperature).filter { P.wristTemperature.plausible($0.value) != nil })
        breathingDisturbances = perNight(days.flatMap(\.breathingDisturbances).filter { $0.value.isFinite && $0.value >= 0 })
        restingHeartRate = P.heartRate.plausible(days.first { $0.day == day }?.restingHeartRate)
    }

    /// Mean heart rate of every 5-minute piece that has readings while asleep.
    private static func heartRatePieces(asleep: [DateInterval], days: [HealthDay]) -> [Double] {
        var sums: [Int: (sum: Double, count: Double)] = [:]
        let pieceSeconds = Double(ReadinessConstants.Night.pieceMinutes) * 60
        for day in days {
            let start = day.start
            let mask = TimeGrid.minuteMask(start: start, count: day.minuteCount, intervals: asleep)
            for minute in mask.indices where mask[minute] {
                guard let rate = ReadinessConstants.Plausible.heartRate.plausible(day.heartRate[minute]) else { continue }
                let piece = Int(((start.timeIntervalSince1970 + Double(minute) * 60) / pieceSeconds).rounded(.down))
                let old = sums[piece] ?? (0, 0)
                sums[piece] = (old.sum + rate, old.count + 1)
            }
        }
        return sums.values.map { $0.sum / $0.count }
    }
}
