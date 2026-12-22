import Foundation
import HeraBase
import HeraPrograms

public extension ProgramRun {
    /// The pause a day lies in, with an end or without.
    func pause(on day: DayKey) -> ProgramPause? {
        pauses.last { $0.from <= day && ($0.to ?? .init(number: .max)) >= day }
    }

    /// The pause that is on now or was already asked for from tomorrow on.
    func nextPause(from day: DayKey) -> ProgramPause? { pause(on: day) ?? pauses.first { $0.from > day } }

    /// A week off. The program goes on by itself, exactly where it stopped.
    mutating func skipWeek(from day: DayKey, reason: DayMode = .rest) {
        guard nextPause(from: day) == nil else { return }
        pauses.append(ProgramPause(from: day, to: day + 6, reason: reason))
    }

    /// Goes on with `day`, whether the pause had an end or not. A pause that hasn't begun disappears.
    mutating func endPause(on day: DayKey) {
        pauses.removeAll { $0.from >= day && ($0.to ?? day) >= day }
        for index in pauses.indices where pauses[index].from < day && (pauses[index].to ?? day) >= day { pauses[index].to = day - 1 }
    }

    /// The last day is over and nobody stopped it: the program was done to its end.
    func isCompleted(_ program: Program, today: DayKey) -> Bool {
        if case .finished = status(of: program, today: today) { return ended == nil }
        return false
    }
}

public extension ActiveProgram {
    /// "Week 3 of 8", "Paused until 28 December", "Starts tomorrow". Short enough for a card.
    func stateText(today: DayKey) -> String {
        switch run.status(of: program, today: today) {
        case .upcoming(let days): return days == 1 ? tr("Starts tomorrow", "Beginnt morgen") : tr("Starts on \(HeraFormat.day(run.start))", "Beginnt am \(HeraFormat.day(run.start))")
        case .running(let day, let week):
            if let next = run.nextPause(from: today), next.from == today + 1 { return tr("Paused from tomorrow", "Ab morgen pausiert") }
            guard let length = program.days, let weeks = program.weekCount else { return tr("Week \(week)", "Woche \(week)") }
            return length < 21 ? tr("Day \(day) of \(length)", "Tag \(day) von \(length)") : tr("Week \(week) of \(weeks)", "Woche \(week) von \(weeks)")
        case .paused:
            guard let end = run.pause(on: today)?.to else { return tr("Paused", "Pausiert") }
            return tr("Paused until \(HeraFormat.day(end))", "Pausiert bis \(HeraFormat.day(end))")
        case .finished(let day): return tr("Completed on \(HeraFormat.day(day))", "Abgeschlossen am \(HeraFormat.day(day))")
        case .stopped(let day): return tr("Stopped on \(HeraFormat.day(day))", "Beendet am \(HeraFormat.day(day))")
        }
    }

    /// 0…1 of the program's days that are over; nil without an end or before the start.
    func timeShare(today: DayKey) -> Double? {
        guard let length = program.days, length > 0 else { return nil }
        switch run.status(of: program, today: today) {
        case .upcoming: return 0
        case .finished: return 1
        case .running(let day, _): return Stats.clamp(Double(day - 1) / Double(length), 0, 1)
        case .paused(let since, _):
            let last = run.programDay(on: since - 1, of: program, today: today) ?? 0
            return Stats.clamp(Double(last) / Double(length), 0, 1)
        case .stopped(let day): return Stats.clamp(Double(run.programDay(on: day, of: program, today: today) ?? 0) / Double(length), 0, 1)
        }
    }
}
