import Foundation
import HeraBase

/// Strain of one calendar day as it grew: the total reached at the end of each quarter hour since midnight.
public struct StrainCurve: Codable, Equatable, Sendable {
    /// First moment of the calendar day.
    public var start: Date
    /// 0…100, never falling. The first value belongs to 00:00–00:15.
    public var values: [Double]

    public init(start: Date, values: [Double]) {
        self.start = start
        self.values = values
    }

    /// When only the day's total is known: spread by effort above rest, else by steps, else evenly.
    public init(total: Double, over day: HealthDay) {
        let minutes = 0..<day.minuteCount
        let size = ReadinessConstants.Stress.binMinutes
        // 1 MET is sitting still, so only what lies above it counts.
        var shares = minutes.map { max(0, (day.effort[$0] ?? 1) - 1) }
        if shares.allSatisfy({ $0 == 0 }) { shares = minutes.map { max(0, day.steps[$0] ?? 0) } }
        if shares.allSatisfy({ $0 == 0 }) { shares = minutes.map { _ in 1 } }
        let sum = shares.reduce(0, +), total = total.isFinite ? max(0, total) : 0
        var reached = 0.0
        var values: [Double] = []
        for (minute, share) in shares.enumerated() {
            reached += share
            if minute % size == size - 1 || minute == shares.count - 1 { values.append(total * reached / sum) }
        }
        self.init(start: day.start, values: values)
    }
}

/// Focused work finished in Theo. One unit is 50 minutes, often an estimate typed by the person, not a measurement.
public struct FocusBlock: Codable, Equatable, Sendable {
    public var units: Double
    /// nil in older files: the units are then spread over the whole day so far.
    public var completedAt: Date?

    public init(units: Double, completedAt: Date? = nil) {
        self.units = units
        self.completedAt = completedAt
    }
}

/// What the next stretch of time starts with.
public struct EnergyState: Codable, Equatable, Sendable {
    /// 0…100.
    public var value: Double
    public var hoursAwake: Double
    /// Days simulated since the start value was a guess. From three on, the guess no longer matters.
    public var days: Int

    public init(value: Double = ReadinessConstants.Energy.unknownStart, hoursAwake: Double = 0, days: Int = 0) {
        self.value = value
        self.hoursAwake = hoursAwake
        self.days = days
    }
}

public struct EnergyPoint: Codable, Equatable, Sendable {
    public var date: Date
    /// 0…100.
    public var value: Double
    /// Nothing was measured in the quarter hour before; drawn dotted.
    public var isEstimated: Bool

    public init(date: Date, value: Double, isEstimated: Bool = false) {
        self.date = date
        self.value = value
        self.isEstimated = isEstimated
    }
}

/// The reasons behind Energy. The raw value is the `ScoreDriver.id`.
public enum EnergyDriver: String, Codable, CaseIterable, Sendable {
    case charge, awake, strain, stress, focus, mindful

    public var metric: MetricID? {
        switch self {
        case .charge: .timeAsleep
        case .awake: nil
        case .strain: .strain
        case .stress: .daytimeStress
        case .focus: .focusUnits
        case .mindful: .mindfulMinutes
        }
    }
}

/// Points gained and lost since the start of last night. Start + gains − losses = end.
public struct EnergyFlows: Codable, Equatable, Sendable {
    public var charge = 0.0
    public var mindful = 0.0
    public var awake = 0.0
    public var stress = 0.0
    public var strain = 0.0
    public var focus = 0.0

    public init() {}

    public var losses: Double { awake + stress + strain + focus }

    /// Signed: gains are positive, losses negative.
    public func effect(_ driver: EnergyDriver) -> Double {
        switch driver {
        case .charge: charge
        case .mindful: mindful
        case .awake: -awake
        case .stress: -stress
        case .strain: -strain
        case .focus: -focus
        }
    }
}

/// Energy of one day: an estimate of what is left, refilled by sleep and used up by being awake, Strain, Stress and focus.
public struct EnergyDay: Codable, Equatable, Sendable {
    public var day: DayKey
    public var window: DayWindow
    /// Value now, or at the end of a finished day. Driver effects are points since the start of last night.
    public var score: ScoreResult
    /// One point at the start of the window and one after each quarter hour.
    public var curve: [EnergyPoint]
    public var flows: EnergyFlows
    /// Value on waking up from the main sleep.
    public var wakeValue: Double?
    public var wakeTime: Date?
    /// Share of the last 24 hours that was measured, 0…1.
    public var measuredShare: Double
    /// Start of the next day; nil when this day couldn't be simulated.
    public var endState: EnergyState?

    public init(day: DayKey, window: DayWindow, score: ScoreResult, curve: [EnergyPoint] = [], flows: EnergyFlows = EnergyFlows(),
                wakeValue: Double? = nil, wakeTime: Date? = nil, measuredShare: Double = 0, endState: EnergyState? = nil) {
        self.day = day
        self.window = window
        self.score = score
        self.curve = curve
        self.flows = flows
        self.wakeValue = wakeValue
        self.wakeTime = wakeTime
        self.measuredShare = measuredShare
        self.endState = endState
    }

    /// Less than half was measured: label the number "Estimated".
    public var isEstimated: Bool { score.value != nil && measuredShare < ReadinessConstants.Energy.minimumMeasured }
    public var band: LevelBand? { score.value.map(LevelBand.init) }
}

/// Energy for the rest of the day, if it goes on as planned.
public struct EnergyForecast: Codable, Equatable, Sendable {
    /// From now to bedtime; the first point is now.
    public var curve: [EnergyPoint]
    public var atBedtime: Double

    public init(curve: [EnergyPoint], atBedtime: Double) {
        self.curve = curve
        self.atBedtime = atBedtime
    }
}
