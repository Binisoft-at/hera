import SwiftUI
import BinisoftKit
import HeraCore

/// A value typed by hand. Day and laboratory stay for the next one, so a whole report can be typed in one go.
struct LabEntrySheet: View {
    let markerID: String?
    /// Adds to this report: its day, laboratory and fasting are filled in.
    var report: LabReport?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var input = LabValueInput()
    @State private var day = Date()
    @State private var lab = ""
    @State private var fasting: Bool?
    @State private var keepsBoth = false
    @State private var saved: [String] = []
    @State private var isPrepared = false
    @FocusState private var isValueFocused: Bool

    var body: some View {
        let draft = input.isComplete ? makeDraft() : nil
        NavigationStack {
            Form {
                Group {
                    LabValueForm(input: $input, library: app.store.labLibrary, isValueFocused: $isValueFocused)
                    LabSampleFields(day: $day, lab: $lab, fasting: $fasting)
                    if let row = draft?.rows.first {
                        LabPreview(result: row.result, day: DayKey(day), fasting: fasting)
                        if let duplicate = row.duplicate { twin(duplicate) }
                    }
                    if input.markerId != nil || !saved.isEmpty { next(draft) }
                }
                .labRows()
            }
            .formStyle(.grouped)
            .settingsRoom()
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .respectsReduceMotion()
            .navigationTitle(tr("Enter a value", "Wert eintragen"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(saved.isEmpty ? tr("Cancel", "Abbrechen") : tr("Done", "Fertig")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save", "Sichern")) {
                        if let draft { save(draft) }
                        dismiss()
                    }
                    .disabled(draft?.canSave != true)
                }
            }
        }
        .sheetFrame(minWidth: 500, minHeight: 640)
        .sheetEdgeColour()
        .onAppear(perform: prepare)
    }

    private func prepare() {
        guard !isPrepared else { return }
        isPrepared = true
        lab = (report ?? app.store.labReports.first)?.lab ?? ""
        if let report {
            day = report.day.start()
            fasting = report.fasting
        }
        guard let markerID, let marker = app.store.labLibrary[markerID] else { return }
        input = LabValueInput(marker, last: app.store.labHistory.latest(markerID)?.result)
        isValueFocused = true
    }

    private func makeDraft() -> LabDraft {
        let name = lab.trimmingCharacters(in: .whitespacesAndNewlines)
        var row = input.row(app.labParser)
        row.choice = keepsBoth ? .keepBoth : .replace
        var draft = LabDraft(id: UUID(), day: DayKey(day), lab: name.isEmpty ? nil : name, fasting: fasting, rows: [row], decimalSign: input.sign)
        draft.match(with: app.store.labReports)
        return draft
    }

