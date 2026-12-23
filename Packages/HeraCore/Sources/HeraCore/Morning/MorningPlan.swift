import Foundation
import HeraBase

/// What was already said about a morning. It stays on the device and has no health value in it.
public struct MorningMemory: Codable, Equatable, Sendable {
    public var day: DayKey
    /// When the message comes or came. nil while there is none.
    public var tellAt: Date?
    public var sign: WakeSign?
    /// The person has looked at the night in Hera, so there is nothing left to tell.
    public var isSeen: Bool

    public init(day: DayKey, tellAt: Date? = nil, sign: WakeSign? = nil, isSeen: Bool = false) {
        self.day = day
        self.tellAt = tellAt
        self.sign = sign
        self.isSeen = isSeen
    }

    public func isTold(at now: Date) -> Bool { tellAt.map { $0 <= now } ?? false }
}

/// One message a morning, at the right moment. Pure logic: the app only does what comes out of it.
public enum MorningStep: Equatable, Sendable {
    /// Everything is as it should be.
    case nothing
    /// Takes away a message that is waiting or still lying there.
    case withdraw
    /// Sends the message or changes the one that is waiting. `at` nil: now.
    case tell(at: Date?, isQuiet: Bool)
    /// The message has been there already. If it is still lying there, it gets the new numbers without a sound.
    case correct

    /// A message about the night in the afternoon helps nobody.
    static let tooLate: TimeInterval = 5 * 3_600
    /// The night has been on the screen for this long, so it was seen. Whoever unlocks the iPhone with Hera still open from the evening and
    /// goes on to something else hasn't seen it.
    public static let seenAfter: TimeInterval = 20
    /// While Hera is on the screen, the message waits a little for that.
    static let waitWhileOpen: TimeInterval = 60
    /// iOS doesn't take a moment that is almost over.
    static let shortest: TimeInterval = 5

    /// - Parameters:
    ///   - shownFor: how long the finished night has been on the screen in Hera. nil: Hera isn't open.
    public static func next(_ state: WakeState, on day: DayKey, memory: MorningMemory?, shownFor: TimeInterval?, now: Date) -> (step: MorningStep, memory: MorningMemory) {
        var memory = memory.flatMap { $0.day == day ? $0 : nil } ?? MorningMemory(day: day)
        let isTold = memory.isTold(at: now), isWaiting = memory.tellAt != nil && !isTold
        guard !memory.isSeen else { return (.nothing, memory) }
        switch state {
        case .noNight, .asleep:
            // Asleep again after a message: that one was right when it came.
            guard isWaiting else { return (.nothing, memory) }
            (memory.tellAt, memory.sign) = (nil, nil)
            return (.withdraw, memory)
        case .awake(let awake):
            if let shownFor, shownFor >= seenAfter {
                memory.isSeen = true
                return (memory.tellAt == nil ? .nothing : .withdraw, memory)
            }
            if isTold { return (.correct, memory) }
            guard now.timeIntervalSince(awake.since) <= tooLate else {
                memory.tellAt = nil
                return (isWaiting ? .withdraw : .nothing, memory)
            }
            let tellAt = shownFor == nil ? awake.tellAt : max(awake.tellAt, now.addingTimeInterval(waitWhileOpen))
            let isNow = tellAt.timeIntervalSince(now) < shortest
            memory.tellAt = isNow ? now : tellAt
            memory.sign = awake.sign
            return (.tell(at: isNow ? nil : tellAt, isQuiet: awake.isQuiet), memory)
        }
    }
}

/// `<group>/Hera/morning.json`: tells Serena that Hera speaks about the night, so nobody hears it twice. No health value in it.
public struct MorningFile: Codable, Equatable, Sendable {
    public static let name = "morning.json"

    public var v = 1
    public var source = "hera"
    /// Hera's message is switched on, and iOS lets her send it.
    public var sends: Bool
    public var sentDay: String?
    public var sentAt: String?
    public var writtenAt: String

    public init(sends: Bool, memory: MorningMemory?, now: Date, timeZone: TimeZone = .current) {
        let stamp = ISO8601DateFormatter()
        stamp.timeZone = timeZone
        self.sends = sends
        if let memory, let told = memory.tellAt, told <= now {
            sentDay = memory.day.text
            sentAt = stamp.string(from: told)
        }
        writtenAt = stamp.string(from: now)
    }

    /// Serena takes a file that is days old as one of an app that is gone. So it is written again on every day, also when nothing is new.
    public func isWorthWriting(over old: MorningFile?) -> Bool {
        guard let old else { return true }
        return old.v != v || old.sends != sends || old.sentDay != sentDay || old.sentAt != sentAt || old.writtenAt.prefix(10) != writtenAt.prefix(10)
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
