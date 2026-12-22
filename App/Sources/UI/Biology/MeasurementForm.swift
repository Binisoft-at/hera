import SwiftUI
import HeraCore

/// The number, the day and Save. Below, what was typed in before, with a way to delete a slip.
struct MeasurementForm: View {
    let kind: MeasurementKind
    let chooseOther: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var values: [Double?]
    @State private var date = Date()
    @FocusState private var focus: String?

    init(kind: MeasurementKind, chooseOther: @escaping () -> Void) {
        self.kind = kind
        self.chooseOther = chooseOther
        _values = State(initialValue: kind.fields.map { _ in nil })
    }

    private var day: DayKey { DayKey(date) }

    var body: some View {
        HeraPage(spacing: Space.medium) {
            numbers
            if isVeryHighPressure { urgent }
            details
            NoteLine(symbol: "lightbulb", text: kind.tip.text).padding(.horizontal, 4)
            if !entries.isEmpty { history }
            Button(tr("Measure something else", "Etwas anderes messen"), systemImage: "square.grid.2x2", action: chooseOther)
                .font(.subheadline.weight(.medium))
                .buttonStyle(.plain)
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Save", "Sichern"), systemImage: "checkmark", action: save).disabled(!kind.canSave(values))
            }
            #if os(iOS)
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("Done", "Fertig")) { focus = nil }
            }
            #endif
        }
        .animation(.snappy, value: isVeryHighPressure)
    }

    // MARK: Numbers

    private var numbers: some View {
        HeraCard {
            VStack(spacing: Space.large) {
                ForEach(Array(kind.fields.enumerated()), id: \.element.id) { index, field in
                    if index > 0 { Hairline() }
                    VStack(spacing: Space.small) {
                        if let name = field.name { Text(name.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.label) }
                        NumberDial(title: field.name?.text ?? kind.title, unit: field.metric.shownUnit, scale: scale(field), value: value(index),
                                   placeholder: placeholder(field), key: field.id, focus: $focus)
                    }
                }
                if let problem = pairProblem {
                    Label(problem, systemImage: "info.circle").font(.footnote).foregroundStyle(Palette.body)
                } else {
                    // Keeps its line while it is empty, so nothing jumps under the finger.
                    Text(note ?? " ").font(.footnote).foregroundStyle(Palette.label).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(note == nil ? 0 : 1)
                        .accessibilityHidden(note == nil)
                }
            }
            .padding(.vertical, Space.small)
        }
    }

    /// First that the grey number isn't set yet, because Save stays off until then. Afterwards how far it is from the last one.
    private var note: String? {
        guard focus == nil else { return nil }
        if values.allSatisfy({ $0 == nil }) { return tr("Not set yet. Tap the number.", "Noch nicht eingestellt. Tippe auf die Zahl.") }
        guard kind.fields.count == 1, values.count == 1, let value = values[0], let latest = latestValue(kind.fields[0]) else { return nil }
        let field = kind.fields[0]
        guard field.scale.text(value) != field.scale.text(latest) else { return tr("The same as last time", "Gleich wie beim letzten Mal") }
        let amount = field.text(field.kept(abs(value - latest)))
        return value > latest ? tr("\(amount) more than last time", "\(amount) mehr als beim letzten Mal")
            : tr("\(amount) less than last time", "\(amount) weniger als beim letzten Mal")
    }

    private func value(_ index: Int) -> Binding<Double?> {
        Binding { values.indices.contains(index) ? values[index] : nil } set: { if values.indices.contains(index) { values[index] = $0 } }
    }

    private func latestValue(_ field: MeasurementKind.Field) -> Double? {
        app.health[field.metric].latest(on: day).map { field.scale.clean($0.value * field.metric.shownFactor) }.flatMap { field.scale.accepts($0) ? $0 : nil }
    }

    /// The buttons begin at the last value, so a new weight is one or two taps away.
    private func scale(_ field: MeasurementKind.Field) -> NumberScale {
        var scale = field.scale
        if let latest = latestValue(field) { scale.start = latest }
        return scale
    }

    private func placeholder(_ field: MeasurementKind.Field) -> String { latestValue(field).map { field.scale.text($0) } ?? "–" }

    /// Limits are explained next to the number itself; only the order of a pair needs its own line.
    private var pairProblem: String? {
        guard kind.fields.count > 1, values.allSatisfy({ $0 != nil }) else { return nil }
        return kind.problem(values)
    }

    /// The same limits as in the calculation. Said here at once, not only after saving.
    private var isVeryHighPressure: Bool {
        guard kind.metric == .systolic, values.count == 2, pairProblem == nil else { return false }
        return BioPressureReading.isVeryHigh(values[0] ?? 0, values[1])
    }

    private var urgent: some View {
        HeraCard {
            Label {
                Text(BioNote.veryHighBloodPressure.text).font(.subheadline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "heart.text.clipboard").foregroundStyle(Palette.worse)
            }
        }
    }

    // MARK: Day and last value

    private var details: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                DatePicker(tr("Day", "Tag"), selection: $date, in: ...Date(), displayedComponents: .date)
                    .environment(\.locale, HeraLanguage.locale)
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                if let latest = app.health.latest(kind, on: day) {
                    Hairline()
                    ValueRow(title: tr("Last value", "Letzter Wert"), value: kind.text(latest.values), note: HeraFormat.relativeDay(latest.day, today: DayKey(Date())))
                }
                if hasEntry {
                    NoteLine(symbol: "arrow.triangle.2.circlepath", text: tr("You already entered a value for this day. Saving replaces it.",
                                                                             "Für diesen Tag hast du schon einen Wert eingetragen. Sichern ersetzt ihn."))
                }
            }
        }
    }

    private var hasEntry: Bool { app.store.measurements.contains { $0.metric == kind.metric && $0.day == day } }

    // MARK: What was typed in before

    private struct Entry: Identifiable {
        let day: DayKey
        let ids: [UUID]
        let text: String
        var id: Int { day.number }
    }

    /// The newest five days. A pair is one entry.
    private var entries: [Entry] {
        let metrics = Set(kind.fields.map(\.metric))
        let days = Dictionary(grouping: app.store.measurements.filter { metrics.contains($0.metric) }, by: \.day)
        return days.keys.sorted(by: >).prefix(5).map { day in
            let found = days[day] ?? []
            return Entry(day: day, ids: found.map(\.id), text: kind.text(kind.fields.map { field in found.first { $0.metric == field.metric }?.value }))
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Entered by you", "Von dir eingetragen")).padding(.top, Space.medium)
            HeraCard {
                VStack(spacing: Space.small) {
                    ForEach(entries) { entry in line(entry) }
                }
            }
        }
    }

    private func line(_ entry: Entry) -> some View {
        HStack(spacing: Space.medium) {
            Text(HeraFormat.relativeDay(entry.day, today: DayKey(Date()))).font(.subheadline).foregroundStyle(Palette.body)
            Spacer(minLength: Space.small)
            Text(entry.text).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
            Button { delete(entry) } label: {
                Image(systemName: "trash").font(.subheadline).foregroundStyle(Palette.label).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Delete entry", "Eintrag löschen"))
        }
    }

    private func delete(_ entry: Entry) {
        withAnimation(.snappy) { entry.ids.forEach { app.store.deleteMeasurement($0) } }
    }

    // MARK: Saving

    /// All numbers of the kind at once, so one tap on Undo takes back both values of a blood pressure.
    private func save() {
        guard kind.canSave(values) else { return }
        focus = nil
        let store = app.store, day = day
        let entries = zip(kind.fields, values).compactMap { field, value in value.map { MeasurementEntry(metric: field.metric, day: day, value: field.kept($0)) } }
        let undo = store.write(entries)
        store.save(.scores(from: day))
        app.store.tell(tr("\(kind.title) saved", "\(kind.title) gespeichert"), symbol: kind.symbol) {
            undo()
            store.save(.scores(from: day))
        }
        dismiss()
    }
}
