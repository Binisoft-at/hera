import Foundation
import HeraBase

/// What Serena knows about getting up. The alarm is hers, so she is the first to know when it was stopped.
/// `<group>/Serena/hera/wake.json`: she writes it, Hera only reads it. There is no health value in it.
public struct SerenaWake: Equatable, Sendable {
    /// The day somebody wakes up on.
    public var day: DayKey
    /// The first sign of being up. nil while the night goes on, and after "snooze" or going back to bed.
    public var awakeAt: Date?
    /// The alarm was stopped, not only an app opened.
    public var isAlarm: Bool
    /// The next time it rings, when an alarm is set.
    public var nextAlarm: Date?

    public init(day: DayKey, awakeAt: Date? = nil, isAlarm: Bool = false, nextAlarm: Date? = nil) {
        self.day = day
        self.awakeAt = awakeAt
        self.isAlarm = isAlarm
        self.nextAlarm = nextAlarm
    }

    static let path = "Serena/hera/wake.json"
    private static let knownVersion = 1
    private static let maxSize = 16 * 1024

    private struct File: Decodable {
        var v: Int
        var source: String
        var day: String
        var awakeAt: String?
        var by: String?
        var nextAlarm: String?
    }

    /// nil when there is no file, or none that can be used. Then Hera finds out by herself.
    /// - Parameter group: the shared folder of the Binisoft apps.
    public static func read(in group: URL) -> SerenaWake? {
        guard let data = try? Data(contentsOf: group.appendingPathComponent(path)) else { return nil }
        return read(data)
    }

    static func read(_ data: Data) -> SerenaWake? {
        guard data.count <= maxSize, let file = try? JSONDecoder().decode(File.self, from: data), file.v == knownVersion, file.source == "serena",
              let day = DayKey(file.day) else { return nil }
        let dates = ISO8601DateFormatter()
        let isAlarm = file.by.map { $0.hasPrefix("alarm") } ?? false
        return SerenaWake(day: day, awakeAt: file.awakeAt.flatMap(dates.date), isAlarm: isAlarm, nextAlarm: file.nextAlarm.flatMap(dates.date))
    }
}
