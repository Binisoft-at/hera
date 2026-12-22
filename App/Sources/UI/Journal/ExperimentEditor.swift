import SwiftUI
import BinisoftKit
import HeraCore

/// Plan an experiment, or look at one that is running or over. `key`: a stored experiment, an idea, or a question to start from.
struct ExperimentEditor: View {
    let key: String?

    @Environment(AppModel.self) private var app

    var body: some View {
        let today = DayKey(Date())
        if let stored = app.store.experiments.first(where: { $0.key == key }) {
            if let item = ExperimentItem(stored, factors: app.store.factors) {
                // Until its first day an experiment can still be changed.
                if item.experiment.firstDay > today {
                    ExperimentForm(stored: stored, draft: draft(stored, today))
                } else {
                    ExperimentDetail(item: item)
                }
            } else {
                ExperimentForm(stored: stored, draft: draft(stored, today))
            }
        } else if let draft = ExperimentDraft(key: key, factors: app.store.factors, today: today) {
            ExperimentForm(stored: nil, draft: draft)
        } else {
            HeraPage {
                EmptyHint(symbol: "flask", title: tr("This experiment is gone", "Dieses Experiment gibt es nicht mehr"),
                          message: tr("It was deleted, perhaps on another device.", "Es wurde gelöscht, vielleicht auf einem anderen Gerät."),
                          hera: .uncertain)
                    .padding(.top, Space.section)
            }
            .navigationTitle(tr("Experiment", "Experiment"))
            .inlineNavigationTitle()
        }
    }

    private func draft(_ stored: StoredPlan<ExperimentPlan>, _ today: DayKey) -> ExperimentDraft {
        ExperimentDraft(stored.content, start: stored.startDay, factors: app.store.factors, today: today)
    }
}

/// Six small decisions: what, how, which number, which design, how long, from when.
struct ExperimentForm: View {
    /// nil = new. A stored one without a first day came from a file.
    let stored: StoredPlan<ExperimentPlan>?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ExperimentDraft
    @State private var book: JournalBook?
    @State private var isChoosing = false
    @State private var isDeleting = false

    init(stored: StoredPlan<ExperimentPlan>?, draft: ExperimentDraft) {
        self.stored = stored
        _draft = State(initialValue: draft)
    }

    private var today: DayKey { DayKey(Date()) }
    private var isStarted: Bool { stored?.startDay != nil }

