import SwiftUI
import BinisoftKit
import HeraCore

/// The fields for one value: which marker, the number, the unit and the range of the laboratory. Used for a value typed by hand,
/// a stored value and a row of a report that is being read.
struct LabValueForm: View {
    @Binding var input: LabValueInput
    let library: LabLibrary
    /// Markers with a similar name, for a line Hera doesn't know.
    var suggestions: [String] = []
    @FocusState.Binding var isValueFocused: Bool

    private var marker: Biomarker? { input.markerId.flatMap { library[$0] } }

    var body: some View {
        Section {
            NavigationLink { LabMarkerPicker(selected: input.markerId, library: library) { choose($0) } } label: { markerLabel }
            if marker == nil {
                TextField(tr("Name on the report", "Name im Befund"), text: $input.name)
                ForEach(suggestions.compactMap { library[$0] }) { suggestion in
                    Button { choose(suggestion) } label: { Label(suggestion.name, systemImage: "sparkle.magnifyingglass").foregroundStyle(Palette.accent) }
                        .buttonStyle(.plain)
                }
            }
        } header: {
            SettingsHeader(tr("Marker", "Marker"))
        } footer: {
            if marker == nil { Text(tr("A test Hera doesn't know is kept as printed.", "Ein Test, den Hera nicht kennt, bleibt wie gedruckt.")) }
        }
        Section {
            LabeledContent(tr("Value", "Wert")) {
                TextField(tr("Value", "Wert"), text: $input.value, prompt: Text(example))
                    .labText()
                    .focused($isValueFocused)
                    .font(.title3.weight(.semibold))
            }
            unit
        }
        Section {
            LabeledContent(tr("From", "Von")) { TextField(tr("Lower limit", "Untere Grenze"), text: $input.low, prompt: Text(verbatim: "–")).labText() }
            LabeledContent(tr("To", "Bis")) { TextField(tr("Upper limit", "Obere Grenze"), text: $input.high, prompt: Text(verbatim: "–")).labText() }
        } header: {
            SettingsHeader(tr("Range on the report", "Bereich im Befund"))
        } footer: {
            Text(tr("Only the range of your lab gets a colour. Leave a side empty if there is only one limit.",
                    "Nur der Bereich deines Labors bekommt eine Farbe. Lass eine Seite leer, wenn es nur eine Grenze gibt."))
        }
    }

    private var example: String { input.sign == .comma ? "5,4" : "5.4" }

    private var markerLabel: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: marker?.category.symbol ?? "questionmark", tint: marker == nil ? Palette.label : Palette.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(marker?.name ?? tr("Choose a marker", "Marker wählen")).foregroundStyle(Palette.text)
                if let marker { Text(marker.category.title).font(.footnote).foregroundStyle(Palette.label) }
            }
        }
        .frame(minHeight: 40)
    }

    @ViewBuilder private var unit: some View {
        if let marker {
            Picker(tr("Unit", "Einheit"), selection: chosenUnit(marker)) {
                ForEach(unitNames(marker), id: \.self) { name in Text(name.isEmpty ? tr("Not given", "Nicht angegeben") : name).tag(name) }
            }
        } else {
            LabeledContent(tr("Unit", "Einheit")) { TextField(tr("Unit", "Einheit"), text: $input.unit, prompt: Text(verbatim: "mg/L")).labText() }
        }
    }

    /// "mg/dl" on paper is the library's "mg/dL".
    private func chosenUnit(_ marker: Biomarker) -> Binding<String> {
        Binding { marker.unit(input.unit)?.unit ?? input.unit } set: { input.unit = $0 }
    }

    private func unitNames(_ marker: Biomarker) -> [String] {
        let known = marker.units.map(\.unit)
        let own = marker.unit(input.unit)?.unit ?? input.unit
        return known.contains(own) ? known : known + [own]
    }

    private func choose(_ marker: Biomarker?) {
        if input.name.isEmpty || library[input.markerId ?? ""]?.name == input.name { input.name = marker?.name ?? "" }
        input.markerId = marker?.id
        if let marker, input.unit.isEmpty { input.unit = marker.displayUnit }
    }
}