    @ViewBuilder private func twin(_ duplicate: LabDuplicate) -> some View {
        let marker = duplicate.result.markerId.flatMap { app.store.labLibrary[$0] }
        let value = duplicate.result.shownValue(of: marker, in: marker.map { app.store.labUnit($0) })
        Section {
            if duplicate.isSame {
                Label(tr("This value is already stored for that day.", "Dieser Wert ist für diesen Tag schon gespeichert."), systemImage: "checkmark.circle")
            } else {
                Text(tr("For that day \(value) is stored.", "Für diesen Tag ist \(value) gespeichert."))
                Picker(tr("Existing value", "Vorhandener Wert"), selection: $keepsBoth) {
                    Text(tr("Replace", "Ersetzen")).tag(false)
                    Text(tr("Keep both", "Beide behalten")).tag(true)
                }
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder private func next(_ draft: LabDraft?) -> some View {
        Section {
            Button(tr("Save and enter another", "Sichern und nächsten eintragen"), systemImage: "plus.circle") {
                if let draft { save(draft) }
                input = LabValueInput()
                keepsBoth = false
            }
            .disabled(draft?.canSave != true)
        } footer: {
            if !saved.isEmpty { Text(tr("Saved: \(saved.joined(separator: ", "))", "Gesichert: \(saved.joined(separator: ", "))")) }
        }
    }

    private func save(_ draft: LabDraft) {
        let reports = LabSaving.changes([draft], in: app.store.labReports)
        guard !reports.isEmpty, let result = draft.rows.first?.result else { return }
        let name = result.markerId.flatMap { app.store.labLibrary[$0]?.name } ?? result.printedName
        app.store.saveReports(reports, message: tr("\(name) saved", "\(name) gesichert"))
        withAnimation(.snappy) { saved.append(name) }
    }
}

/// Day, laboratory and fasting of a sample.
struct LabSampleFields: View {
    @Binding var day: Date
    @Binding var lab: String
    @Binding var fasting: Bool?

    @Environment(AppModel.self) private var app

    /// Laboratories of earlier reports, so that the name is written the same way. The trend compares only within one laboratory.
    private var known: [String] {
        var seen: Set<String> = []
        return app.store.labReports.compactMap(\.lab).filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(4).map { $0 }
    }

    var body: some View {
        Section(heading: tr("Sample", "Abnahme")) {
            DatePicker(tr("Day", "Tag"), selection: $day, in: ...Date(), displayedComponents: .date)
            LabeledContent(tr("Laboratory", "Labor")) {
                HStack(spacing: Space.small) {
                    TextField(tr("Laboratory", "Labor"), text: $lab, prompt: Text(tr("Optional", "Freiwillig"))).multilineTextAlignment(.trailing)
                        #if os(macOS)
                        .textFieldStyle(.plain)
                        #endif
                    if !known.isEmpty {
                        Menu {
                            ForEach(known, id: \.self) { name in Button(name) { lab = name } }
                        } label: {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Palette.accent).frame(width: 32, height: 32).contentShape(.rect)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .fixedSize()
                        .accessibilityLabel(tr("Earlier laboratories", "Frühere Labore"))
                    }
                }
            }
            Picker(tr("Fasting", "Nüchtern"), selection: $fasting) {
                Text(tr("Not known", "Nicht bekannt")).tag(Bool?.none)
                Text(tr("Yes", "Ja")).tag(Bool?.some(true))
                Text(tr("No", "Nein")).tag(Bool?.some(false))
            }
        }
    }
}

/// Corrects one stored value, or takes it out of its report.
struct LabEditSheet: View {
    let target: LabEditTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var input: LabValueInput?
    @FocusState private var isValueFocused: Bool

    private var report: LabReport? { app.store.labReports.first { $0.id == target.reportID } }
    private var stored: LabResult? { report?.results.first { $0.id == target.resultID } }

    var body: some View {
        NavigationStack {
            Form {
                if let stored, let input = Binding($input) {
                    fields(stored, input).labRows()
                } else {
                    ContentUnavailableView(tr("This value is gone", "Diesen Wert gibt es nicht mehr"), systemImage: "testtube.2")
                }
            }
            .formStyle(.grouped)
            .settingsRoom()
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(tr("Edit value", "Wert bearbeiten"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Save", "Sichern"), action: save).disabled(input?.isComplete != true) }
            }
        }
        .sheetFrame(minWidth: 500, minHeight: 640)
        .sheetEdgeColour()
        .onAppear { if input == nil { input = stored.map { LabValueInput($0) } } }
    }

    @ViewBuilder private func fields(_ stored: LabResult, _ input: Binding<LabValueInput>) -> some View {
        if !stored.printedName.isEmpty {
            Section { LabeledContent(tr("On the report", "Im Befund"), value: stored.printedName) }
        }
        LabValueForm(input: input, library: app.store.labLibrary, isValueFocused: $isValueFocused)
        if input.wrappedValue.isComplete {
            LabPreview(result: input.wrappedValue.result(app.labParser, replacing: stored), day: report?.day, fasting: report?.fasting)
        }
        Section {
            Button(tr("Delete this value", "Diesen Wert löschen"), systemImage: "trash", role: .destructive) {
                dismiss()
                app.store.removeResult(target.resultID, from: target.reportID)
            }
            .foregroundStyle(Palette.danger)
        }
    }

    private func save() {
        guard let input, let stored else { return }
        let result = input.result(app.labParser, replacing: stored)
        app.store.replaceResult(result, in: target.reportID, names: learned(result, stored))
        dismiss()
    }

    /// A name the person assigned by hand is known in the next report.
    private func learned(_ result: LabResult, _ stored: LabResult) -> [String: String] {
        guard let id = result.markerId, id != stored.markerId, !stored.printedName.isEmpty,
              app.store.labLibrary.marker(named: stored.printedName) == nil else { return [:] }
        return [stored.printedName: id]
    }
}
