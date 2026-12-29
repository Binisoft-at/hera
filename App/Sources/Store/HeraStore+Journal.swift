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

private extension DayNote {
    var value: DayNoteValue {
        DayNoteValue(checkIn: CheckIn(energy: energy, body: bodyFeeling, mood: mood), choice: DayModeChoice(code: modeRaw), text: text, changedAt: modifiedAt)
    }

    func take(_ value: DayNoteValue) {
        energy = value.checkIn.energy
        bodyFeeling = value.checkIn.body
        mood = value.checkIn.mood
        modeRaw = value.choice?.code ?? ""
        text = value.text
        touch()
    }
}

extension HeraStore {
    func loadJournal() {
        guard !isCollecting else { return }
        // Two devices can each have a record of the same question: the newer choice counts, and a definition is never lost.
        var newest: [String: JournalFactorRecord] = [:], definitions: [String: JournalFactor] = [:]
        for record in fetch(#Predicate<JournalFactorRecord> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]) {
            if newest[record.factorID] == nil { newest[record.factorID] = record }
            if definitions[record.factorID] == nil, let data = record.definition { definitions[record.factorID] = try? JSONDecoder().decode(JournalFactor.self, from: data) }
        }
        let ordered = newest.values.sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        factors = FactorBook(custom: ordered.compactMap { definitions[$0.factorID] })
        factorChoices = newest.mapValues { FactorChoice(isOn: !$0.isHidden, isFavourite: $0.isFavourite, order: $0.sortOrder) }

        var notes: [DayKey: DayNoteValue] = [:]
        for note in fetch(#Predicate<DayNote> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]) {
            guard let day = DayKey(note.day) else { continue }
            notes[day] = notes[day]?.merged(with: note.value) ?? note.value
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
        dayModes = DayModes(choices: notes.compactMapValues(\.choice), answers: answers)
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
        let known = fetch(#Predicate<JournalFactorRecord> { $0.factorID == factorID && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])
        if let record = known.first {
            record.definition = record.definition ?? known.lazy.compactMap(\.definition).first
            known.dropFirst().forEach { $0.moveToTrash() }
            return record
        }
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
        tell(tr("“\(factor.title.text)” deleted", "„\(factor.title.text)“ gelöscht"), symbol: "trash") { [weak self] in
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
        // In two steps, because in one the compiler needs too long for it on a slow Mac.
        let same = #Predicate<JournalEntry> { $0.factorID == id && $0.day == text && $0.deletedAt == nil }
        let known = fetch(same, sortBy: [SortDescriptor(\JournalEntry.modifiedAt, order: .reverse)])
        put(value.flatMap { factor.stored($0) }, factorID: id, on: day, source: source.rawValue, at: date, over: known)
    }

    /// `known` are the entries of this day and question, the newest one first. nil takes the answer back.
    private func put(_ number: Double?, factorID: String, on day: DayKey, source: String, at date: Date, over known: [JournalEntry]) {
        guard let number else {
            known.forEach { $0.moveToTrash(now: date) }
            return
        }
        if let entry = known.first {
            entry.value = number
            entry.sourceRaw = source
            entry.touch(now: date)
            // Two devices can have answered at the same time.
            known.dropFirst().forEach { $0.moveToTrash(now: date) }
        } else {
            let entry = JournalEntry(day: day, factorID: factorID, value: number, source: source)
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
        let changes = copies.map { self.change(for: $0.factorID, on: day) }
        var change = changes.first { $0.from != nil } ?? .patterns
        change.touchesStanding = changes.contains(where: \.touchesStanding)
        loadJournal()
        save(change)
        let message = copies.count == 1 ? tr("1 answer copied from yesterday", "1 Antwort von gestern übernommen")
            : tr("\(copies.count) answers copied from yesterday", "\(copies.count) Antworten von gestern übernommen")
        tell(message, symbol: "doc.on.doc.fill") { [weak self] in
            guard let self else { return }
            for copy in copies { if let factor = factors[copy.factorID] { write(factor, nil, on: day, source: .copied, at: Date()) } }
            loadJournal()
            save(change)
        }
    }

    /// All entries that count, read once for a change of many. The newest one of a day and question comes first.
    private func entries() -> [String: [JournalEntry]] {
        Dictionary(grouping: fetch(#Predicate<JournalEntry> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)])) { "\($0.day)|\($0.factorID)" }
    }

    /// Several answers at once, from an import, one per day and question. Returns how to take them back.
    func write(_ imported: [JournalAnswer]) -> () -> Void {
        guard !imported.isEmpty else { return {} }
        let known = entries()
        // The numbers as they were stored: the file may have changed how the question is asked.
        var before: [(id: String, day: DayKey, number: Double?, source: String)] = []
        for answer in imported {
            guard let number = factors[answer.factorID]?.stored(answer.value) else { continue }
            let same = known["\(answer.day.text)|\(answer.factorID)"] ?? []
            before.append((answer.factorID, answer.day, same.first?.value, same.first?.sourceRaw ?? ""))
            put(number, factorID: answer.factorID, on: answer.day, source: JournalSource.imported.rawValue, at: answer.changedAt, over: same)
        }
        loadJournal()
        return { [weak self] in
            guard let self else { return }
            let known = entries()
            for old in before { put(old.number, factorID: old.id, on: old.day, source: old.source, at: Date(), over: known["\(old.day.text)|\(old.id)"] ?? []) }
            loadJournal()
        }
    }

    /// Check-ins, kinds of day and notes of several days at once. Returns how to take them back.
    func write(_ days: [DayKey: DayNoteValue]) -> () -> Void {
        guard !days.isEmpty else { return {} }
        let before = days.keys.map { ($0, notes[$0] ?? DayNoteValue()) }
        put(days)
        return { [weak self] in self?.put(Dictionary(uniqueKeysWithValues: before)) }
    }

    private func put(_ days: [DayKey: DayNoteValue]) {
        let known = Dictionary(grouping: fetch(#Predicate<DayNote> { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]), by: \.day)
        for (day, value) in days { note(for: day, of: known[day.text] ?? []).take(value) }
        loadJournal()
    }

    /// Only a few answers are part of a score or of the Health Score; the rest is for the patterns.
    private func change(for factorID: String, on day: DayKey) -> DataChange {
        var change = CalculationInputs.scoredAnswers.contains(factorID) ? DataChange.scores(from: day) : .patterns
        change.touchesStanding = HealthJournal.ids.contains(factorID)
        return change
    }

    // MARK: Check-in and kind of day

    private func note(for day: DayKey) -> DayNote {
        let text = day.text
        return note(for: day, of: fetch(#Predicate<DayNote> { $0.day == text && $0.deletedAt == nil }, sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]))
    }

    /// `known` are the notes of this day, the newest one first. Two devices can each have started one; together they become one.
    private func note(for day: DayKey, of known: [DayNote]) -> DayNote {
        guard let note = known.first else {
            let note = DayNote(day: day)
            // A note for a check-in or a text says nothing about the kind of day, so an earlier choice goes on.
            note.modeRaw = ""
            context.insert(note)
            return note
        }
        if known.count > 1 {
            note.take(known.dropFirst().reduce(note.value) { $0.merged(with: $1.value) })
            known.dropFirst().forEach { $0.moveToTrash() }
        }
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

    /// Sick and travelling go on to the days after it, until the next choice.
    func setMode(_ choice: DayModeChoice, on day: DayKey) {
        let before = notes[day]?.choice, said = journal.ownAnswer(JournalCatalog.sickID, on: day)
        // An answer in the journal that says the opposite would win over the menu, so the newest word replaces it.
        let isOpposite = choice.isContradicted(by: said?.value)
        guard before != choice || isOpposite else { return }
        write(choice, on: day)
        if isOpposite, let factor = factors[JournalCatalog.sickID] { write(factor, nil, on: day, source: .manual, at: Date()) }
        loadJournal()
        save(.scores(from: day))
        let title = choice.mode.title
        let message = choice.goesOn && choice.mode != .normal ? tr("“\(title)” until you change it", "„\(title)“, bis du es änderst")
            : tr("Day set to “\(title)”", "Tag auf „\(title)“ gestellt")
        tell(message, symbol: choice.mode.symbol) { [weak self] in
            guard let self else { return }
            write(before, on: day)
            if isOpposite, let said, let factor = factors[said.factorID] { write(factor, said.value, on: day, source: said.source, at: Date()) }
            loadJournal()
            save(.scores(from: day))
        }
    }

    /// nil = nothing was chosen on this day.
    private func write(_ choice: DayModeChoice?, on day: DayKey) {
        let note = note(for: day)
        note.modeRaw = choice?.code ?? ""
        note.touch()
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