extension View {
    /// The rows of a form stand on the colour of the cards, also in dark mode. The Mac draws its own boxes.
    @ViewBuilder func labRows() -> some View {
        #if os(iOS)
        listRowBackground(Palette.card)
        #else
        self
        #endif
    }
}

private extension View {
    /// Values can be "<0,5" or "negativ", so it isn't a plain number keyboard.
    func labText() -> some View {
        multilineTextAlignment(.trailing)
            .autocorrectionDisabled()
            .monospacedDigit()
            #if os(iOS)
            .keyboardType(.numbersAndPunctuation)
            .textInputAutocapitalization(.never)
            #else
            .textFieldStyle(.plain)
            #endif
    }
}

/// How Hera understands the fields right now: the value, the word, the three bands, and what looks odd.
struct LabPreview: View {
    let result: LabResult
    let day: DayKey?
    var fasting: Bool?

    @Environment(AppModel.self) private var app

    var body: some View {
        let engine = LabStatusEngine(library: app.store.labLibrary, person: app.store.labPerson)
        let marker = result.markerId.flatMap { engine.library[$0] }
        let status = engine.status(of: result, on: day ?? DayKey(Date()), fasting: fasting)
        Section(heading: tr("This is how Hera reads it", "So liest es Hera")) {
            HStack(spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(result.shownValue(of: marker, in: marker.map { app.store.labUnit($0) })).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                    LabStatusLabel(status: status).font(.footnote)
                }
                Spacer(minLength: Space.small)
                LabBandMark(band: LabBand(status: status, result: result))
            }
            .accessibilityElement(children: .combine)
            ForEach(result.issues, id: \.self) { issue in
                // Without a doubt it is only a note.
                Label(issue.text, systemImage: issue.cost > 0 ? "exclamationmark.circle" : "info.circle").font(.footnote).foregroundStyle(issue.cost > 0 ? Palette.worse : Palette.label)
            }
        }
    }
}

/// Every marker to choose from, with search in both languages.
struct LabMarkerPicker: View {
    let selected: String?
    let library: LabLibrary
    /// nil = keep the test as printed.
    let choose: (Biomarker?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        List {
            Group {
                if search.isEmpty {
                    Section {
                        Button { pick(nil) } label: { row(tr("Not in the list", "Nicht in der Liste"), tr("Kept as printed", "Bleibt wie gedruckt"), isSelected: selected == nil) }
                    }
                    ForEach(LabCategory.allCases) { category in
                        let markers = library.alphabetical(includingBody: false).filter { $0.category == category }
                        if !markers.isEmpty { Section(category.title) { ForEach(markers) { marker in choice(marker) } } }
                    }
                } else {
                    let found = library.search(search, includingBody: false)
                    if found.isEmpty { ContentUnavailableView.search(text: search) }
                    ForEach(found) { marker in choice(marker) }
                }
            }
            .labRows()
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
        .buttonStyle(.plain)
        .searchable(text: $search, prompt: tr("German or English name", "Deutscher oder englischer Name"))
        .navigationTitle(tr("Choose a marker", "Marker wählen"))
        .inlineNavigationTitle()
    }

    private func choice(_ marker: Biomarker) -> some View {
        let other = HeraLanguage.isGerman ? marker.names.en : marker.names.de
        return Button { pick(marker) } label: {
            row(marker.name, [other == marker.name ? nil : other, marker.displayUnit == "ratio" ? nil : marker.displayUnit].compactMap { $0 }.joined(separator: " · "),
                isSelected: marker.id == selected)
        }
    }

    private func row(_ title: String, _ detail: String, isSelected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(Palette.text)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Palette.label) }
            }
            Spacer(minLength: Space.small)
            if isSelected { Image(systemName: "checkmark").foregroundStyle(Palette.accent).fontWeight(.semibold) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func pick(_ marker: Biomarker?) {
        choose(marker)
        dismiss()
    }
}
