import Foundation
import HeraBase
import SerenaCore
@testable import HeraSleep

/// Made-up nights as Apple Health would hold them, and the way Serena's app takes from there.
enum SleepFixture {
    static let vienna = TimeZone(identifier: "Europe/Vienna")!
    static let clock = DayClock(timeZone: vienna)
    static let watch = SleepSource(id: "com.apple.health.watch", name: "Apple Watch", kind: .appleWatch)
    static let phone = SleepSource(id: "com.apple.health.phone", name: "iPhone", kind: .iPhone)
    static let app = SleepSource(id: "com.example.sleep", name: "Sleep App", kind: .app)
    static let ring = SleepSource(id: "com.ouraring.oura", name: "Oura", kind: .ring)
    static let last = DayKey(year: 2026, month: 11, day: 22)

    static func at(_ day: DayKey, _ time: String) -> Date { ClockTime(time)!.date(on: day, timeZone: vienna) }

    static func record(_ start: Date, _ end: Date, _ stage: SleepStageKind, _ source: SleepSource = watch) -> SleepSegmentRecord {
        SleepSegmentRecord(start: start, end: end, stage: stage, sourceID: source.id, sourceName: source.name,
                           productType: source.kind == .appleWatch ? "Watch7,3" : source.kind == .iPhone ? "iPhone17,1" : nil)
    }

    /// Hera's days from sleep records: each record on the day it starts, one empty day more on both ends.
    static func days(_ records: [SleepSegmentRecord], strain: [DayStrain] = [], timeZone: TimeZone = vienna) -> [HealthDay] {
        let grouped = Dictionary(grouping: records) { DayKey($0.start, timeZone: timeZone) }
        let load = Dictionary(uniqueKeysWithValues: strain.map { (DayKey($0.day)!, $0) })
        let keys = Set(grouped.keys).union(load.keys)
        guard let first = keys.min(), let last = keys.max() else { return [] }
        return DayKey.range(first - 1, last + 1).map { key in
            var day = HealthDay(day: key, timeZoneID: timeZone.identifier, minuteCount: key.minuteCount(in: timeZone))
            day.sleep = grouped[key] ?? []
            day.totals[.exerciseMinutes] = load[key]?.exerciseMinutes
            day.totals[.activeEnergy] = load[key]?.activeEnergy
            return day
        }
    }

    /// What Serena shows for the same records, step by step as her app does it: the sources, the nights, the diary, the analysis.
    static func serena(_ records: [SleepSegmentRecord], strain: [DayStrain] = [], logs: [NightLog] = [],
                       settings: SerenaSettings = SerenaSettings(), now: Date) -> SleepAnalysis {
        let samples = records.map { SleepSample(start: $0.start, end: $0.end, stage: SleepStage($0.stage), source: $0.sourceID) }
        let sources = records.map { SleepSource.health(bundleID: $0.sourceID, name: $0.sourceName, productType: $0.productType) }
        let built = NightBuilder.build(samples, sources: Array(Set(sources)), priority: settings.sourcePriority,
                                       ignored: Set(settings.ignoredSources), clock: clock)
        return DayAnalysis.run(AnalysisInput(nights: built.nights, naps: built.naps, strain: strain,
                                             logs: Array(NightFlow.nights(logs, clock: clock).values), settings: settings,
                                             clock: clock, now: now, inBedOnly: built.inBedOnly))
    }

    /// The same entered times for both: Hera's notes as Serena's diary.
    static func logs(_ notes: [DayKey: SleepNote]) -> [NightLog] { notes.map { $0.value.log(wakeDay: $0.key) } }

    /// Serena's demo nights as Apple Health records.
    static func demo(nights: Int = 45) -> (records: [SleepSegmentRecord], strain: [DayStrain], originals: [HealthDayRecord]) {
        let originals = DemoSleep.records(endingOn: last.text, nights: nights, clock: clock)
        var records: [SleepSegmentRecord] = []
        for original in originals {
            records += original.night?.segments.map { record($0.start, $0.end, SleepStageKind($0.stage)) } ?? []
            for nap in original.naps {
                // The minutes awake of a nap lie in its middle, so its start and end stay the same.
                let half = nap.asleepMinutes * 30
                records += [record(nap.start, nap.start + half, .core), record(nap.end - half, nap.end, .core)]
            }
        }
        return (records, originals.compactMap(\.strain), originals)
    }

    /// One plain night: `asleep` hours, waking at `wake`, one break of `awake` minutes, with stages.
    static func night(_ day: DayKey, wake: String = "06:45", asleep: Double = 7.5, awake: Double = 10,
                      stages: Bool = true) -> [SleepSegmentRecord] {
        let end = at(day, wake), half = asleep * 1_800
        let start = end.addingTimeInterval(-asleep * 3_600 - awake * 60)
        var cursor = start
        func part(_ stage: SleepStageKind, _ seconds: Double) -> SleepSegmentRecord {
            defer { cursor += seconds }
            return record(cursor, cursor + seconds, stages || stage == .awake ? stage : .unspecified)
        }
        return [part(.core, half * 0.45), part(.deep, half * 0.35), part(.rem, half * 0.2), part(.awake, awake * 60),
                part(.core, half * 0.65), part(.rem, half * 0.25), part(.core, half * 0.1)].filter { $0.end > $0.start }
    }

    static func nights(_ count: Int, endingOn day: DayKey = last, asleep: (Int) -> Double = { _ in 7.5 }) -> [SleepSegmentRecord] {
        (0..<count).flatMap { night(day - $0, asleep: asleep($0)) }
    }
}

/// SplitMix64, so every run sees the same made-up numbers.
struct TestRandom: RandomNumberGenerator {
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
