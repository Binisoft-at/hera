import SwiftUI
import BinisoftKit
import HeraCore

/// The page of a journal question. nil: write a new one. Own questions can be changed, built-in ones switched on and off.
struct FactorEditor: View {
    let id: String?

    @Environment(AppModel.self) private var app

    var body: some View {
        if let id {
            if let factor = app.store.factors[id] {
                if factor.isCustom {
                    FactorForm(factor: factor)
                } else {
                    FactorPage(factor: factor)
                }
            } else {
                HeraPage {
                    EmptyHint(symbol: "questionmark.circle", title: tr("This question is gone", "Diese Frage gibt es nicht mehr"),
                              message: tr("It was deleted, perhaps on another device.", "Sie wurde gelöscht, vielleicht auf einem anderen Gerät."),
                              hera: .uncertain)
                        .padding(.top, Space.section)
                }
                .navigationTitle(tr("Question", "Frage"))
                .inlineNavigationTitle()
            }
        } else {
            FactorForm(factor: nil)
        }
    }
}

/// Write or change an own question.
private struct FactorForm: View {
    /// nil = new.
    let factor: JournalFactor?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FactorDraft
    @State private var isDeleting = false
    @FocusState private var isNaming: Bool

    init(factor: JournalFactor?) {
        self.factor = factor
        _draft = State(initialValue: factor.map { FactorDraft($0) } ?? FactorDraft())
    }

    /// With answers the kind stays, otherwise the old answers would mean something else.
    private var isKindFixed: Bool {
        guard let factor else { return false }
        return app.store.answers.contains { $0.factorID == factor.id }
    }

    var body: some View {
        Form {
            // First, because the mark in the journal leads here.
            if let factor { FactorFindings(factor: factor) }
            naming
            kind
            time
            symbols
            if let factor {
                FactorSwitches(factor: factor)
                FactorHistory(factor: factor)
                delete(factor)
            }
        }
        .formStyle(.grouped)
        .settingsRoom()
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(factor == nil ? tr("New question", "Neue Frage") : tr("Question", "Frage"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Save", "Sichern")) { save() }.disabled(!draft.isComplete)
            }
        }
        .onAppear { if factor == nil { isNaming = true } }
    }

    // MARK: Name

    private var naming: some View {
        Section {
            TextField(tr("Name", "Name"), text: $draft.name, prompt: Text(tr("For example: Green tea", "Zum Beispiel: Grüner Tee")).foregroundStyle(Palette.axis))
                .foregroundStyle(Palette.text)
                .focused($isNaming)
            TextField(tr("Note", "Hinweis"), text: $draft.note, prompt: Text(tr("A short hint, if you like", "Ein kurzer Hinweis, wenn du magst")).foregroundStyle(Palette.axis))
                .foregroundStyle(Palette.text)
        } header: {
            SettingsHeader(tr("What do you want to note?", "Was möchtest du festhalten?"))
        } footer: {
            if let twin {
                SettingsFooter(tr("There is already a question “\(twin.title.text)”.", "Es gibt schon eine Frage „\(twin.title.text)“."))
            }
        }
        .listRowBackground(Palette.card)
    }

    private var twin: JournalFactor? {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let known = app.store.factors.factor(named: name), known.id != factor?.id else { return nil }
        return known
    }

    // MARK: Kind of answer

    private var kind: some View {
        Section {
            Picker(selection: $draft.kind) {
                ForEach(FactorDraft.Kind.allCases) { kind in Text(kind.title).tag(kind) }
            } label: {
                Text(tr("Kind", "Art")).foregroundStyle(Palette.text)
            }
            .disabled(isKindFixed)
            if draft.kind == .amount { amount }
            if draft.kind == .scale {
                Picker(selection: $draft.top) {
                    ForEach(tops, id: \.self) { top in Text(verbatim: "\(top)").tag(top) }
                } label: {
                    Text(tr("From 1 to", "Von 1 bis")).foregroundStyle(Palette.text)
                }
                .disabled(isKindFixed)
            }
        } header: {
            SettingsHeader(tr("How do you answer?", "Wie antwortest du?"))
        } footer: {
            SettingsFooter(isKindFixed ? tr("There are already answers, so the kind stays the same.", "Es gibt schon Antworten, darum bleibt die Art gleich.") : draft.kind.example)
        }
        .listRowBackground(Palette.card)
    }

