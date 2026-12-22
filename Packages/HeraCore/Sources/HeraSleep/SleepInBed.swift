import Foundation
import HeraBase
internal import SerenaCore

/// Time in bed without any sleep recorded, for example from an iPhone alone. It is not a night: without sleep there is nothing
/// to judge, so it has no score and adds nothing to the need or the sleep bank.
public struct SleepInBed: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var sourceName: String

    public init(start: Date, end: Date, sourceName: String) {
        self.start = start
        self.end = end
        self.sourceName = sourceName
    }

    public var explanation: String {
        tr("\(sourceName) only wrote down the time in bed for this night. Without sleep there is no sleep score.",
           "\(sourceName) hat für diese Nacht nur die Zeit im Bett aufgezeichnet. Ohne Schlaf gibt es keinen Schlafwert.")
    }
}

/// What was recorded apart from the nights.
public struct SleepAside: Equatable, Sendable {
    /// By the day they were taken on.
    public var naps: [DayKey: [SleepNap]]
    /// By the day of getting up. A night the person entered for the same day counts instead.
    public var inBedOnly: [DayKey: SleepInBed]
}

public extension SleepEngine {
    static func aside(days: [HealthDay], settings: SleepSettings = SleepSettings(), timeZone: TimeZone) -> SleepAside {
        let history = SleepHistory(days: days, notes: [:], profile: Profile(), settings: settings, timeZone: timeZone, from: nil)
        let inBed = history.inBedOnly.map { number, night in
            (DayKey(number: number), SleepInBed(start: night.start, end: night.end, sourceName: night.source.displayName))
        }
        return SleepAside(naps: Dictionary(grouping: history.naps, by: { DayKey(number: $0.number) }).mapValues { $0.map { SleepNap($0.nap) } },
                          inBedOnly: Dictionary(inBed) { first, _ in first })
    }
}
