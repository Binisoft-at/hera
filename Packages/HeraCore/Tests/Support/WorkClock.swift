import Foundation

/// Measures the computing time of the current thread, not the time on the wall. Speed limits in tests then hold on a busy
/// machine too, and still fail when the code itself gets slow. Only for code that doesn't wait or change threads.
public struct WorkClock: Clock {
    public struct Instant: InstantProtocol {
        var offset: Duration
        public func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        public func duration(to other: Instant) -> Duration { other.offset - offset }
        public static func < (a: Instant, b: Instant) -> Bool { a.offset < b.offset }
        public static func - (end: Instant, start: Instant) -> Duration { start.duration(to: end) }
    }

    public init() {}

    public var now: Instant {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Instant(offset: .seconds(Int64(time.tv_sec)) + .nanoseconds(Int64(time.tv_nsec)))
    }

    public var minimumResolution: Duration { .microseconds(1) }

    /// Work can't be waited for.
    public func sleep(until deadline: Instant, tolerance: Duration?) async throws {}
}