    @ViewBuilder private var amount: some View {
        TextField(tr("Unit", "Einheit"), text: $draft.unit, prompt: Text(tr("Cups", "Tassen")).foregroundStyle(Palette.axis))
            .foregroundStyle(Palette.text)
        ScrollView(.horizontal) {
            HStack(spacing: Space.small) {
                ForEach(FactorDraft.units, id: \.self) { unit in unitChip(unit.plural.text) }
            }
        }
        .scrollIndicators(.never)
        Picker(selection: $draft.step) {
            ForEach(steps, id: \.self) { step in Text(HeraFormat.number(step, decimals: step == step.rounded() ? 0 : 1)).tag(step) }
        } label: {
            Text(tr("One tap on + adds", "Ein Tippen auf + zählt")).foregroundStyle(Palette.text)
        }
    }

    private func unitChip(_ word: String) -> some View {
        let isSelected = draft.unit == word
        return Button { draft.unit = word } label: {
            Text(word)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Palette.card : Palette.body)
                .padding(.horizontal, Space.medium)
                .frame(minWidth: 44, minHeight: 32)
                .background(isSelected ? Palette.text : Palette.raisedInRow, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// An imported question can have a value that isn't in the short list.
    private var steps: [Double] { FactorDraft.steps.contains(draft.step) ? FactorDraft.steps : (FactorDraft.steps + [draft.step]).sorted() }
    private var tops: [Int] { FactorDraft.tops.contains(draft.top) ? FactorDraft.tops : (FactorDraft.tops + [draft.top]).sorted() }

    // MARK: Day or night

    private var time: some View {
        Section {
            Picker(tr("When", "Wann"), selection: $draft.isNight) {
                Text(JournalSlot.daytime.title).tag(false)
                Text(JournalSlot.nighttime.title).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } header: {
            SettingsHeader(tr("When does it happen?", "Wann passiert es?"))
        } footer: {
            SettingsFooter(draft.isNight ? tr("The evening and the night after this day.", "Der Abend und die Nacht nach diesem Tag.")
                : tr("Between getting up and the evening.", "Zwischen Aufstehen und Abend."))
        }
        .listRowBackground(Palette.card)
    }

    // MARK: Symbol

    private var symbols: some View {
        Section(heading: tr("Symbol", "Symbol")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 4)], spacing: 4) {
                ForEach(symbolNames, id: \.self) { name in symbol(name) }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(Palette.card)
        .sensoryFeedback(.selection, trigger: draft.symbol)
    }

    private var symbolNames: [String] { FactorDraft.symbols.contains(draft.symbol) ? FactorDraft.symbols : [draft.symbol] + FactorDraft.symbols }

    private func symbol(_ name: String) -> some View {
        let isSelected = draft.symbol == name
        return Button { draft.symbol = name } label: {
            Image(systemName: name)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(isSelected ? Palette.onAccent : Palette.body)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? Palette.accent : Palette.raisedInRow, in: .rect(cornerRadius: Space.medium, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Save and delete

    private func save() {
        guard draft.isComplete else { return }
        let store = app.store
        let new = draft.factor(replacing: factor, existing: Set(store.factors.all.map(\.id)))
        // Saving switches a question on. One that was switched off stays off.
        let wasOff = factor.map { !store.isOn($0) } ?? false
        store.saveFactor(new)
        if wasOff { store.setOn(false, factor: new) }
        dismiss()
    }

    private func delete(_ factor: JournalFactor) -> some View {
        Section {
            Button(tr("Delete question", "Frage löschen"), role: .destructive) { isDeleting = true }
                .foregroundStyle(Palette.danger)
                .confirmationDialog(tr("Delete “\(factor.title.text)”?", "„\(factor.title.text)“ löschen?"), isPresented: $isDeleting, titleVisibility: .visible) {
                    Button(tr("Delete", "Löschen"), role: .destructive) {
                        app.store.deleteFactor(factor)
                        dismiss()
                    }
                    Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
                } message: {
                    Text(tr("Its answers no longer count for your patterns. You can undo this right after.",
                            "Ihre Antworten zählen dann nicht mehr für deine Muster. Du kannst das gleich danach rückgängig machen."))
                }
        }
        .listRowBackground(Palette.card)
    }
}
