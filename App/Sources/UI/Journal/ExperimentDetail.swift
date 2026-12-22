import SwiftUI
import BinisoftKit
import HeraCore

/// An experiment that has begun: today's instruction, every day at a glance, and the result when it is over.
struct ExperimentDetail: View {
    let item: ExperimentItem

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var outlook: ExperimentOutlook?
    @State private var isEnding = false
    @State private var isDeleting = false

    private var today: DayKey { DayKey(Date()) }
    private var experiment: JournalExperiment { item.experiment }
    private var isRunning: Bool { experiment.isRunning(on: today) }

    var body: some View {
        HeraPage(spacing: Space.large) {
            header.padding(.top, Space.medium)
            if isRunning, !item.stored.isFinished { todayCard }
            if let outlook {
                result(outlook)
                dayCard(outlook)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            }
            actions
        }
        .navigationTitle(tr("Experiment", "Experiment"))
        .inlineNavigationTitle()
        .task(id: "\(app.health.version)|\(app.store.answers.hashValue)|\(experiment.lastDay.text)") { outlook = await app.outlook(item) }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(spacing: Space.small) {
                Pill(text: ExperimentText.status(experiment, today: today), symbol: isRunning ? "flask.fill" : "flag.checkered", tint: isRunning ? Palette.accent : Palette.label)
                if item.stored.isFinished { Pill(text: tr("Filed", "Abgelegt"), symbol: "archivebox") }
            }
            Text(item.stored.content.question)
                .font(.title2.weight(.bold))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(ExperimentText.title(experiment, item.factor)).font(.subheadline).foregroundStyle(Palette.label)
            if !item.stored.content.text.isEmpty {
                Text(item.stored.content.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: Today

    private var todayCard: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Today", "Heute"), detail: ExperimentText.instruction(experiment, item.factor, on: today))
            if let row {
                HeraCard(padding: 0) {
                    Group {
                        if item.factor.isAutomatic { JournalMeasuredRow(row: row) } else { JournalQuestionRow(row: row) }
                    }
                    .padding(.horizontal, Space.medium)
                    .padding(.vertical, Space.small)
                }
            }
        }
    }

    /// The check-in questions are answered in the check-in.
    private var row: JournalRow? {
        guard !JournalCatalog.checkIn.contains(where: { $0.id == item.factor.id }) else { return nil }
        let reading = app.health.record(today)?.journal.first { $0.factorID == item.factor.id }
        return JournalRow(day: today, factor: item.factor, own: app.store.journal.ownAnswer(item.factor.id, on: today), reading: reading)
    }

    // MARK: Days

    private func dayCard(_ outlook: ExperimentOutlook) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Your days", "Deine Tage"),
                         detail: tr("\(HeraFormat.day(experiment.firstDay)) to \(HeraFormat.day(experiment.lastDay))", "\(HeraFormat.day(experiment.firstDay)) bis \(HeraFormat.day(experiment.lastDay))"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ExperimentDayGrid(days: outlook.days)
                    if outlook.result.adherence.days > 0 {
                        Text(ExperimentText.adherence(outlook.result.adherence)).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: Result

    private func result(_ outlook: ExperimentOutlook) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Result", "Ergebnis"))
            ExperimentResultCard(item: item, result: outlook.result)
        }
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 0) {
            if isRunning, !item.stored.isFinished {
                action(tr("End early", "Vorzeitig beenden"), "stop.circle", tint: Palette.text) { isEnding = true }
                    .confirmationDialog(tr("End this experiment now?", "Dieses Experiment jetzt beenden?"), isPresented: $isEnding, titleVisibility: .visible) {
                        Button(tr("End", "Beenden"), role: .destructive) { end() }
                        Button(tr("Keep going", "Weitermachen"), role: .cancel) {}
                    } message: {
                        Text(endingNote)
                    }
            } else {
                if item.stored.isFinished {
                    action(tr("Bring back to the overview", "Zurück in die Übersicht"), "tray.and.arrow.up", tint: Palette.text) { file(false) }
                } else {
                    action(tr("File it away", "Ablegen"), "archivebox", tint: Palette.text) { file(true) }
                }
                action(tr("Do it again", "Noch einmal machen"), "arrow.counterclockwise", tint: Palette.text) {
                    app.open(.experiment(key: ExperimentDraft.key(factor: item.factor.id)))
                }
            }
            action(tr("Delete", "Löschen"), "trash", tint: Palette.danger) { isDeleting = true }
                .confirmationDialog(tr("Delete this experiment?", "Dieses Experiment löschen?"), isPresented: $isDeleting, titleVisibility: .visible) {
                    Button(tr("Delete", "Löschen"), role: .destructive) {
                        app.store.deletePlan(item.stored.id)
                        dismiss()
                    }
                    Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
                } message: {
                    Text(tr("Your journal answers stay.", "Deine Antworten im Journal bleiben."))
                }
        }
    }

    private func action(_ title: String, _ symbol: String, tint: Color, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The plan with only the days that are over. nil when there is nothing to compare yet.
    private var ended: ExperimentPlan? { item.stored.content.ended(after: today - 1, startedOn: experiment.firstDay) }

    private var endingNote: String {
        ended == nil ? tr("There is no day with the change yet, so there will be no result.", "Es gibt noch keinen Tag mit der Änderung, also auch kein Ergebnis.")
            : tr("Hera compares the days up to yesterday. A comparison needs at least ten days on each side.",
                 "Hera vergleicht die Tage bis gestern. Ein Vergleich braucht mindestens zehn Tage auf jeder Seite.")
    }

    private func end() {
        if let ended {
            let store = app.store, before = item.stored.content
            store.saveExperiment(ended, startingOn: nil)
            app.toasts.show(tr("Experiment ended", "Experiment beendet"), symbol: "flag.checkered") { store.saveExperiment(before, startingOn: nil) }
        } else {
            file(true)
        }
    }

    private func file(_ isFiled: Bool) {
        let store = app.store, id = item.stored.id
        store.setFinished(isFiled, plan: id, showsMessage: false)
        app.toasts.show(isFiled ? tr("Experiment filed", "Experiment abgelegt") : tr("Back in the overview", "Wieder in der Übersicht"), symbol: "archivebox.fill") {
            store.setFinished(!isFiled, plan: id, showsMessage: false)
        }
        if isFiled { dismiss() }
    }
}
