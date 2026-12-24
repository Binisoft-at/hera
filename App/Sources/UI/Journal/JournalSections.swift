import SwiftUI
import HeraCore

/// What Hera filled in by herself, with the measured value behind every answer.
struct JournalAutomaticSection: View {
    let page: JournalDay

    @Environment(AppModel.self) private var app
    @State private var showsUnknown = false
    /// An older day is read from the archive first. After a moment without a result there is none.
    @State private var waitedFor: DayKey?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(JournalSlot.automatic.title, detail: tr("Filled in from your data. You can correct everything.",
                                                                 "Aus deinen Daten ausgefüllt. Du kannst alles korrigieren."))
            if !page.known.isEmpty {
                JournalCardList(rows: page.known) { row in JournalMeasuredRow(row: row) }
            }
            if isLoading {
                loading
            } else if page.known.isEmpty {
                empty
            }
            if !page.unknown.isEmpty, !isLoading { unknown }
        }
        .task(id: page.day) {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            waitedFor = page.day
        }
    }

    private var isLoading: Bool {
        guard app.health.record(page.day) == nil else { return false }
        return app.health.phase == .starting || app.health.isCalculating || waitedFor != page.day
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Capsule().fill(Palette.raised).frame(width: 180, height: 14)
            Capsule().fill(Palette.raised).frame(width: 120, height: 14)
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Reading your measurements", "Deine Messwerte werden gelesen"))
    }

    @ViewBuilder private var empty: some View {
        HeraCard {
            if app.health.isMirror {
                EmptyHint(symbol: "iphone", title: tr("Comes from your iPhone", "Kommt von deinem iPhone"),
                          message: tr("Open Hera on your iPhone in the same Wi-Fi. Then the measured answers appear here.",
                                      "Öffne Hera am iPhone im selben WLAN. Dann erscheinen die gemessenen Antworten hier."))
            } else if !app.health.hasBeenAsked {
                EmptyHint(symbol: "heart.text.square", title: tr("Hera can fill this in for you", "Hera kann das für dich ausfüllen"),
                          message: tr("With Apple Health, steps, daylight, bedtime and workouts answer themselves.",
                                      "Mit Apple Health beantworten sich Schritte, Tageslicht, Schlafenszeit und Trainings von selbst."),
                          actionTitle: tr("Allow Apple Health", "Apple Health erlauben")) { app.open(.welcome) }
            } else {
                EmptyHint(symbol: "waveform.path.ecg", title: tr("Nothing measured on this day", "An diesem Tag wurde nichts gemessen"),
                          message: tr("You can still answer these yourself below.", "Du kannst diese Fragen unten trotzdem selbst beantworten."))
            }
        }
    }

    private var unknown: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Button { withAnimation(.snappy) { showsUnknown.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(tr("Still open: \(page.unknown.count)", "Noch offen: \(page.unknown.count)"))
                    Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(showsUnknown ? 180 : 0))
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.label)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showsUnknown ? tr("Open", "Offen") : tr("Closed", "Geschlossen"))
            if showsUnknown { JournalCardList(rows: page.unknown) { row in JournalMeasuredRow(row: row) } }
        }
    }
}

/// Experiments that are running on the day, with what to do.
struct JournalExperimentCards: View {
    let day: DayKey

    @Environment(AppModel.self) private var app