    var body: some View {
        Form {
            if !draft.text.isEmpty {
                Section { Text(draft.text).font(.subheadline).foregroundStyle(Palette.body) }.listRowBackground(Palette.card)
            }
            factorSection
            if let factor = draft.factor {
                ExperimentChangeSection(draft: $draft, factor: factor)
                outcomeSection
                designSection
                startSection(factor)
                questionSection
                summary(factor)
            } else if stored == nil {
                // An idea fills in the whole form, so it must not replace a plan that is already stored.
                ideasSection
            }
            if let stored { deleteSection(stored) }
        }
        .formStyle(.grouped)
        .settingsRoom()
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(isStarted ? tr("Experiment", "Experiment") : tr("New experiment", "Neues Experiment"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isStarted ? tr("Save", "Sichern") : tr("Start", "Starten")) { save() }.disabled(!draft.isComplete)
            }
        }
        .navigationDestination(isPresented: $isChoosing) {
            ExperimentFactorPicker(chosen: draft.factor?.id) { factor in
                draft.choose(factor)
                isChoosing = false
            }
        }
        .task(id: app.health.version) { book = await app.journalBook(from: today - 60, to: today) }
        .sensoryFeedback(.selection, trigger: draft.design)
    }

    // MARK: What

    private var factorSection: some View {
        Section {
            Button { isChoosing = true } label: {
                HStack(spacing: Space.medium) {
                    if let factor = draft.factor {
                        JournalSetupLabel(factor: factor)
                    } else {
                        SymbolBadge(symbol: "questionmark")
                        Text(tr("Choose something", "Etwas auswählen")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).frame(minHeight: 44)
                        Spacer(minLength: 0)
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } header: {
            SettingsHeader(tr("What do you want to try?", "Was möchtest du ausprobieren?"))
        } footer: {
            if draft.factor == nil {
                SettingsFooter(tr("Change one thing for a while, then compare. Hera does the counting.", "Ändere eine Zeit lang eine Sache und vergleiche dann. Hera zählt mit."))
            } else if hasOther {
                SettingsFooter(tr("Another experiment is running at that time. Two changes at once are hard to tell apart.",
                                  "In dieser Zeit läuft schon ein Experiment. Zwei Änderungen auf einmal lassen sich schwer auseinanderhalten."))
            }
        }
        .listRowBackground(Palette.card)
    }

    /// A first idea is easier than an empty page. It fills in everything, and all of it can still be changed.
    @ViewBuilder private var ideasSection: some View {
        let ideas = ExperimentIdeaRow.open(app)
        if !ideas.isEmpty {
            Section(heading: tr("Ideas to try", "Ideen zum Ausprobieren")) {
                ForEach(ideas) { idea in
                    Button {
                        guard let new = ExperimentDraft(key: idea.key, factors: app.store.factors, today: today) else { return }
                        withAnimation(.snappy) { draft = new }
                    } label: {
                        ExperimentIdeaRow(idea: idea)
                    }
                    .buttonStyle(.plain)
                }
            }
            .listRowBackground(Palette.card)
        }
    }

    private var hasOther: Bool {
        guard let end = draft.plan(key: "draft")?.experiment(startingOn: draft.firstDay, factors: app.store.factors)?.lastDay else { return false }
        return app.store.startedExperiments.contains {
            $0.stored.id != stored?.id && !$0.stored.isFinished && $0.experiment.firstDay <= end && $0.experiment.lastDay >= max(draft.firstDay, today)
        }
    }

    // MARK: Which number

    private var outcomeSection: some View {
        Section {
            Picker(selection: $draft.outcome) {
                ForEach(draft.outcomes, id: \.self) { metric in Label(metric.title, systemImage: metric.symbol).tag(metric) }
            } label: {
                Text(tr("Compare", "Vergleiche")).foregroundStyle(Palette.text)
            }
        } header: {
            SettingsHeader(tr("What might change?", "Was könnte sich ändern?"))
        } footer: {
            SettingsFooter(tr("One number, chosen before you start. That keeps chance findings rare.",
                              "Ein Wert, gewählt vor dem Start. So bleiben Zufallstreffer selten."))
        }
        .listRowBackground(Palette.card)
    }

    // MARK: Design and length

    private var designSection: some View {
        Section {
            Picker(tr("Design", "Ablauf"), selection: $draft.design) {
                Text(tr("Before and after", "Vorher, nachher")).tag(ExperimentDesign.beforeAfter)
                Text(tr("Coin flip", "Münzwurf")).tag(ExperimentDesign.alternate)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Picker(selection: Binding { draft.length } set: { draft.choose(length: $0) }) {
                ForEach(lengths, id: \.self) { days in Text(lengthText(days)).tag(days) }
            } label: {
                Text(tr("Length", "Dauer")).foregroundStyle(Palette.text)
            }
        } header: {
            SettingsHeader(tr("How does it work?", "Wie läuft es ab?"))
        } footer: {
            SettingsFooter(draft.design == .beforeAfter
                ? tr("First live as usual, then with the change. Easy to do, but other things can change at the same time.",
                     "Zuerst wie gewohnt, dann mit der Änderung. Leicht zu machen, aber anderes kann sich gleichzeitig ändern.")
                : tr("Every morning Hera shows whether today is a day with the change. A coin decides, so weekends fall on both sides. Harder to do, but fairer.",
                     "Jeden Morgen zeigt Hera, ob heute ein Tag mit der Änderung ist. Eine Münze entscheidet, so verteilen sich Wochenenden auf beide Seiten. Aufwendiger, aber fairer."))
        }
        .listRowBackground(Palette.card)
    }

    private var lengths: [Int] { ExperimentPlan.lengths.contains(draft.length) ? ExperimentPlan.lengths : (ExperimentPlan.lengths + [draft.length]).sorted() }

    private func lengthText(_ days: Int) -> String {
        draft.design == .beforeAfter ? tr("2 × \(days) days", "2 × \(days) Tage") : tr("\(days * 2) days", "\(days * 2) Tage")
    }

    // MARK: Start

    private func startSection(_ factor: JournalFactor) -> some View {
        let baseline = book.map { ExperimentBaseline(draft.change.goal, factor: factor, answers: $0, before: draft.start, days: draft.usualDays) }
        return Section {
            DatePicker(selection: Binding { draft.start.start() } set: { draft.start = DayKey($0) }, in: earliest.start()..., displayedComponents: .date) {
                Text(draft.countsPastDays ? tr("Change from", "Änderung ab") : tr("Starts", "Beginn")).foregroundStyle(Palette.text)
            }
            .environment(\.locale, HeraLanguage.locale)
            if let baseline, canCount(baseline) {
                Toggle(isOn: $draft.usesPastDays) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Count the days before", "Die Tage davor zählen")).foregroundStyle(Palette.text)
                        Text(tr("\(baseline.answered) of the last \(baseline.days) days are answered.", "\(baseline.answered) der letzten \(baseline.days) Tage sind beantwortet."))
                            .font(.caption)
                            .foregroundStyle(Palette.label)
                    }
                }
                .tint(Palette.accent)
            }
        } header: {
            SettingsHeader(tr("When do you start?", "Wann beginnst du?"))
        } footer: {
            if let baseline, baseline.isAlike {
                SettingsFooter(tr("Lately you already did this on most days, so there may be little to compare.",
                                  "Zuletzt hast du das schon an den meisten Tagen so gemacht. Vielleicht gibt es dann wenig zu vergleichen."))
            } else if draft.countsPastDays {
                SettingsFooter(tr("The usual days are already done, the change can begin right away.", "Die gewohnten Tage sind schon vorbei, die Änderung kann gleich beginnen."))
            }
        }
        .listRowBackground(Palette.card)
        .onChange(of: baseline.map { canCount($0) } ?? true) { _, can in if !can { draft.usesPastDays = false } }
    }

    /// A stored start that is still ahead stays reachable.
    private var earliest: DayKey { min(today, draft.start) }

    private func canCount(_ baseline: ExperimentBaseline) -> Bool {
        draft.design == .beforeAfter && baseline.isUsable && draft.start <= today + 1
    }

    // MARK: Question and summary

    private var questionSection: some View {
        Section(heading: tr("Your question", "Deine Frage")) {
            TextField(tr("Your question", "Deine Frage"), text: $draft.question, prompt: Text(draft.suggestion ?? "").foregroundStyle(Palette.axis), axis: .vertical)
                .lineLimit(1...4)
        }
        .listRowBackground(Palette.card)
    }

    private func summary(_ factor: JournalFactor) -> some View {
        Section {
            if let experiment = draft.plan(key: "draft")?.experiment(startingOn: draft.firstDay, factors: app.store.factors) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(ExperimentText.title(experiment, factor)).font(.headline).foregroundStyle(Palette.text)
                    Label(tr("\(HeraFormat.day(experiment.firstDay)) to \(HeraFormat.day(experiment.lastDay))", "\(HeraFormat.day(experiment.firstDay)) bis \(HeraFormat.day(experiment.lastDay))"),
                          systemImage: "calendar")
                    Label(tr("Result on \(HeraFormat.day(experiment.resultDay))", "Ergebnis am \(HeraFormat.day(experiment.resultDay))"), systemImage: "flag.checkered")
                    if !factor.isAutomatic {
                        Label(tr("The question appears in your journal every day", "Die Frage steht jeden Tag in deinem Journal"), systemImage: "checklist")
                    }
                    if factor.isMedicine {
                        Label(tr("Only change medication together with your doctor", "Ändere Medikamente nur gemeinsam mit deiner Ärztin oder deinem Arzt"), systemImage: "cross.case")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Palette.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
            }
        }
        .listRowBackground(Palette.card)
    }

    private func deleteSection(_ stored: StoredPlan<ExperimentPlan>) -> some View {
        Section {
            Button(tr("Delete experiment", "Experiment löschen"), role: .destructive) { isDeleting = true }
                .foregroundStyle(Palette.danger)
                .confirmationDialog(tr("Delete this experiment?", "Dieses Experiment löschen?"), isPresented: $isDeleting, titleVisibility: .visible) {
                    Button(tr("Delete", "Löschen"), role: .destructive) {
                        app.store.deletePlan(stored.id)
                        dismiss()
                    }
                    Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
                }
        }
        .listRowBackground(Palette.card)
    }

    private func save() {
        let store = app.store
        guard let factor = draft.factor else { return }
        let key = stored?.key ?? ExperimentPlan.newKey(factor: factor.id, on: today, taken: Set(store.experiments.map(\.key)))
        guard let plan = draft.plan(key: key) else { return }
        // Without the daily question there would be nothing to compare.
        let isCheckIn = JournalCatalog.checkIn.contains { $0.id == factor.id }
        if !factor.isAutomatic, !isCheckIn, !store.isOn(factor) { store.setOn(true, factor: factor) }
        store.saveExperiment(plan, startingOn: draft.firstDay)
        app.store.tell(isStarted ? tr("Experiment saved", "Experiment gesichert") : tr("Experiment planned", "Experiment geplant"), symbol: "flask.fill")
        dismiss()
    }
}
