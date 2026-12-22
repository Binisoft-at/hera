import SwiftUI
import HeraCore

extension AppModel {
    /// A day of the journal: what the person said and what was measured.
    func journalDay(_ day: DayKey) -> JournalDay {
        JournalDay(day, asked: store.activeFactors, automatic: store.automaticFactors, book: store.journal, readings: health.record(day)?.journal ?? [])
    }

    /// Own and measured answers of a stretch of days, for experiments and the week.
    func journalBook(from first: DayKey, to last: DayKey) async -> JournalBook {
        var book = JournalBook(store.answers.filter { $0.day >= first && $0.day <= last })
        let archive = health.archive
        let memories = (try? await archive.memories(from: first, to: last)) ?? []
        var readings: [(day: DayKey, list: [JournalReading])] = memories.map { (day: $0.day, list: $0.journal) }
        // The Mac only receives finished days, without the calculation's own notes.
        if readings.isEmpty {
            let records = (try? await archive.records(from: first, to: last)) ?? []
            readings = records.map { (day: $0.day, list: $0.journal) }
        }
        for entry in readings {
            for reading in entry.list {
                guard let value = reading.value else { continue }
                book.insert(JournalAnswer(day: entry.day, factorID: reading.factorID, value: value, source: .automatic, changedAt: .distantPast))
            }
        }
        return book
    }
}

/// A started experiment with everything a page needs to show it.
struct ExperimentItem: Identifiable {
    let stored: StoredPlan<ExperimentPlan>
    let experiment: JournalExperiment
    let factor: JournalFactor

    var id: UUID { stored.id }

    init?(_ stored: StoredPlan<ExperimentPlan>, factors: FactorBook) {
        guard let start = stored.startDay, let experiment = stored.content.experiment(startingOn: start, factors: factors),
              let factor = factors[experiment.factorID] else { return nil }
        self.stored = stored
        self.experiment = experiment
        self.factor = factor
    }
}

extension HeraStore {
    /// Experiments with a first day, the newest one first.
    var startedExperiments: [ExperimentItem] {
        experiments.compactMap { ExperimentItem($0, factors: factors) }.sorted { $0.experiment.firstDay > $1.experiment.firstDay }
    }

    /// The person has looked at yesterday's answers and they are right.
    func confirm(_ rows: [JournalRow]) {
        for row in rows where row.isCopied { answer(row.factor, row.value, on: row.day) }
    }
}

extension JournalGroup {
    /// The colour of a question's symbol.
    var rowTint: Color {
        switch self {
        case .substances, .activity: ScoreKind.strain.ink
        case .food, .diet: ScoreKind.nutrition.ink
        case .supplements, .life: ScoreKind.energy.ink
        case .evening: ScoreKind.sleep.ink
        case .recovery: ScoreKind.recovery.ink
        case .mind: ScoreKind.stress.ink
        case .health, .intimacy, .custom: Palette.accent
        }
    }
}

/// Collects quick changes and hands over the last one, so holding "+" doesn't save forty times.
struct JournalDraft<Content: View>: View {
    let row: JournalRow
    let answer: (JournalValue?) -> Void
    @ViewBuilder let content: (JournalValue?, @escaping (JournalValue?) -> Void) -> Content

    @State private var draft: JournalValue?
    @State private var isChanging = false
    @State private var changes = 0

    var body: some View {
        content(isChanging ? draft : row.value) { change($0) }
            .sensoryFeedback(.selection, trigger: changes)
            .task(id: changes) {
                guard isChanging else { return }
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                commit()
            }
            .onDisappear { commit() }
    }

    private func change(_ value: JournalValue?) {
        draft = value
        isChanging = true
        changes += 1
    }

    private func commit() {
        guard isChanging else { return }
        isChanging = false
        // The same number as measured is still worth saving: the person has confirmed it.
        guard draft != row.value || (draft != nil && row.origin != .person) else { return }
        answer(draft)
    }
}