    var body: some View {
        let items = app.store.startedExperiments.filter { !$0.stored.isFinished && ($0.experiment.isRunning(on: day) || isReady($0.experiment)) }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                SectionTitle(items.count == 1 ? tr("Your experiment", "Dein Experiment") : tr("Your experiments", "Deine Experimente"))
                ForEach(items) { item in card(item) }
            }
        }
    }

    /// Today also shows results nobody has filed yet.
    private func isReady(_ experiment: JournalExperiment) -> Bool { day == DayKey(Date()) && day >= experiment.resultDay }

    private func card(_ item: ExperimentItem) -> some View {
        let isActive = isReady(item.experiment) || isChanged(item.experiment)
        return Button { app.open(.experiment(key: item.stored.key)) } label: {
            HeraCard {
                HStack(alignment: .top, spacing: Space.medium) {
                    SymbolBadge(symbol: item.factor.symbol, tint: isActive ? item.factor.group.rowTint : Palette.label, size: 40)
                    VStack(alignment: .leading, spacing: 6) {
                        if isReady(item.experiment) {
                            Text(tr("Your result is here", "Dein Ergebnis ist da")).font(.headline).foregroundStyle(Palette.text)
                            Text(item.stored.content.question).font(.footnote).foregroundStyle(Palette.label)
                        } else {
                            Text(ExperimentText.instruction(item.experiment, item.factor, on: day)).font(.headline).foregroundStyle(Palette.text)
                            Text(ExperimentText.status(item.experiment, today: day)).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
                            ExperimentPhaseBar(experiment: item.experiment, day: day)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).padding(.top, 4)
                        .accessibilityHidden(true)
                }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .accessibilityHint(item.stored.content.question)
    }

    private func isChanged(_ experiment: JournalExperiment) -> Bool {
        if case .changed = experiment.phase(on: day) { true } else { false }
    }
}

/// What the running programs plan for the day.
struct JournalPlanSection: View {
    let day: DayKey

    @Environment(AppModel.self) private var app

    var body: some View {
        let agenda = app.agenda(on: day)
        if !agenda.items.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                SectionTitle(tr("From your programs", "Aus deinen Programmen"), detail: detail(agenda), actionTitle: tr("All", "Alle")) { app.open(.programs) }
                ForEach(programs(agenda), id: \.self) { key in
                    card(title: agenda.titles[key] ?? key, items: agenda.items.filter { $0.program == key })
                }
            }
        }
        OwnSessionsDone(day: day)
    }

    private func detail(_ agenda: Agenda) -> String? {
        let count = agenda.counted.count
        return count == 0 ? nil : HeraFormat.count(agenda.doneCount, of: count)
    }

    /// In the order of the first item of each program.
    private func programs(_ agenda: Agenda) -> [String] {
        var seen: Set<String> = []
        return agenda.items.map(\.program).filter { seen.insert($0).inserted }
    }

    private func card(title: String, items: [PlannedItem]) -> some View {
        RowCard {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
                // The tick has a margin of its own, so its circle starts where the words do.
                ForEach(items) { item in PlanRow(item: item).padding(.leading, -Space.medium) }
            }
        }
    }
}

/// A free text for the day. Saved by itself a moment after the last letter.
struct JournalNoteCard: View {
    let day: DayKey
    /// The page shows no figure while the keyboard is up.
    @Binding var isOpen: Bool

    @Environment(AppModel.self) private var app
    @State private var text = ""
    @State private var hasRead = false
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Note", "Notiz"))
            HeraCard {
                TextField(tr("Note", "Notiz"), text: $text,
                          prompt: Text(tr("What was special about this day?", "Was war an diesem Tag besonders?")).foregroundStyle(Palette.axis), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .foregroundStyle(Palette.text)
                    .lineLimit(3...12)
                    .focused($isWriting)
                    .accessibilityLabel(tr("Note for this day", "Notiz zu diesem Tag"))
            }
            .contentShape(.rect)
            .onTapGesture { isWriting = true }
            if isWriting {
                Button(tr("Done", "Fertig")) { isWriting = false }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                    .contentShape(.rect)
            }
        }
        .onAppear(perform: read)
        .onChange(of: stored) { if !isWriting { text = stored } }
        .onChange(of: isWriting) {
            isOpen = isWriting
            if !isWriting { save() }
        }
        .task(id: text) {
            guard hasRead, isWriting else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            save()
        }
        .onDisappear {
            isOpen = false
            save()
        }
    }

    private var stored: String { app.store.notes[day]?.text ?? "" }

    private func read() {
        guard !hasRead else { return }
        text = stored
        hasRead = true
    }

    private func save() {
        guard hasRead else { return }
        app.store.setText(text.trimmingCharacters(in: .whitespacesAndNewlines), on: day)
    }
}
