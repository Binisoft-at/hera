import SwiftUI
import BinisoftKit
import HeraCore

/// Day, laboratory and fasting of the report that is being read, and what needs a look before saving.
struct LabDraftHead: View {
    let draft: LabDraft
    let hasMorePages: Bool
    let change: ((inout LabDraft) -> Void) -> Void
    let readDay: (DayKey) -> Void

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(draft.summary).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).contentTransition(.numericText())
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(notes, id: \.self) { note in
                    Label(note, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Palette.worse).fixedSize(horizontal: false, vertical: true)
                }
                Hairline()
                day
                Hairline()
                laboratory
                Hairline()
                fasting
                if !draft.otherDays.isEmpty { otherDays }
            }
        }
        .padding(.top, Space.small)
    }

    private var notes: [String] {
        draft.issues.map(\.text) + (hasMorePages ? [tr("Only the first \(LabReader.maxPages) pages were read.", "Nur die ersten \(LabReader.maxPages) Seiten wurden gelesen.")] : [])
    }

    private func setDay(_ day: DayKey) {
        change { draft in
            draft.day = day
            draft.issues.removeAll { [.dateMissing, .dateAmbiguous, .dateInFuture, .dateOfReport].contains($0) }
        }
    }

    @ViewBuilder private var day: some View {
        if let chosen = draft.day {
            DatePicker(selection: Binding { chosen.start() } set: { setDay(DayKey($0)) }, in: ...Date(), displayedComponents: .date) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Day of the sample", "Tag der Abnahme")).font(.subheadline).foregroundStyle(Palette.text)
                    if let time = draft.time { Text(tr("at \(time.text)", "um \(time.text)")).font(.caption).foregroundStyle(Palette.label) }
                }
            }
            .frame(minHeight: 36)
        }
        let others = draft.dayCandidates.filter { $0 != draft.day && !draft.otherDays.contains($0) }.prefix(4)
        if draft.day == nil || !others.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(draft.day == nil ? tr("When was the sample taken?", "Wann war die Abnahme?") : tr("Also on the report:", "Steht auch im Befund:")).font(.subheadline).foregroundStyle(Palette.body)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: Space.small) {
                    ForEach(Array(others), id: \.self) { candidate in dayButton(HeraFormat.day(candidate, withYear: true), candidate) }
                    if draft.day == nil { dayButton(tr("Choose a day", "Tag wählen"), DayKey(Date())) }
                }
            }
        }
    }

    private func dayButton(_ title: String, _ day: DayKey) -> some View {
        Button { withAnimation(.snappy) { setDay(day) } } label: { Text(title).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 30) }
            .buttonStyle(.hera)
    }

    private var laboratory: some View {
        HStack(spacing: Space.medium) {
            Text(tr("Laboratory", "Labor")).font(.subheadline).foregroundStyle(Palette.text)
            TextField(tr("Laboratory", "Labor"), text: Binding { draft.lab ?? "" } set: { name in change { $0.lab = name.isEmpty ? nil : name } },
                      prompt: Text(tr("Optional", "Freiwillig")))
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.plain)
        }
        .frame(minHeight: 36)
    }

    private var fasting: some View {
        HStack {
            Text(tr("Fasting", "Nüchtern")).font(.subheadline).foregroundStyle(Palette.text)
            Spacer(minLength: Space.small)
            Picker(tr("Fasting", "Nüchtern"), selection: Binding { draft.fasting } set: { value in change { $0.fasting = value } }) {
                Text(tr("Not known", "Nicht bekannt")).tag(Bool?.none)
                Text(tr("Yes", "Ja")).tag(Bool?.some(true))
                Text(tr("No", "Nein")).tag(Bool?.some(false))
            }
            .labelsHidden()
            .fixedSize()
        }
        .frame(minHeight: 36)
    }

    /// Reports often print earlier samples beside or below the newest one.
    private var otherDays: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Hairline()
            Text(tr("The report also has other samples. Read them too?", "Der Befund hat noch andere Abnahmen. Auch einlesen?")).font(.subheadline).foregroundStyle(Palette.body)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), alignment: .leading)], alignment: .leading, spacing: Space.small) {
                ForEach(draft.otherDays, id: \.self) { day in
                    Button { readDay(day) } label: { Label(HeraFormat.day(day, withYear: true), systemImage: "plus").font(.subheadline).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 30) }
                        .buttonStyle(.hera)
                }
            }
        }
    }
}

/// One recognised row: a tick, the value as printed, how sure Hera is, and what to do when she isn't.
struct LabDraftRowView: View {
    let row: LabDraftRow
    let day: DayKey?
    let edit: () -> Void
    let change: ((inout LabDraftRow) -> Void) -> Void
    let assign: (String) -> Void

