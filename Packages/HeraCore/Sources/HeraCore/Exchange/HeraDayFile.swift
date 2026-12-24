import Foundation
import HeraBase

/// What Hera tells the other Binisoft apps on this device about the last 14 days. Never the Health Score: it would travel in a circle.
public struct HeraDayFile: Codable, Equatable, Sendable {
    public static let version = 1

    /// Whole numbers. What isn't known is left out, never 0.
    public struct Day: Codable, Equatable, Sendable {
        public var day: DayKey
        public var mode: DayMode
        public var recovery, sleep, strain, strainLow, strainHigh, stress, energy: Int?
        public var asleepMin, needMin: Int?
        /// 1…5.
        public var mood: Int?

        public init(day: DayKey, mode: DayMode = .normal, recovery: Int? = nil, sleep: Int? = nil, strain: Int? = nil, strainLow: Int? = nil,
                    strainHigh: Int? = nil, stress: Int? = nil, energy: Int? = nil, asleepMin: Int? = nil, needMin: Int? = nil, mood: Int? = nil) {
            self.day = day
            self.mode = mode
            self.recovery = recovery
            self.sleep = sleep
            self.strain = strain
            self.strainLow = strainLow
            self.strainHigh = strainHigh
            self.stress = stress
            self.energy = energy
            self.asleepMin = asleepMin
            self.needMin = needMin
            self.mood = mood
        }
    }

    public var v = Self.version
    public var source = "hera"
    public var appVersion: String
    public var writtenAt: Date
    public var timeZone: String
    /// Newest last.
    public var days: [Day]

    public init(appVersion: String, writtenAt: Date, timeZone: String, days: [Day]) {
        self.appVersion = appVersion
        self.writtenAt = writtenAt
        self.timeZone = timeZone
        self.days = days
    }
}
