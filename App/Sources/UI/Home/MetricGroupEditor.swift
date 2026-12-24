import SwiftUI
import BinisoftKit
import HeraCore

/// A collection of metrics with its own name and symbol. nil makes a new one.
struct MetricGroupEditor: View {
    let id: UUID?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OwnGroup(title: "", isOnHome: true)
    @State private var isLoaded = false
    @State private var isPicking = false
    @FocusState private var isNaming: Bool

    static let symbols = [
        "square.grid.2x2.fill", "heart.fill", "bolt.fill", "moon.fill", "sun.max.fill", "figure.run", "dumbbell.fill", "bicycle", "figure.walk",
        "bed.double.fill", "brain.head.profile", "lungs.fill", "drop.fill", "fork.knife", "cup.and.saucer.fill", "leaf.fill", "scalemass.fill",
        "stethoscope", "pills.fill", "thermometer.medium", "timer", "target", "star.fill", "flag.fill",
    ]

    private var isNew: Bool { known == nil }
    private var known: OwnGroup? { id.flatMap { id in app.store.layout.groups.first { $0.id == id } } }
    private var name: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !name.isEmpty && !draft.metrics.isEmpty }

    var body: some View {
        List {
            naming
            symbol
            metrics
            if !isNew { removal }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        #if os(iOS)
        .contentMargins(.horizontal, Space.page, for: .scrollContent)
        .headerProminence(.increased)
        .environment(\.editMode, .constant(.active))
        #endif
        .navigationTitle(isNew ? tr("New group", "Neue Gruppe") : tr("Edit group", "Gruppe bearbeiten"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Save", "Sichern")) { save() }.disabled(!canSave)
            }
        }
        .navigationDestination(isPresented: $isPicking) {
            MetricPicker(title: tr("Choose metrics", "Messwerte wählen"), selection: $draft.metrics)
        }
        .onAppear(perform: load)
    }

    private var naming: some View {
        Section {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: draft.symbol, tint: Palette.label, size: 40)
                TextField(tr("Name", "Name"), text: $draft.title, prompt: Text(tr("For example: Morning", "Zum Beispiel: Morgen")).foregroundStyle(Palette.axis))
                    .labelsHidden()
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.text)
                    .focused($isNaming)
                    .submitLabel(.done)
            }
            Toggle(isOn: $draft.isOnHome) { SettingsTitle(tr("Show on Home", "Auf der Startseite zeigen")) }.tint(Palette.accent)
        }
        .listRowBackground(Palette.card)
    }

    private var symbol: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: Space.small)], spacing: Space.small) {
                ForEach(Self.symbols, id: \.self) { name in symbolButton(name) }
            }
            .padding(.vertical, 4)
        } header: {
            SettingsHeader(tr("Symbol", "Symbol"))
        }
        .listRowBackground(Palette.card)
    }

    private func symbolButton(_ name: String) -> some View {
        let isChosen = draft.symbol == name
        return Button { withAnimation(.snappy) { draft.symbol = name } } label: {
            Image(systemName: name)
                .font(.body.weight(.semibold))
                .foregroundStyle(isChosen ? Palette.onAccent : Palette.body)
                .frame(width: 44, height: 44)
                .background(isChosen ? Palette.accent : Palette.raisedInRow, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(tr("Symbol \(number(of: name))", "Symbol \(number(of: name))"))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func number(of name: String) -> Int { (Self.symbols.firstIndex(of: name) ?? 0) + 1 }

    private var metrics: some View {
        Section {
            ForEach(draft.metrics, id: \.self) { metric in
                HStack(spacing: Space.medium) {
                    BadgeLabel(title: metric.title, symbol: metric.symbol, tint: metric.tint)
                    Spacer(minLength: Space.small)
                    RemoveButton(title: tr("Remove \(metric.title)", "\(metric.title) entfernen")) { draft.metrics.removeAll { $0 == metric } }
                }
            }
            .onMove { source, target in draft.metrics.move(fromOffsets: source, toOffset: target) }
            AddRow(title: tr("Choose metrics", "Messwerte wählen")) {
                isNaming = false
                isPicking = true
            }
        } header: {
            SettingsHeader(tr("Metrics", "Messwerte"))
        } footer: {
            if draft.metrics.isEmpty { SettingsFooter(tr("A group needs a name and at least one metric.", "Eine Gruppe braucht einen Namen und mindestens einen Messwert.")) }
        }
        .listRowBackground(Palette.card)
    }

    private var removal: some View {
        Section {
            Button(tr("Delete group", "Gruppe löschen"), role: .destructive) { remove() }
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.danger)
        } footer: {
            SettingsFooter(tr("The metrics themselves stay.", "Die Messwerte selbst bleiben erhalten."))
        }
        .listRowBackground(Palette.card)
    }

    // MARK: Changes

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        if let known { draft = known } else { isNaming = true }
    }

    private func save() {
        guard canSave else { return }
        var group = draft
        group.title = name
        app.store.updateLayout { layout in
            if let index = layout.groups.firstIndex(where: { $0.id == group.id }) { layout.groups[index] = group } else { layout.groups.append(group) }
        }
        app.store.tell(tr("Group saved", "Gruppe gesichert"), symbol: group.symbol)
        dismiss()
    }

    private func remove() {
        guard let known else { return }
        let store = app.store, index = store.layout.groups.firstIndex { $0.id == known.id } ?? 0
        store.updateLayout { layout in layout.groups.removeAll { $0.id == known.id } }
        app.store.tell(tr("“\(known.title)” deleted", "„\(known.title)“ gelöscht"), symbol: "trash") {
            store.updateLayout { layout in layout.groups.insert(known, at: min(index, layout.groups.count)) }
        }
        dismiss()
    }
}

