import Foundation
import HeraBase
import HeraSleep

/// Days from several time zones as if all of them had been spent in one, for the sleep engine, which knows only one clock.
///
/// A night counts by the clock on the wall where it was slept: 23:00 in Vienna is bedtime, even for somebody who looks back at it
/// from Tokyo, where it was morning. So every day moves until its midnight is midnight in `timeZone`, and the
/// results move back. Without a journey nothing moves.
struct WallClock {
    let timeZone: TimeZone
    private(set) var days: [HealthDay]
    private(set) var notes: [DayKey: SleepNote]
    /// Without the nights Serena counted with another clock than Hera.
    private(set) var serena: [DayKey: SerenaNight]
    private let written: [DayKey: SerenaNight]
    /// Seconds each day moves; empty when none does.
    private var moves: [DayKey: TimeInterval] = [:]
    private var zones: [DayKey: String] = [:]
    private var episodes: [Episode] = []

    /// Sleep without a long gap. It moves in one piece, together with the day it ends on.
    private struct Episode {
        var start: Date
        var end: Date
        var day: DayKey
        var move: TimeInterval

        var movedStart: Date { start.addingTimeInterval(move) }
        var movedEnd: Date { end.addingTimeInterval(move) }
    }

    /// Where most of the days were spent. With this zone the nights at home never move, however far away the phone is now.
    static func home(_ days: [HealthDay], otherwise timeZone: TimeZone) -> TimeZone {
        let counts = Dictionary(grouping: days, by: \.timeZoneID).mapValues(\.count)
        guard let most = counts.values.max(), counts[timeZone.identifier] != most,
              let id = counts.filter({ $0.value == most }).keys.min() else { return timeZone }
        return TimeZone(identifier: id) ?? timeZone
    }

    /// The gap after which Serena's engine starts another episode.
    private static let gap: TimeInterval = 90 * 60

    init(days: [HealthDay], notes: [DayKey: SleepNote] = [:], serena all: [DayKey: SerenaNight] = [:], timeZone: TimeZone) {
        self.days = days
        self.notes = notes
        let spent = all.isEmpty ? [:] : Dictionary(days.map { ($0.day, $0.timeZone) }) { _, new in new }
        written = all.filter { day, night in spent[day].map(night.isOnClock) ?? true }
        serena = written
        self.timeZone = timeZone
        for day in days where day.timeZoneID != timeZone.identifier {
            let move = day.day.start(in: timeZone).timeIntervalSince(day.start)
            if move != 0 { moves[day.day] = move }
        }
        guard !moves.isEmpty else { return }
        for day in days { zones[day.day] = day.timeZoneID }

        episodes = Self.episodes(days, moves)
        for index in days.indices {
            self.days[index].timeZoneID = timeZone.identifier
            for item in days[index].sleep.indices {
                let move = move(days[index].sleep[item].start, \.start, \.end) ?? moves[days[index].day] ?? 0
                self.days[index].sleep[item].start.addTimeInterval(move)
                self.days[index].sleep[item].end.addTimeInterval(move)
            }
        }
        for (day, move) in moves {
            self.notes[day]?.move { $0.addingTimeInterval(move) }
        }
        for (day, night) in written {
            let move = move(night.wokeUp, \.start, \.end) ?? moves[day] ?? 0
            serena[day]?.fellAsleep.addTimeInterval(move)
            serena[day]?.wokeUp.addTimeInterval(move)
        }
    }

    private static func episodes(_ days: [HealthDay], _ moves: [DayKey: TimeInterval]) -> [Episode] {
        let ordered = days.sorted { $0.day < $1.day }
        let ends = ordered.map { $0.start.addingTimeInterval(Double($0.minuteCount) * 60) }
        var result: [Episode] = []
        for record in ordered.flatMap(\.sleep).sorted(by: { $0.start < $1.start }) where record.end > record.start {
            if let last = result.last, record.start <= last.end.addingTimeInterval(gap) {
                result[result.count - 1].end = max(last.end, record.end)
            } else {
                result.append(Episode(start: record.start, end: record.end, day: DayKey(number: 0), move: 0))
            }
        }
        var index = 0
        for item in result.indices {
            while index < ends.count - 1, ends[index] <= result[item].end { index += 1 }
            result[item].day = ordered[index].day
            result[item].move = moves[ordered[index].day] ?? 0
        }
        // The clock goes back on the way to the west. Sleep on the plane must not end up on top of the first night there.
        for item in result.indices.dropLast().reversed() where result[item].movedEnd > result[item + 1].movedStart {
            result[item].day = result[item + 1].day
            result[item].move = result[item + 1].move
        }
        return result
    }

    /// The episode around a moment, in real or in moved time.
    private func episode(_ date: Date, _ start: KeyPath<Episode, Date>, _ end: KeyPath<Episode, Date>) -> Episode? {
        var low = 0, high = episodes.count
        while low < high {
            let middle = (low + high) / 2
            if episodes[middle][keyPath: start] <= date { low = middle + 1 } else { high = middle }
        }
        guard low > 0, episodes[low - 1][keyPath: end] >= date else { return nil }
        return episodes[low - 1]
    }

    private func move(_ date: Date, _ start: KeyPath<Episode, Date>, _ end: KeyPath<Episode, Date>) -> TimeInterval? {
        episode(date, start, end)?.move
    }

    // MARK: Back to the real time

    private func real(_ date: Date, on day: DayKey) -> Date {
        date.addingTimeInterval(-(move(date, \.movedStart, \.movedEnd) ?? moves[day] ?? 0))
    }

    func real(_ nap: SleepNap, on day: DayKey) -> SleepNap {
        guard !moves.isEmpty else { return nap }
        return SleepNap(start: real(nap.start, on: day), end: real(nap.end, on: day), asleepMinutes: nap.asleepMinutes)
    }

    func real(_ inBed: SleepInBed, on day: DayKey) -> SleepInBed {
        SleepInBed(start: real(inBed.start, on: day), end: real(inBed.end, on: day), sourceName: inBed.sourceName)
    }

    func real(_ night: SleepNight) -> SleepNight {
        guard !moves.isEmpty else { return night }
        var result = night
        result.timeZoneID = zones[episode(night.wokeUp, \.movedStart, \.movedEnd)?.day ?? night.day] ?? night.timeZoneID
        for path in [\SleepNight.inBedStart, \.inBedEnd, \.fellAsleep, \.wokeUp] { result[keyPath: path] = real(night[keyPath: path], on: night.day) }
        // Her times are known. Outside of what Hera recorded they could come back an hour off.
        if let night = written[night.day] {
            (result.fellAsleep, result.wokeUp) = (night.fellAsleep, night.wokeUp)
            result.inBedStart = min(result.inBedStart, night.fellAsleep)
            result.inBedEnd = max(result.inBedEnd, night.wokeUp)
        }
        for index in result.spans.indices {
            result.spans[index].start = real(night.spans[index].start, on: night.day)
            result.spans[index].end = real(night.spans[index].end, on: night.day)
        }
        result.napsBefore = night.napsBefore.map { real($0, on: night.day - 1) }
        return result
    }
}

private extension SleepNote {
    mutating func move(_ moved: (Date) -> Date) {
        lightsOut = lightsOut.map(moved)
        fellAsleep = fellAsleep.map(moved)
        wokeUp = wokeUp.map(moved)
        gotUp = gotUp.map(moved)
    }
}
