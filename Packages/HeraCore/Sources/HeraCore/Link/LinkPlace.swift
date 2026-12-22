import Foundation

// What the two devices remember about each other. All of it is kept in the archive, next to the rows it is about, and never in the
// settings: those come back with a backup, the archive doesn't. The rule: a Mac only deletes what the person has deleted. Whatever the
// iPhone has lost or never had stays there, because it can be the last copy.

/// Where the link stands. On the iPhone the epoch of its archive, on the Mac the epoch and how far it has got.
public struct LinkPlace: Codable, Equatable, Sendable {
    public private(set) var epoch: String?
    public private(set) var through: Date?
    /// iPhone: epochs that ended because the person deleted the data. Any other epoch a Mac comes with is from an archive that was lost.
    private var ended: [String] = []

    public init() {}

    // MARK: iPhone

    /// The epoch of this archive, a new one when there is none yet.
    public mutating func begin() -> String {
        let current = epoch ?? UUID().uuidString
        epoch = current
        return current
    }

    /// The person deletes the data. The next transfer passes that on. On the Mac: everything has to be sent again.
    public mutating func end() {
        if let epoch { ended.append(epoch) }
        epoch = nil
        through = nil
    }

    public struct Start: Equatable, Sendable {
        /// Send what has changed after this moment. nil = everything.
        public var since: Date?
        public var startsOver: Bool
        public var erases: Bool
    }

    /// What a Mac needs that says hello.
    public func start(for hello: LinkMessage.Hello) -> Start {
        guard let known = hello.epoch else { return Start(startsOver: true, erases: false) }
        return known == epoch ? Start(since: hello.through, startsOver: false, erases: false) : Start(startsOver: true, erases: ended.contains(known))
    }

    // MARK: Mac

    /// The place once these rows are saved. Refuses rows that go on with something this Mac doesn't have any more, because its copies
    /// were deleted in the middle of a transfer. The next one then starts over.
    public func after(_ rows: LinkMessage.Rows) throws -> LinkPlace {
        guard rows.startsOver || rows.epoch == epoch else { throw LinkError.unknownMessage }
        var next = LinkPlace()
        next.epoch = rows.epoch
        next.through = rows.through ?? (rows.startsOver ? nil : through)
        return next
    }
}

/// Tells "deleted by the person" from "not here": which lab reports and values were ever in this archive. A new or an older archive
/// after a restore doesn't remember the others, so they don't count as deleted.
public struct LinkEntries: Codable, Equatable, Sendable {
    private var known: Set<String> = []

    public init() {}

    /// Everything that was here once and isn't any more. What is in the trash counts as present: it travels as a row with a mark.
    public mutating func gone(present: [String]) -> [String] {
        known.formUnion(present)
        return known.subtracting(present).sorted()
    }
}