    @Environment(AppModel.self) private var app

    private var library: LabLibrary { app.store.labLibrary }
    private var marker: Biomarker? { row.result.markerId.flatMap { library[$0] } }
    private var isSame: Bool { row.duplicate?.isSame == true }

    var body: some View {
        HStack(alignment: .top, spacing: Space.small) {
            tick
            VStack(alignment: .leading, spacing: Space.small) {
                Button(action: edit) { facts }.buttonStyle(.plain).disabled(isSame).accessibilityHint(tr("Edit this row", "Diese Zeile bearbeiten"))
                if !isSame { actions }
            }
            .padding(.vertical, Space.medium)
        }
        .padding(.leading, 6)
        .padding(.trailing, Space.large)
    }

    /// Left out on purpose. Quieter words instead of a faded row, which would be too weak to read.
    private var isLeftOut: Bool { !row.isIncluded && row.group == .ready }

    // MARK: Tick

    private var isTicked: Bool { row.isIncluded && !isSame && (row.duplicate == nil || row.choice != .keepExisting) }

    private var tick: some View {
        Button {
            let ticks = !isTicked
            change { row in
                row.isIncluded = ticks
                // Ticking a doubtful row says that it is right.
                if ticks, row.review != .ready { row.isConfirmed = true }
                if row.duplicate != nil { row.choice = ticks ? .replace : .keepExisting }
            }
        } label: {
            Image(systemName: isSame ? "checkmark" : isTicked ? "checkmark.circle.fill" : "circle")
                .font(isSame ? .footnote.weight(.semibold) : .title2)
                .foregroundStyle(isTicked ? Palette.accent : Palette.label)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isSame || !row.canBeIncluded)
        .padding(.top, 4)
        .sensoryFeedback(.selection, trigger: isTicked)
        .accessibilityLabel(tr("Save \(name)", "\(name) sichern"))
        .accessibilityAddTraits(isTicked ? .isSelected : [])
    }

    // MARK: Facts

    private var name: String { marker?.name ?? (row.result.printedName.isEmpty ? tr("No name", "Ohne Namen") : row.result.printedName) }

    private var value: String {
        guard row.canBeIncluded else { return tr("No value", "Kein Wert") }
        return row.result.shownValue(of: marker, in: marker?.unit(row.result.unit))
    }

    private var status: LabStatus? {
        LabStatusEngine(library: library, person: app.store.labPerson).status(of: row.result, on: day ?? DayKey(Date()))
    }

    private var facts: some View {
        HStack(alignment: .top, spacing: Space.small) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.subheadline.weight(.medium)).foregroundStyle(isLeftOut ? Palette.label : Palette.text)
                if let marker, !row.result.printedName.isEmpty, row.result.printedName != marker.name {
                    Text(tr("printed: \(row.result.printedName)", "gedruckt: \(row.result.printedName)")).font(.caption).foregroundStyle(Palette.label)
                }
                Text(value).font(.headline).foregroundStyle(row.canBeIncluded && !isLeftOut ? Palette.text : Palette.label).monospacedDigit()
                HStack(spacing: 6) {
                    Text(range).foregroundStyle(Palette.label).monospacedDigit()
                    if row.result.hasPrintedRange { LabStatusLabel(status: status) }
                }
                .font(.footnote)
                if row.group == .check || row.group == .unknown {
                    ForEach(row.result.issues.filter { $0 != .unknownMarker }, id: \.self) { issue in Text(issue.text).font(.footnote).foregroundStyle(Palette.worse) }
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.small)
            confidence
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var range: String {
        row.cells.range.isEmpty ? tr("no range", "kein Bereich") : tr("Range \(row.cells.range)", "Bereich \(row.cells.range)")
    }

