import Foundation

/// What Hera is doing right now, for the sign in the bar.
public enum HeraWork: Equatable, Sendable {
    /// The newest days from Apple Health.
    case reading
    /// Days of the past.
    case history(done: Int, total: Int)
    /// 0…1 only when every day is calculated.
    case calculating(Double?)
    /// On the Mac: the iPhone is sending.
    case receiving
    case waitingForUnlock
    case readingFailed, calculatingFailed
    /// Earlier scores have changed.
    case news(FullRunReason)
}
