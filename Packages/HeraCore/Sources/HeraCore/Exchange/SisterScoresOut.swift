import Foundation
import HeraBase
import HeraLoad

/// What Hera tells George and Nina on this device about the last 14 days, in the format George wrote. Never the Health Score: their scores
/// are a part of it, so it would travel in a circle.
public enum SisterScoresOut {
    /// The newest days, oldest first. A day without anything is left out.
    public static func days(_ records: some Sequence<DayRecord>, today: DayKey) -> [HeraScoresFile.Day] {
        records.filter { (today - (HeraScores.keepDays - 1)...today).contains($0.day) }.filter { !$0.isEmpty }.sorted { $0.day < $1.day }.map(day)
    }

    static func day(_ record: DayRecord) -> HeraScoresFile.Day {
        func score(_ kind: ScoreKind) -> Int? {
            let result = record.result(kind)
            return result.state.hasNumber ? HeraScores.score(result.value) : nil
        }
        func whole(_ metric: MetricID) -> Int? { record[metric].flatMap { Int(exactly: $0.rounded()) } }
        let target = record.target
        // On quiet days the range begins at zero: nobody has to reach anything.
        let isQuiet = record.mode == .sick || record.mode == .rest
        return HeraScoresFile.Day(day: record.day.text, recovery: score(.recovery), sleep: score(.sleep), stress: score(.stress), energy: score(.energy),
                                  strain: score(.strain), nutrition: score(.nutrition), mood: HeraScores.mood(record[.mood]),
                                  sleepMin: record.night.flatMap { Int(exactly: $0.asleepMinutes.rounded()) }, hrvMs: whole(.hrv),
                                  restingHR: whole(.restingHeartRate), strainLow: isQuiet ? 0 : HeraScores.score(target.low),
                                  strainHigh: HeraScores.score(target.high), mode: HeraScoresMode(rawValue: record.mode.rawValue)).normalized
    }

    /// Writes the file when something in it has changed and one of the readers is there, else takes an old one away.
    /// - Returns: whether the readers have to be told.
    public static func write(_ days: [HeraScoresFile.Day], appVersion: String, in group: URL, now: Date = Date(), timeZone: TimeZone = .current,
                             protect: (URL) -> Void = { _ in }) throws -> Bool {
        guard HeraScores.isReaderSetUp(groupFolder: group), !days.isEmpty else { return remove(in: group) }
        let url = HeraScores.fileURL(groupFolder: group), stamp = ISO8601DateFormatter()
        stamp.timeZone = timeZone
        let file = HeraScoresFile(appVersion: appVersion, generatedAt: stamp.string(from: now), timeZone: timeZone.identifier, days: days)
            .trimmed(today: DayKey(now, timeZone: timeZone).text)
        guard HeraScores.needsWrite(file, existing: try? Data(contentsOf: url)) else { return false }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try file.encoded().write(to: url, options: .atomic)
        protect(url)
        return true
    }

    /// With the switch, with "Delete health data", and when nobody is there to read it.
    @discardableResult
    public static func remove(in group: URL) -> Bool { (try? FileManager.default.removeItem(at: HeraScores.fileURL(groupFolder: group))) != nil }
}