/// Every metric with a tick, in groups, with search. What has data comes first.
struct MetricPicker: View {
    let title: String
    @Binding var selection: [MetricID]

    @Environment(AppModel.self) private var app
    @State private var search = ""

    var body: some View {
        List {
            ForEach(MetricGroup.allCases, id: \.self) { group in
                let found = metrics(in: group)
                if !found.isEmpty {
                    Section(heading: group.title) {
                        ForEach(found, id: \.self) { metric in row(metric) }
                    }
                    .listRowBackground(Palette.card)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .overlay { if isWithoutResult { nothing } }
        #if os(iOS)
        .contentMargins(.horizontal, Space.page, for: .scrollContent)
        .headerProminence(.increased)
        #endif
        .searchable(text: $search, prompt: Text(tr("Search metrics", "Messwerte suchen")))
        .navigationTitle(title)
        .inlineNavigationTitle()
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var isWithoutResult: Bool { MetricGroup.allCases.allSatisfy { metrics(in: $0).isEmpty } }

    private var nothing: some View {
        EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"), message: tr("Try a shorter word.", "Probier ein kürzeres Wort."))
            .padding(Space.section)
    }

    private func metrics(in group: MetricGroup) -> [MetricID] {
        let all = MetricCatalog.metrics(in: group).filter { $0.matches(search) && $0.isOffered(hasData: !app.health[$0].isEmpty) }
        return all.filter { !app.health[$0].isEmpty } + all.filter { app.health[$0].isEmpty }
    }

    private func row(_ metric: MetricID) -> some View {
        let isChosen = selection.contains(metric), hasData = !app.health[metric].isEmpty
        return Button {
            withAnimation(.snappy) { selection = isChosen ? selection.filter { $0 != metric } : selection + [metric] }
        } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: metric.symbol, tint: hasData ? metric.tint : Palette.label)
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric.title).foregroundStyle(Palette.text)
                    if !hasData { Text(tr("No data yet", "Noch keine Daten")).font(.footnote).foregroundStyle(Palette.label) }
                }
                Spacer(minLength: Space.small)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isChosen ? Palette.accent : Palette.label)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension MetricID {
    /// Finds "schlaf", "Schläf" and "hrv" whatever way they are typed. An empty search finds everything.
    func matches(_ search: String) -> Bool {
        let words = search.split(separator: " ")
        guard !words.isEmpty else { return true }
        let text = "\(title) \(info.group.title)"
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
