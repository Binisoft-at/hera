import Foundation
import Testing
@testable import HeraBase
@testable import HeraLoad

/// Made-up people and days. The reference person has 55 at rest and a max of 185.
enum Make {
    static let utc = TimeZone(identifier: "UTC")!
    static let vienna = TimeZone(identifier: "Europe/Vienna")!
    static let day = DayKey("2026-03-10")!
    static let man = Profile(birthDay: DayKey("1991-01-15"), sex: .male)

    static func anchors(rest: Double = 55, max: Double = 185, sigma: Double = 3, days: Int = 28, source: MaxHeartRateSource = .observed,
                        peaks: Int = 3) -> HeartAnchors {
        HeartAnchors(resting: rest, restingDays: days,
                     maximum: MaxHeartRate(bpm: max, sigma: sigma, source: source, effectiveFrom: DayKey("2026-03-01")!, allOutPeaks: peaks))
    }

    static func empty(_ day: DayKey = Make.day, zone: TimeZone = Make.utc) -> HealthDay {
        HealthDay(day: day, timeZoneID: zone.identifier, minuteCount: day.minuteCount(in: zone))
    }

    static func time(_ minute: Double, _ day: DayKey = Make.day, zone: TimeZone = Make.utc) -> Date {
        day.start(in: zone).addingTimeInterval(minute * 60)
    }

    static func workout(_ kind: ActivityKind, from: Double, minutes: Double, effort: Double? = nil, kcal: Double? = nil,
                        peak: Double? = nil, sets: Int? = nil, session: UUID? = nil, day: DayKey = Make.day) -> WorkoutRecord {
        WorkoutRecord(kind: kind, start: time(from, day), end: time(from + minutes, day), activeKcal: kcal, effort: effort,
                      peakHeartRate: peak, georgeSessionID: session, georgeCompletedSets: sets)
    }

    /// Long after the day is over.
    static let later = DayKey("2026-04-01")!.start(in: utc)

    static func strain(_ day: HealthDay, previous: HealthDay? = nil, sessions: [StrengthSession] = [], anchors: HeartAnchors = anchors(),
                       profile: Profile = man, now: Date = later) -> StrainDay {
        StrainEngine.day(day, previous: previous, sessions: sessions, anchors: anchors, profile: profile, now: now)
    }

    static func sets(_ count: Int, _ exercise: String = "Bench press", kind: StrengthSession.SetKind = .working, rir: Double? = nil,
                     rpe: Double? = nil, muscles: [MuscleShare] = [.init(.chest, 1), .init(.triceps, 0.5), .init(.shoulders, 0.5)])
        -> [StrengthSession.SetEntry] {
        Array(repeating: .init(exercise: exercise, kind: kind, rpe: rpe, rir: rir, muscles: muscles), count: count)
    }

    static func session(from: Double, minutes: Double, day: DayKey = Make.day, effort: Double? = nil,
                        _ sets: [StrengthSession.SetEntry]) -> StrengthSession {
        StrengthSession(title: "Test", start: time(from, day), end: time(from + minutes, day), effort: effort, sets: sets)
    }

    static func series(_ values: [Double?], endingOn last: DayKey) -> [DayKey: Double] {
        var result: [DayKey: Double] = [:]
        for (index, value) in values.enumerated() { result[last - (values.count - 1 - index)] = value }
        return result
    }
}

extension HealthDay {
    mutating func pulse(_ bpm: Double, from: Int, minutes: Int, moving: Bool? = nil) {
        for minute in from..<(from + minutes) {
            heartRate[minute] = bpm
            if let moving { motion[minute] = moving ? 1 : 0 }
        }
    }
}

func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.1) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }

/// Same numbers on every run.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

struct Golden: Decodable {
    struct Rate: Decodable { var x, male, female: Double }
    struct Day: Decodable {
        var status: String
        var week, usual, ratio: Double?
        var low, high: Double
    }
    struct Person: Decodable {
        var loads, recovery: [Double?]
        var days: [Day]
    }
    var rates: [Rate]
    var people: [Person]

    /// Written by an independent implementation of the rules.
    static func load() throws -> Golden {
        let url = try #require(Bundle.module.url(forResource: "golden", withExtension: "json", subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }
}
