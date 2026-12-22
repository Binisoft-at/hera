import Foundation

/// One number per minute of a local day, or nothing for a minute without data. Stored as compact integers.
public struct MinuteTrack: Equatable, Codable, Sendable {
    private static let missing = Int16.min
    /// Values are kept with one decimal.
    private static let scale = 10.0
    private var storage: [Int16]

    public init(count: Int = 1_440) { storage = Array(repeating: Self.missing, count: max(0, count)) }

    public init(_ values: [Double?]) { storage = values.map(Self.pack) }

    public var count: Int { storage.count }
    public var values: [Double?] { storage.map { $0 == Self.missing ? nil : Double($0) / Self.scale } }
    public var known: Int { storage.lazy.filter { $0 != Self.missing }.count }
    public var isEmpty: Bool { known == 0 }

    public subscript(minute: Int) -> Double? {
        get {
            guard storage.indices.contains(minute), storage[minute] != Self.missing else { return nil }
            return Double(storage[minute]) / Self.scale
        }
        set {
            guard storage.indices.contains(minute) else { return }
            storage[minute] = Self.pack(newValue)
        }
    }

    private static func pack(_ value: Double?) -> Int16 {
        guard let value, value.isFinite else { return missing }
        return Int16(Stats.clamp((value * scale).rounded(), -32_000, 32_000))
    }

    public init(from decoder: Decoder) throws {
        let data = try decoder.singleValueContainer().decode(Data.self)
        var result = [Int16]()
        result.reserveCapacity(data.count / 2)
        var iterator = data.makeIterator()
        while let low = iterator.next(), let high = iterator.next() {
            result.append(Int16(bitPattern: UInt16(low) | UInt16(high) << 8))
        }
        storage = result
    }

    public func encode(to encoder: Encoder) throws {
        var data = Data(capacity: storage.count * 2)
        for value in storage {
            let bits = UInt16(bitPattern: value)
            data.append(UInt8(bits & 0xFF))
            data.append(UInt8(bits >> 8))
        }
        var container = encoder.singleValueContainer()
        try container.encode(data)
    }
}

/// A measured value with its time.
public struct TimedSample: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var value: Double

    public init(start: Date, end: Date? = nil, value: Double) {
        self.start = start
        self.end = end ?? start
        self.value = value
    }
}

/// The three ways to get heart rate variability. They are never mixed or converted; each has its own baseline.
public enum HRVKind: String, Codable, CaseIterable, Sendable {
    /// Written by the newest watches from iOS 27 on.
    case nativeRMSSD
    /// Computed by Hera from single heartbeats.
    case beatRMSSD
    case sdnn
}

public struct HRVSample: Codable, Hashable, Sendable {
    public var kind: HRVKind
    public var date: Date
    public var milliseconds: Double

    public init(kind: HRVKind, date: Date, milliseconds: Double) {
        self.kind = kind
        self.date = date
        self.milliseconds = milliseconds
    }
}

public enum SleepStageKind: String, Codable, CaseIterable, Sendable {
    case inBed, awake, rem, core, deep, unspecified

    public var title: String {
        switch self {
        case .inBed: tr("In bed", "Im Bett")
        case .awake: tr("Awake", "Wach")
        case .rem: "REM"
        case .core: tr("Core", "Leicht")
        case .deep: tr("Deep", "Tief")
        case .unspecified: tr("Asleep", "Schlaf")
        }
    }
}

/// One sleep sample as Apple Health stores it.
public struct SleepSegmentRecord: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var stage: SleepStageKind
    public var sourceID: String
    public var sourceName: String
    /// For example "Watch7,3"; tells a watch from a phone.
    public var productType: String?

    public init(start: Date, end: Date, stage: SleepStageKind, sourceID: String, sourceName: String, productType: String? = nil) {
        self.start = start
        self.end = end
        self.stage = stage
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.productType = productType
    }
}

public enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case strength, functionalStrength, core, hiit, mixedCardio, stretching, yoga, pilates, mobility
    case walking, hiking, running, cycling, swimming, rowing, stairs, elliptical, crossCountrySkiing, downhillSkiing
    case tennis, racket, football, basketball, volleyball, climbing, dance, martialArts, golf, mindAndBody, other

    public var title: String {
        switch self {
        case .strength: tr("Strength training", "Krafttraining")
        case .functionalStrength: tr("Functional strength", "Funktionelles Krafttraining")
        case .core: tr("Core training", "Rumpftraining")
        case .hiit: "HIIT"
        case .mixedCardio: tr("Mixed cardio", "Gemischtes Cardio")
        case .stretching: tr("Stretching", "Dehnen")
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .mobility: tr("Mobility", "Mobilität")
        case .walking: tr("Walk", "Spaziergang")
        case .hiking: tr("Hike", "Wanderung")
        case .running: tr("Run", "Laufen")
        case .cycling: tr("Ride", "Radfahren")
        case .swimming: tr("Swim", "Schwimmen")
        case .rowing: tr("Rowing", "Rudern")
        case .stairs: tr("Stairs", "Stiegensteigen")
        case .elliptical: tr("Elliptical", "Crosstrainer")
        case .crossCountrySkiing: tr("Cross-country skiing", "Langlaufen")
        case .downhillSkiing: tr("Skiing", "Skifahren")
        case .tennis: "Tennis"
        case .racket: tr("Racket sport", "Schlägersport")
        case .football: tr("Football", "Fußball")
        case .basketball: "Basketball"
        case .volleyball: "Volleyball"
        case .climbing: tr("Climbing", "Klettern")
        case .dance: tr("Dance", "Tanzen")
        case .martialArts: tr("Martial arts", "Kampfsport")
        case .golf: "Golf"
        case .mindAndBody: tr("Mind and body", "Körper und Geist")
        case .other: tr("Workout", "Training")
        }
    }

    public var symbol: String {
        switch self {
        case .strength: "figure.strengthtraining.traditional"
        case .functionalStrength: "figure.strengthtraining.functional"
        case .core: "figure.core.training"
        case .hiit: "figure.highintensity.intervaltraining"
        case .mixedCardio: "figure.mixed.cardio"
        case .stretching: "figure.flexibility"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .mobility: "figure.cooldown"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .rowing: "figure.rower"
        case .stairs: "figure.stairs"
        case .elliptical: "figure.elliptical"
        case .crossCountrySkiing: "figure.skiing.crosscountry"
        case .downhillSkiing: "figure.skiing.downhill"
        case .tennis: "figure.tennis"
        case .racket: "figure.badminton"
        case .football: "figure.outdoor.soccer"
        case .basketball: "figure.basketball"
        case .volleyball: "figure.volleyball"
        case .climbing: "figure.climbing"
        case .dance: "figure.dance"
        case .martialArts: "figure.martial.arts"
        case .golf: "figure.golf"
        case .mindAndBody: "figure.mind.and.body"
        case .other: "figure.mixed.cardio"
        }
    }

    public var isStrength: Bool { self == .strength || self == .functionalStrength || self == .core }
}

public struct WorkoutRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: ActivityKind
    public var title: String?
    public var start: Date
    public var end: Date
    /// Moments without the pauses. Empty means start…end.
    public var activeParts: [DateInterval]
    public var activeKcal: Double?
    public var distanceMeters: Double?
    /// 1…10, rated by the person.
    public var effort: Double?
    /// 1…10, estimated by the watch.
    public var estimatedEffort: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    /// Highest 30-second rolling median with at least 4 samples in the window.
    public var peakHeartRate: Double?
    public var sourceName: String?
    /// George's session, when he recorded the workout.
    public var georgeSessionID: UUID?
    public var georgeCompletedSets: Int?

    public init(id: UUID = UUID(), kind: ActivityKind, title: String? = nil, start: Date, end: Date,
                activeParts: [DateInterval] = [], activeKcal: Double? = nil, distanceMeters: Double? = nil,
                effort: Double? = nil, estimatedEffort: Double? = nil, averageHeartRate: Double? = nil,
                maxHeartRate: Double? = nil, peakHeartRate: Double? = nil, sourceName: String? = nil,
                georgeSessionID: UUID? = nil, georgeCompletedSets: Int? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.start = start
        self.end = end
        self.activeParts = activeParts
        self.activeKcal = activeKcal
        self.distanceMeters = distanceMeters
        self.effort = effort
        self.estimatedEffort = estimatedEffort
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.peakHeartRate = peakHeartRate
        self.sourceName = sourceName
        self.georgeSessionID = georgeSessionID
        self.georgeCompletedSets = georgeCompletedSets
    }

    public var parts: [DateInterval] { activeParts.isEmpty ? [DateInterval(start: start, end: max(start, end))] : activeParts }
    public var activeMinutes: Double { parts.reduce(0) { $0 + $1.duration } / 60 }
    public var bestEffort: Double? { effort ?? estimatedEffort }
}

