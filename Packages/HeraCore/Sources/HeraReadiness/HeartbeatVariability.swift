import Foundation
import HeraBase

/// One heartbeat of a recording.
public struct Heartbeat: Codable, Hashable, Sendable {
    /// Seconds since the recording began.
    public var time: Double
    /// The watch missed something between the beat before and this one.
    public var precededByGap: Bool

    public init(time: Double, precededByGap: Bool = false) {
        self.time = time
        self.precededByGap = precededByGap
    }
}

/// Heart rate variability (RMSSD) from single heartbeats.
public enum HeartbeatVariability {
    /// Successive differences that survived the cleaning.
    struct Differences: Equatable {
        var used = 0
        var possible = 0
        var squares = 0.0
        var rmssd: Double? { used > 0 ? (squares / Double(used)).squareRoot() : nil }
    }

    /// RMSSD in milliseconds, or nil when the recording is too short or too patchy. A single wrong beat can raise the
    /// result several times over, so unlikely intervals are dropped instead of averaged in.
    public static func rmssd(_ beats: [Heartbeat]) -> Double? {
        typealias C = ReadinessConstants.Beats
        let result = differences(beats)
        guard result.used >= C.minimumDifferences,
              Double(result.used) >= C.minimumShare * Double(result.possible) else { return nil }
        return result.rmssd
    }

    static func differences(_ beats: [Heartbeat]) -> Differences {
        typealias C = ReadinessConstants.Beats
        var result = Differences()
        guard beats.count > 2 else { return result }
        result.possible = beats.count - 2
        var previous: Double?
        for (before, beat) in zip(beats, beats.dropFirst()) {
            let interval = beat.precededByGap ? nil : C.interval.plausible((beat.time - before.time) * 1_000)
            if let interval, let previous, abs(interval - previous) <= C.maximumStep * previous {
                result.used += 1
                result.squares += (interval - previous) * (interval - previous)
            }
            previous = interval
        }
        return result
    }
}
