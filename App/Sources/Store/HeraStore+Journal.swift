import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// What the person changed about a journal question.
struct FactorChoice: Equatable {
    var isOn: Bool
    var isFavourite: Bool
    var order: Double
}

/// Morning check-in and kind of day.
struct DayNoteValue: Equatable {
    var checkIn = CheckIn()
    var mode = DayMode.normal
    var text = ""
    var changedAt = Date.distantPast
}

extension HeraStore {
    func loadJournal() {
        let records: [JournalFactorRecord] = fetch(#Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)])
        var custom: [JournalFactor] = [], seen: Set<String> = [], choices: [String: FactorChoice] = [:]
        for record in records {
            if let data = record.definition, seen.insert(record.factorID).inserted, let factor = try? JSONDecoder().decode(JournalFactor.self, from: data) {
                custom.append(factor)
            }
            choices[record.factorID] = FactorChoice(isOn: !record.isHidden, isFavourite: record.isFavourite, order: record.sortOrder)
        }
        factors = FactorBook(custom: custom)
        factorChoices = choices

        var notes: [DayKey: DayNoteValue] = [:]
        for note in fetch(#Predicate<DayNote> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt)]) {
            guard let day = DayKey(note.day) else { continue }
            notes[day] = DayNoteValue(checkIn: CheckIn(energy: note.energy, body: note.bodyFeeling, mood: note.mood),
                                      mode: DayMode(rawValue: note.modeRaw) ?? .normal, text: note.text, changedAt: note.modifiedAt)
        }
        self.notes = notes

        var answers: [JournalAnswer] = []
        for entry in fetch(#Predicate<JournalEntry> { $0.deletedAt == nil }) {
            guard let day = DayKey(entry.day), let value = factors[entry.factorID]?.value(stored: entry.value) else { continue }
            answers.append(JournalAnswer(day: day, factorID: entry.factorID, value: value, source: JournalSource(rawValue: entry.sourceRaw) ?? .manual,
                                         changedAt: entry.modifiedAt))
        }
        // The check-in is asked in one place and counts as an answer everywhere.
        for (day, note) in notes {
            for item in CheckIn.Item.allCases {
                guard let step = note.checkIn[item] else { continue }
                answers.append(JournalAnswer(day: day, factorID: Self.factorID(item), value: .scale(step), changedAt: note.changedAt))
            }
        }
        self.answers = answers
        journal = JournalBook(answers)
    }

    static func factorID(_ item: CheckIn.Item) -> String {
        switch item {
        case .energy: "energyFelt"
        case .body: "bodyFelt"
        case .mood: "mood"
        }
    }

    // MARK: Questions

    func isOn(_ factor: JournalFactor) -> Bool { factorChoices[factor.id]?.isOn ?? (factor.isOnByDefault || factor.isCustom) }

    /// The questions asked every day, in the person's order. The check-in has its own card.
    var activeFactors: [JournalFactor] {
        let checkIn = Set(JournalCatalog.checkIn.map(\.id))
        let all = factors.all.enumerated().filter { !$0.element.isAutomatic && isOn($0.element) && !checkIn.contains($0.element.id) }
        return all.sorted { a, b in
            let left = factorChoices[a.element.id], right = factorChoices[b.element.id]
            if (left?.isFavourite ?? false) != (right?.isFavourite ?? false) { return left?.isFavourite ?? false }
            return (left?.order ?? Double(a.offset), a.offset) < (right?.order ?? Double(b.offset), b.offset)
        }.map(\.element)
    }

    var automaticFactors: [JournalFactor] { factors.all.filter(\.isAutomatic) }

    /// Everything that takes part in the search for patterns.
    var patternFactors: [JournalFactor] { activeFactors + JournalCatalog.checkIn + automaticFactors }

    private func record(for factorID: String) -> JournalFactorRecord {
        if let known = fetch(#Predicate<JournalFactorRecord> { $0.factorID == factorID && $0.deletedAt == nil }).first { return known }
        let record = JournalFactorRecord(factorID: factorID)
        let index = factors.all.firstIndex { $0.id == factorID } ?? factors.all.count
        record.sortOrder = Double(index)
        record.isHidden = !(factors[factorID].map(isOn) ?? true)
        context.insert(record)
        return record
    }

    func setOn(_ isOn: Bool, factor: JournalFactor) {
        let record = record(for: factor.id)
        record.isHidden = !isOn
        record.touch()
        loadJournal()
        save(.patterns)
    }

    func setFavourite(_ isFavourite: Bool, factor: JournalFactor) {
        let record = record(for: factor.id)
        record.isFavourite = isFavourite
        record.touch()
        loadJournal()
        save(.display)
    }

    /// `onMove` of the list of active questions.
    func moveFactors(_ rows: [JournalFactor], from source: IndexSet, to destination: Int) {
        var rows = rows
        rows.move(fromOffsets: source, toOffset: destination)
        for (index, factor) in rows.enumerated() {
            let record = record(for: factor.id)
            guard record.sortOrder != Double(index) else { continue }
            record.sortOrder = Double(index)
            record.touch()
        }
        loadJournal()
        save(.display)
    }

    /// Adds or changes an own question.
    func saveFactor(_ factor: JournalFactor) {
        let record = record(for: factor.id)
        record.definition = try? JSONEncoder().encode(factor)
        record.isHidden = false
        record.touch()
        loadJournal()
        save(.patterns)
    }

    func deleteFactor(_ factor: JournalFactor) {
        guard factor.isCustom else { setOn(false, factor: factor); return }
        let id = factor.id
        let records = fetch(#Predicate<JournalFactorRecord> { $0.factorID == id && $0.deletedAt == nil })
        records.forEach { $0.moveToTrash() }
        loadJournal()
        save(.patterns)
        toasts.show(tr("“\(factor.title.text)” deleted", "„\(factor.title.text)“ gelöscht"), symbol: "trash") { [weak self] in
            records.forEach { $0.restoreFromTrash() }
            self?.loadJournal()
            self?.save(.patterns)
        }
    }

    // MARK: Answers

    /// Changes an answer; nil takes it back.
    func answer(_ factor: JournalFactor, _ value: JournalValue?, on day: DayKey, source: JournalSource = .manual, at date: Date = Date()) {
        if let item = CheckIn.Item.allCases.first(where: { Self.factorID($0) == factor.id }) {
            var step: Int?
            if case .scale(let chosen)? = value { step = chosen }
            setCheckIn(item, step, on: day)
            return
        }
        write(factor, value, on: day, source: source, at: date)
        loadJournal()
        save(change(for: factor.id, on: day))
    }

    private func write(_ factor: JournalFactor, _ value: JournalValue?, on day: DayKey, source: JournalSource, at date: Date) {
        let id = factor.id, text = day.text
        let known = fetch(#Predicate<JournalEntry> { $0.factorID == id && $0.day == text && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
        guard let value, let number = factor.stored(value) else {
            known.forEach { $0.moveToTrash(now: date) }
            return
        }
        if let entry = known.first {
            entry.value = number
            entry.sourceRaw = source.rawValue
            entry.touch(now: date)
            // Two devices can have answered at the same time.
            known.dropFirst().forEach { $0.moveToTrash(now: date) }
        } else {
            let entry = JournalEntry(day: day, factorID: id, value: number, source: source.rawValue)
            entry.modifiedAt = date
            context.insert(entry)
        }
    }

    func copyYesterday(to day: DayKey) {
        let copies = journal.copyFromYesterday(to: day, factors: activeFactors, now: Date())
        guard !copies.isEmpty else {
            toasts.show(tr("Nothing to copy from yesterday", "Von gestern gibt es nichts zu übernehmen"), symbol: "doc.on.doc")
            return
        }
        for copy in copies { if let factor = factors[copy.factorID] { write(factor, copy.value, on: day, source: .copied, at: copy.changedAt) } }
        loadJournal()
        save(.patterns)
        toasts.show(tr("\(copies.count) answers copied from yesterday", "\(copies.count) Antworten von gestern übernommen"), symbol: "doc.on.doc.fill") { [weak self] in
            guard let self else { return }
            for copy in copies { if let factor = factors[copy.factorID] { write(factor, nil, on: day, source: .copied, at: Date()) } }
            loadJournal()
            save(.patterns)
        }
    }

    /// Several answers at once, from an import. Returns how to take them back.
    func write(_ imported: [JournalAnswer]) -> () -> Void {
        var before: [(JournalFactor, DayKey, JournalAnswer?)] = []
        for answer in imported {
            guard let factor = factors[answer.factorID] else { continue }
            before.append((factor, answer.day, journal.ownAnswer(answer.factorID, on: answer.day)))
            write(factor, answer.value, on: answer.day, source: .imported, at: answer.changedAt)
        }
        loadJournal()
        return { [weak self] in
            guard let self else { return }
            for (factor, day, old) in before { write(factor, old?.value, on: day, source: old?.source ?? .manual, at: Date()) }
            loadJournal()
        }
    }

    /// Only a few answers are part of a score; the rest is for the patterns.
    private func change(for factorID: String, on day: DayKey) -> DataChange {
        switch factorID {
        case "alcohol", "caffeine", "vaccination", JournalCatalog.sickID: .scores(from: day)
        default: .patterns
        }
    }

    // MARK: Check-in and kind of day

    private func note(for day: DayKey) -> DayNote {
        let text = day.text
        let known = fetch(#Predicate<DayNote> { $0.day == text && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
        known.dropFirst().forEach { $0.moveToTrash() }
        if let note = known.first { return note }
        let note = DayNote(day: day)
        context.insert(note)
        return note
    }

    func setCheckIn(_ item: CheckIn.Item, _ step: Int?, on day: DayKey) {
        let note = note(for: day)
        switch item {
        case .energy: note.energy = step
        case .body: note.bodyFeeling = step
        case .mood: note.mood = step
        }
        note.touch()
        loadJournal()
        save(.scores(from: day))
    }

    func setMode(_ mode: DayMode, on day: DayKey) {
        let before = notes[day]?.mode ?? .normal
        guard before != mode else { return }
        note(for: day).modeRaw = mode.rawValue
        note(for: day).touch()
        loadJournal()
        save(.scores(from: day))
        toasts.show(tr("Day set to “\(mode.title)”", "Tag auf „\(mode.title)“ gestellt"), symbol: mode.symbol) { [weak self] in self?.setMode(before, on: day) }
    }

    func setText(_ text: String, on day: DayKey) {
        guard (notes[day]?.text ?? "") != text else { return }
        let note = note(for: day)
        note.text = text
        note.touch()
        loadJournal()
        save(.display)
    }
}
