import Foundation
import HeraBase
internal import SerenaCore

/// What one file of Serena brings: her last nights and the need for tonight.
public struct SerenaDelivery: Equatable, Sendable {
    public var writtenAt: Date
    /// The clock its days were counted with.
    public var timeZone: TimeZone
    /// Oldest first.
    public var nights: [SerenaNight]
    public var tonight: SerenaTonight?
    /// Broken nights that were left out.
    public var skipped: Int

    public init(writtenAt: Date, timeZone: TimeZone, nights: [SerenaNight], tonight: SerenaTonight? = nil, skipped: Int = 0) {
        self.writtenAt = writtenAt
        self.timeZone = timeZone
        self.nights = nights
        self.tonight = tonight
        self.skipped = skipped
    }

    /// Nights before this day are too old for the file. That they are missing says nothing.
    public var firstDay: DayKey { DayKey(writtenAt, timeZone: timeZone) - HeraSleep.keepDays }
}

/// `<group>/Serena/hera/sleep.json`: Serena writes it on each iPhone and iPad, Hera only reads it. It is made of Apple Health, so
/// neither the file nor anything taken from it ever leaves the device.
public enum SerenaFile {
    public enum Reading: Equatable, Sendable {
        /// The file from the last look, or no shared folder at all.
        case unchanged
        /// Serena doesn't deliver, or no longer.
        case gone
        case delivery(SerenaDelivery, changedAt: Date)
        /// Why it can't be used, for people. Everything stays as it is.
        case unreadable(String)
    }

    public static let name = HeraSleep.fileName
    /// Posted by Serena after she wrote or removed the file.
    public static let changedNotification = HeraSleep.changedNotification
    /// Version of the score that Hera calculates as well.
    public static let knownFormula = HeraFeed.scoreVersion
    /// The real file has about 20 KB.
    static let maxSize = 256 * 1024

    /// - Parameters:
    ///   - group: the shared folder of the Binisoft apps.
    ///   - known: `changedAt` of the last file that was read.
    public static func read(in group: URL, known: Date? = nil) -> Reading {
        let files = FileManager.default
        guard files.fileExists(atPath: group.path) else { return .unchanged }
        let url = HeraSleep.fileURL(appFolder: group.appendingPathComponent(HeraSleep.appFolderName, isDirectory: true))
        guard files.fileExists(atPath: url.path) else { return .gone }
        guard let values = try? files.attributesOfItem(atPath: url.path), let changedAt = values[.modificationDate] as? Date else { return .unchanged }
        guard changedAt != known else { return .unchanged }
        guard (values[.size] as? NSNumber)?.intValue ?? 0 <= maxSize else { return .unreadable(tr("The file is too large", "Die Datei ist zu groß")) }
        guard let data = try? Data(contentsOf: url) else {
            return .unreadable(tr("The file couldn't be opened", "Die Datei ließ sich nicht öffnen"))
        }
        return read(data, changedAt: changedAt)
    }

    static func read(_ data: Data, changedAt: Date) -> Reading {
        switch HeraSleepReader.read(data) {
        case .failure(let error): return .unreadable(error.explanation)
        case .success(let read):
            // The reader takes a list it can't read for an empty one, and that would delete every night here.
            guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], all["nights"] is [Any] else {
                return .unreadable(HeraSleepReadError.missingField("nights").explanation)
            }
            guard let zone = TimeZone(identifier: read.file.timeZone) else { return .unreadable(HeraSleepReadError.missingField("timeZone").explanation) }
            let writtenAt = read.file.generatedDate ?? changedAt
            let nights = read.file.nights.compactMap { SerenaNight($0, formula: read.file.scoreVersion, timeZone: zone, writtenAt: writtenAt) }
            let skipped = read.skipped.count + read.file.nights.count - nights.count
            return .delivery(SerenaDelivery(writtenAt: writtenAt, timeZone: zone, nights: nights, tonight: read.file.tonight.flatMap(SerenaTonight.init),
                                            skipped: skipped), changedAt: changedAt)
        }
    }

    fileprivate static let minutes = 1...1_440
}

private extension SerenaNight {
    /// nil for a night that can't be true.
    init?(_ night: HeraSleepFile.Night, formula: Int, timeZone: TimeZone, writtenAt: Date) {
        guard let day = DayKey(night.day), (0...100).contains(night.score), [night.asleepMin, night.needMin, night.baseNeedMin].allSatisfy(SerenaFile.minutes.contains),
              let start = night.sleepStartDate, let end = night.sleepEndDate, end.timeIntervalSince(start) >= Double(night.asleepMin - 2) * 60,
              end.timeIntervalSince(start) <= SleepHistory.longestRecord,
              // Who wakes up after 18:00 has slept into the next day.
              end >= ClockTime(minutes: 18 * 60).date(on: day - 1, timeZone: timeZone), end <= day.end(in: timeZone) else { return nil }
        let given = night.components
        let parts: [(SleepDriver, Int?)] = [(.duration, given.duration), (.continuity, given.continuity), (.timing, given.timing), (.depth, given.depth), (.latency, given.latency)]
        let debt = night.debtMin.flatMap { $0 >= 0 ? $0 : nil }
        self.init(day: day, score: night.score, parts: Dictionary(uniqueKeysWithValues: parts.compactMap { id, part in part.map { (id.rawValue, $0) } }),
                  asleepMinutes: night.asleepMin, needMinutes: night.needMin, baseNeedMinutes: night.baseNeedMin, debtMinutes: debt,
                  bankMinutes: debt == nil ? nil : night.bankMin, fellAsleep: start, wokeUp: end, isDiary: !night.isFromHealth, formula: formula,
                  timeZoneID: timeZone.identifier, takenAt: writtenAt)
    }
}

private extension SerenaTonight {
    init?(_ tonight: HeraSleepFile.Tonight) {
        guard let day = DayKey(tonight.day), SerenaFile.minutes.contains(tonight.needMin), SerenaFile.minutes.contains(tonight.baseNeedMin) else { return nil }
        self.init(day: day, needMinutes: tonight.needMin, baseNeedMinutes: tonight.baseNeedMin, debtMinutes: tonight.debtMin.flatMap { $0 >= 0 ? $0 : nil })
    }
}

extension HeraSleepReadError {
    /// `reason` in the shared file is German; this one follows Hera's language.
    var explanation: String {
        switch self {
        case .empty: tr("The file is empty", "Die Datei ist leer")
        case .newerVersion: tr("Serena is newer, please update Hera", "Serena ist neuer, bitte aktualisiere Hera")
        case .missingField(let name): tr("“\(name)” is missing", "„\(name)“ fehlt")
        case .wrongType(let name): tr("“\(name)” has the wrong type", "„\(name)“ hat den falschen Typ")
        case .wrongSource: tr("The file isn't from Serena", "Die Datei ist nicht von Serena")
        case .notJSON, .notAnObject, .elementNotAnObject, .unsupportedVersion: tr("The file isn't readable", "Die Datei ist nicht lesbar")
        }
    }
}