/// Everything Hera read from Apple Health for one local calendar day. A record belongs to the day on which it starts,
/// so engines that need a whole night read the day before as well. Device only, never synced.
public struct HealthDay: Codable, Equatable, Sendable {
    public var day: DayKey
    public var timeZoneID: String
    /// Mean heart rate per minute (bpm).
    public var heartRate: MinuteTrack
    /// 1 = moving, 0 = still, as the watch marked the heart rate sample. Missing where it said nothing.
    public var motion: MinuteTrack
    /// Steps per minute.
    public var steps: MinuteTrack
    /// Physical effort in MET per minute.
    public var effort: MinuteTrack
    /// Day totals, averages or latest values, in the unit of `MetricID.info`.
    public var totals: [MetricID: Double]
    public var workouts: [WorkoutRecord]
    public var sleep: [SleepSegmentRecord]
    public var hrv: [HRVSample]
    public var respiratoryRate: [TimedSample]
    /// Percent, 0…100.
    public var oxygen: [TimedSample]
    /// °C, one per night.
    public var wristTemperature: [TimedSample]
    /// Events per hour, one per night.
    public var breathingDisturbances: [TimedSample]
    public var restingHeartRate: Double?
    public var mindful: [DateInterval]
    /// −1…1 with time.
    public var mood: [TimedSample]
    /// Caffeine doses in mg.
    public var caffeine: [TimedSample]
    /// Sound level (dBA) with time, for the night.
    public var sound: [TimedSample]
    /// Minutes of daylight with time, for the morning light.
    public var daylight: [TimedSample]
    /// When this was read, so a day can be read again while late samples may still arrive.
    public var readAt: Date?

    public init(day: DayKey, timeZoneID: String = TimeZone.current.identifier, minuteCount: Int = 1_440) {
        self.day = day
        self.timeZoneID = timeZoneID
        heartRate = MinuteTrack(count: minuteCount)
        motion = MinuteTrack(count: minuteCount)
        steps = MinuteTrack(count: minuteCount)
        effort = MinuteTrack(count: minuteCount)
        totals = [:]
        workouts = []
        sleep = []
        hrv = []
        respiratoryRate = []
        oxygen = []
        wristTemperature = []
        breathingDisturbances = []
        restingHeartRate = nil
        mindful = []
        mood = []
        caffeine = []
        sound = []
        daylight = []
        readAt = nil
    }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
    public var start: Date { DayStarts.shared.start(of: day, in: timeZoneID) }
    public var minuteCount: Int { heartRate.count }

    /// The minute of the day a moment falls in, or nil when it is on another day.
    public func minute(of date: Date) -> Int? {
        let minute = Int((date.timeIntervalSince(start) / 60).rounded(.down))
        return (0..<minuteCount).contains(minute) ? minute : nil
    }

    /// Minutes of this day covered by an interval, cut at the day's ends.
    public func minutes(of interval: DateInterval) -> Range<Int> {
        let first = Int((interval.start.timeIntervalSince(start) / 60).rounded(.down))
        let last = Int((interval.end.timeIntervalSince(start) / 60).rounded(.up))
        let low = min(max(first, 0), minuteCount)
        return low..<max(low, min(last, minuteCount))
    }

    public var hasAnything: Bool {
        !heartRate.isEmpty || !steps.isEmpty || !effort.isEmpty || !totals.isEmpty || !workouts.isEmpty || !sleep.isEmpty
            || !hrv.isEmpty || restingHeartRate != nil
    }
}

/// Remembers when days begin. Reading a day asks for it once per minute of data, and the calendar is slow to answer.
private final class DayStarts: @unchecked Sendable {
    static let shared = DayStarts()

    private struct Key: Hashable {
        let day: DayKey
        let zone: String
    }

    private let lock = NSLock()
    private var known: [Key: Date] = [:]

    func start(of day: DayKey, in zone: String) -> Date {
        let key = Key(day: day, zone: zone)
        lock.lock()
        defer { lock.unlock() }
        if let start = known[key] { return start }
        let start = day.start(in: TimeZone(identifier: zone) ?? .current)
        if known.count > 20_000 { known = [:] }
        known[key] = start
        return start
    }
}
