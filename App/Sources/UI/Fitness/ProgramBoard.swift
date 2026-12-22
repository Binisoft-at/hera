import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import HeraCore

/// Everything the page of one program shows, worked out once in the background instead of with every redraw.
struct ProgramBoard: Sendable {
    /// What the board depends on. Another value means: work it out again.
    struct Request: Equatable {
        var stored: StoredProgram?
        /// First day of the preview while the program isn't running.
        var start: DayKey
        var today: DayKey
        var version: Int
    }

    var weeks: [ProgramWeekPlan] = []
    /// nil while the program isn't running and never did.
    var progress: ProgramProgress?
    /// Items a rule changed so far, newest first.
    var changes: [PlannedItem] = []
    /// Notes the rules have for today.
    var notes: [ProgramDay.Note] = []
    /// The week today is in, or the first one.
    var currentWeek = 1

    /// The preview of a program that isn't running: the plan as written, on real dates.
    static func preview(_ program: Program, start: DayKey, clock: DayClock) -> ProgramBoard {
        let schedule = ProgramSchedule(program: program, run: ProgramRun(program: program.key, start: start), clock: clock, today: start)
        return ProgramBoard(weeks: ProgramWeekPlan.weeks(schedule.days(start, start + (program.days ?? 28) - 1)))
    }

    static func running(_ active: ActiveProgram, values: RuleValues, clock: DayClock, today: DayKey) -> ProgramBoard {
        let schedule = ProgramSchedule(program: active.program, run: active.run, values: values, clock: clock, today: today)
        // Without an end the next four weeks are enough.
        let last = active.run.lastDay(of: active.program, today: today) ?? max(today, active.run.start) + 27
        let days = schedule.days(active.run.start, max(last, active.run.start))
        let changes = days.filter { $0.day <= today }.flatMap(\.items).filter { $0.change?.rule != nil }
        let current = days.last { $0.day <= today && $0.weekNumber != nil }?.weekNumber ?? 1
        return ProgramBoard(weeks: ProgramWeekPlan.weeks(days), progress: ProgramProgress(schedule, values: values.metrics), changes: changes.reversed(),
                            notes: days.first { $0.day == today }?.notes ?? [], currentWeek: current)
    }
}

extension AppModel {
    /// Works out the board of a program with the same times, values and day modes as the plan on Home.
    func programBoard(_ request: ProgramBoard.Request) async -> ProgramBoard {
        guard let stored = request.stored else { return ProgramBoard() }
        let today = request.today, zone = TimeZone.current, program = stored.program
        let clock = Agenda.clock(wake: health.series[.wakeTime], bed: health.series[.bedtime], tonight: health.tonight.bedtime,
                                 workouts: health.records[today]?.workouts ?? [], today: today, timeZone: zone)
        guard let active = stored.active, stored.state != .library else {
            return await Task.detached(priority: .userInitiated) { ProgramBoard.preview(program, start: request.start, clock: clock) }.value
        }
        // Averages in rules reach back up to three months before the first day.
        let first = min(active.run.start, today) - 90
        let values = health.series.mapValues { $0.dictionary(from: first, to: today) }
        let modes = store.notes.compactMapValues { $0.mode == .normal ? nil : $0.mode }
        let rules = RuleValues(metrics: values, modes: modes)
        return await Task.detached(priority: .userInitiated) { ProgramBoard.running(active, values: rules, clock: clock, today: today) }.value
    }
}

/// A program as a file for the share sheet. It can be opened with Hera, or read and changed by another AI.
struct ProgramFile: Transferable {
    let program: Program

    /// "hera-zone2". A key can come from a file somebody sent, so only letters, digits and "-" get into the file name.
    var name: String {
        let key = String(program.key.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(60))
        return "hera-" + (key.isEmpty ? "program" : key)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { (file: ProgramFile) in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name + ".csv")
            try HeraFile(programs: [file.program]).csv().write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}
