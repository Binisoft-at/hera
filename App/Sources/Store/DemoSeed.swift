import Foundation
import SwiftData
import HeraCore

/// Puts the made-up person of `DemoWorld` into a store in memory: `-Demo` launches for screenshots and the tour's practice
/// page. It never touches a real store and never syncs.
@MainActor
enum DemoSeed {
    static func seed(_ context: ModelContext) {
        let world = DemoWorld.shared
        func json<Value: Encodable>(_ value: Value) -> Data? { try? JSONEncoder().encode(value) }

        if let person = Packed.pack(world.person) { context.insert(ProfileRow(payload: person)) }
        let record = JournalFactorRecord(factorID: world.customFactor.id, definition: json(world.customFactor))
        record.sortOrder = 90
        context.insert(record)
        for id in ["magnesium", "readInBed", "lateMeal", "sauna", "screenTime", "stressFelt",
                   "worthwhile", "gratitude", "socialTime", "familyTime", "natureTime", "lastMeal"] {
            let choice = JournalFactorRecord(factorID: id)
            choice.sortOrder = 40
            context.insert(choice)
        }
        let book = FactorBook(custom: [world.customFactor])
        for answer in world.answers {
            guard let number = book[answer.factorID]?.stored(answer.value) else { continue }
            let entry = JournalEntry(day: answer.day, factorID: answer.factorID, value: number)
            entry.modifiedAt = answer.changedAt
            context.insert(entry)
        }
        for (day, checkIn) in world.checkIns {
            let note = DayNote(day: day)
            (note.energy, note.bodyFeeling, note.mood) = (checkIn.energy, checkIn.body, checkIn.mood)
            note.modeRaw = world.modes[day].map { DayModeChoice($0, onlyThisDay: true).code } ?? ""
            context.insert(note)
        }
        for report in world.reports {
            guard let payload = Packed.pack(report) else { continue }
            context.insert(LabReportRow(uuid: report.id, collectedOn: report.day, lab: report.lab ?? "", payload: payload))
        }
        var layout = HomeLayout()
        layout.labFavourites = ["ldl", "ferritin", "blood_pressure_systolic"]
        context.insert(SettingRecord(key: HeraStore.layoutKey, content: json(layout)))
        for item in world.measurements { context.insert(MeasurementRow(metric: item.metric, day: item.day, value: item.value)) }
        for session in world.health.strength {
            guard let payload = Packed.pack(session) else { continue }
            context.insert(StrengthRow(uuid: session.id, day: DayKey(session.start), payload: payload))
        }
        for (index, entry) in world.running.enumerated() {
            let row = ProgramRecord(key: entry.program.key, title: entry.program.title, content: try? PlanArchive.encode(entry.program), sortOrder: Double(index))
            var run = entry.run
            run.marks = []
            row.stateRaw = "active"
            row.startDay = entry.run.start.text
            row.pauses = json(run)
            context.insert(row)
            for mark in entry.run.marks {
                let done = ProgramMark(programKey: entry.program.key, itemKey: mark.item, day: mark.day, state: mark.state.rawValue, value: mark.value)
                done.answers = json(mark)
                context.insert(done)
            }
        }
        for goal in world.goals {
            context.insert(PlanRecord(key: goal.key, kind: "goal", title: goal.title, content: try? PlanArchive.encode(goal), startDay: DayKey(Date()) - 21))
        }
        let experiment = world.experiment
        context.insert(PlanRecord(key: experiment.plan.key, kind: "experiment", title: experiment.plan.question, content: try? PlanArchive.encode(experiment.plan),
                                  startDay: experiment.start))
        try? context.save()
    }
}