    private var confidence: some View {
        let mark: (symbol: String, text: String, tint: Color) = switch row.review {
        case .ready: row.isConfirmed ? ("person.fill.checkmark", tr("checked by you", "von dir geprüft"), Palette.better) : ("checkmark.seal.fill", tr("read clearly", "sicher gelesen"), Palette.better)
        case .check: ("eye.fill", tr("please check", "bitte prüfen"), Palette.worse)
        case .open: ("questionmark.circle.fill", tr("not sure", "unsicher"), Palette.worse)
        }
        return HStack(spacing: 6) {
            Image(systemName: mark.symbol).foregroundStyle(mark.tint)
            if !isSame { Image(systemName: "pencil").foregroundStyle(Palette.label) }
        }
        .font(.footnote)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mark.text)
    }

    // MARK: Actions

    @ViewBuilder private var actions: some View {
        switch row.group {
        case .check:
            HStack(spacing: Space.small) {
                if row.canBeIncluded { small(tr("That's right", "Stimmt"), "checkmark") { change { $0.isConfirmed = true; $0.isIncluded = true } } }
                small(tr("Correct it", "Ändern"), "pencil", action: edit)
            }
        case .unknown:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: Space.small) {
                ForEach(row.suggestions.compactMap { library[$0] }) { marker in small(marker.name, "arrow.turn.down.right") { assign(marker.id) } }
                small(tr("Choose a marker", "Marker wählen"), "magnifyingglass", action: edit)
            }
        case .conflict: conflict
        case .ready, .same: EmptyView()
        }
    }

    @ViewBuilder private var conflict: some View {
        if let stored = row.duplicate?.result {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Stored for that day: \(stored.shownValue(of: marker, in: marker?.unit(stored.unit)))", "Für diesen Tag gespeichert: \(stored.shownValue(of: marker, in: marker?.unit(stored.unit)))"))
                    .font(.footnote).foregroundStyle(Palette.body)
                Picker(tr("Which value", "Welcher Wert"), selection: Binding { row.choice } set: { choice in
                    change { row in
                        row.choice = choice
                        if choice != .keepExisting { row.isIncluded = true }
                    }
                }) {
                    Text(tr("Keep stored", "Alten behalten")).tag(LabDraftRow.Choice.keepExisting)
                    Text(tr("Replace", "Ersetzen")).tag(LabDraftRow.Choice.replace)
                    Text(tr("Keep both", "Beide")).tag(LabDraftRow.Choice.keepBoth)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private func small(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 28) }
            .buttonStyle(.hera)
    }
}

/// Corrects one recognised row, with the line of the report above the fields.
struct LabRowSheet: View {
    let scan: LabScan
    let rowID: UUID

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var input: LabValueInput?
    @FocusState private var isValueFocused: Bool

    private var row: LabDraftRow? { scan.draft?.rows.first { $0.id == rowID } }

    var body: some View {
        NavigationStack {
            Form {
                if let row, let input = Binding($input) { fields(row, input).labRows() }
            }
            .formStyle(.grouped)
            .settingsRoom()
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(tr("Correct the row", "Zeile ändern"))
            .inlineNavigationTitle()
            .sheetTitleColour()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Abbrechen")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Fertig"), action: apply).disabled(input?.isComplete != true) }
            }
        }
        .sheetFrame(minWidth: 520, minHeight: 660)
        .sheetEdgeColour()
        .onAppear {
            guard input == nil, let row else { return }
            input = LabValueInput(row.result, sign: scan.draft?.decimalSign)
        }
    }

    @ViewBuilder private func fields(_ row: LabDraftRow, _ input: Binding<LabValueInput>) -> some View {
        Section(heading: tr("On the report", "Im Befund")) { original(row) }
        LabValueForm(input: input, library: app.store.labLibrary, suggestions: row.suggestions, isValueFocused: $isValueFocused)
        if input.wrappedValue.isComplete { LabPreview(result: input.wrappedValue.row(app.labParser, replacing: row).result, day: scan.draft?.day, fasting: scan.draft?.fasting) }
        Section {
            Button(tr("Leave this row out", "Diese Zeile weglassen"), systemImage: "minus.circle") {
                scan.changeRow(rowID, app.store.labReports) { $0.isIncluded = false }
                dismiss()
            }
        }
    }

    @ViewBuilder private func original(_ row: LabDraftRow) -> some View {
        if let picture = crop(row.box) {
            Image(decorative: picture, scale: 1)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: Space.small, style: .continuous))
                .listRowInsets(EdgeInsets(top: Space.small, leading: Space.small, bottom: Space.small, trailing: Space.small))
        }
        Text(row.sourceText).font(.footnote.monospaced()).foregroundStyle(Palette.body).textSelection(.enabled)
            .accessibilityLabel(tr("The line as it was read: \(row.sourceText)", "Die Zeile, wie sie gelesen wurde: \(row.sourceText)"))
    }

    /// The line on the page with a little of its neighbours, over the full width so that the column heads can be told apart.
    private func crop(_ box: LabBox?) -> CGImage? {
        guard let box, let page = scan.picture(box.page) else { return nil }
        let width = CGFloat(page.width), height = CGFloat(page.height)
        let tall = max(box.height, 0.012) * 3.4
        let top = max(0, box.y + box.height / 2 - tall / 2)
        let area = CGRect(x: 0, y: CGFloat(top) * height, width: width, height: CGFloat(tall) * height).integral
        return page.cropping(to: area.intersection(CGRect(x: 0, y: 0, width: width, height: height)))
    }

    private func apply() {
        guard let input else { return }
        let parser = app.labParser
        scan.changeRow(rowID, app.store.labReports) { $0 = input.row(parser, replacing: $0) }
        dismiss()
    }
}
