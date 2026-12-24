import Foundation
import HeraBase

/// What a look at the score file of Maria, George or Nina found.
public struct SisterLook: Equatable, Sendable {
    /// When the app wrote what Hera has now. nil when it doesn't deliver.
    public var writtenAt: Date?
    public var changedKinds: Set<SisterScoreKind>
    /// The first day with another score than before. nil when nothing has changed.
    public var firstChanged: DayKey?
    /// Shown on the page of the connected apps.
    public var problem: ExchangeScan.Problem?

    public init(writtenAt: Date? = nil, changedKinds: Set<SisterScoreKind> = [], firstChanged: DayKey? = nil, problem: ExchangeScan.Problem? = nil) {
        self.writtenAt = writtenAt
        self.changedKinds = changedKinds
        self.firstChanged = firstChanged
        self.problem = problem
    }
}

public extension DayCalculator {
    /// Reads the score file of an app when it has changed. Nothing is read yet.
    /// - Parameter group: the shared folder of the Binisoft apps.
    func readSister(_ app: SiblingApp, in group: URL) async throws -> SisterLook { SisterLook() }
}
