import SwiftUI
import BinisoftKit
import HeraCore

/// Which questions the journal asks, and in which order.
struct JournalSetupView: View {
    @Environment(AppModel.self) private var app

    @State private var search = ""
    @State private var showsIntimacy = false
    @State private var hasRead = false
    @State private var isSorting = false
    /// A question's page on top of the list.
    @State private var opened: AppPlace?

    var body: some View {
        list
            .searchable(text: $search, prompt: Text(tr("Search questions", "Fragen suchen")))
            .navigationTitle(tr("Questions", "Fragen"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(tr("New question", "Neue Frage"), systemImage: "plus") { writeNew() }
                }
            }
            .navigationDestination(item: $opened) { place in PlacePage(place: place) }
            .onAppear(perform: read)
    }

    private func open(_ factor: JournalFactor) { opened = .journalFactor(id: factor.id) }
    private func writeNew() { opened = .journalFactor(id: nil) }

    private var list: some View {
        List {
            if isSearching { results } else { everything }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .environment(\.editMode, .constant(isSorting && !isSearching ? EditMode.active : EditMode.inactive))
        #endif
        .settingsRoom()
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        .animation(.snappy, value: app.store.activeFactors.map(\.id))
    }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: Choices

    private var asked: [JournalFactor] { app.store.activeFactors }
    private var favourites: [JournalFactor] { asked.filter { app.store.factorChoices[$0.id]?.isFavourite ?? false } }

    /// Everything that can be asked. The check-in has its own card, and Hera fills in the automatic ones.
    private var choosable: [JournalFactor] {
        let checkIn = Set(JournalCatalog.checkIn.map(\.id))
        return app.store.factors.all.filter { !$0.isAutomatic && !checkIn.contains($0.id) && ($0.group != .intimacy || showsIntimacy) }
    }

    @ViewBuilder private var everything: some View {
        chosen
        library
        automatic
        intimacy
    }

    // MARK: Chosen

    @ViewBuilder private var chosen: some View {
        let asked = self.asked, favourites = self.favourites
        let others = Array(asked.dropFirst(favourites.count))
        if !favourites.isEmpty {
            Section(heading: tr("Asked first", "Zuerst gefragt")) {
                ForEach(favourites) { factor in chosenRow(factor, in: favourites, offset: 0) }
                    .onMove { source, target in app.store.moveFactors(asked, from: source, to: target) }
            }
            .listRowBackground(Palette.card)
        }
        Section {
            if asked.isEmpty {
                Text(tr("Nothing chosen yet. Switch on a few questions below.", "Noch nichts ausgewählt. Schalte unten ein paar Fragen ein."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
            }
            ForEach(others) { factor in chosenRow(factor, in: others, offset: favourites.count) }
                .onMove { source, target in
                    let shift = favourites.count
                    app.store.moveFactors(asked, from: IndexSet(source.map { $0 + shift }), to: target + shift)
                }
        } header: {
            HStack {
                SettingsHeader(tr("Your questions", "Deine Fragen"))
                Spacer()
                #if os(iOS)
                if asked.count > 1 {
                    Button(isSorting ? tr("Done", "Fertig") : tr("Sort", "Sortieren")) { withAnimation(.snappy) { isSorting.toggle() } }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Palette.accent)
                        .textCase(nil)
                }
                #endif
            }
        } footer: {
            SettingsFooter(advice(asked.count))
        }
        .listRowBackground(Palette.card)
    }

    private func advice(_ count: Int) -> String {
        if count > 10 {
            return tr("\(count) questions a day are a lot. Fewer than ten are easier to keep up, and patterns show sooner.",
                      "\(count) Fragen am Tag sind viel. Weniger als zehn hältst du leichter durch, und Muster zeigen sich früher.")
        }
        return tr("Only answers on at least ten days with and ten days without can be compared.",
                  "Vergleichen lässt sich nur, was an mindestens zehn Tagen mit und zehn Tagen ohne beantwortet ist.")
    }

    private func chosenRow(_ factor: JournalFactor, in rows: [JournalFactor], offset: Int) -> some View {
        let index = rows.firstIndex(of: factor) ?? 0
        return JournalSetupRow(factor: factor, isOn: true, isSorting: isSorting) { open(factor) }
            .contextMenu {
                if index > 0 {
                    Button(tr("Move up", "Nach oben"), systemImage: "arrow.up") { move(index + offset, to: index + offset - 1) }
                }
                if index < rows.count - 1 {
                    Button(tr("Move down", "Nach unten"), systemImage: "arrow.down") { move(index + offset, to: index + offset + 2) }
                }
                JournalRowMenu(factor: factor, opensPage: false)
            }
            .accessibilityAction(named: Text(tr("Move up", "Nach oben"))) { if index > 0 { move(index + offset, to: index + offset - 1) } }
            .accessibilityAction(named: Text(tr("Move down", "Nach unten"))) { if index < rows.count - 1 { move(index + offset, to: index + offset + 2) } }
    }

    /// `target` counts like `onMove`: the place in front of which the row lands.
    private func move(_ index: Int, to target: Int) {
        withAnimation(.snappy) { app.store.moveFactors(asked, from: IndexSet(integer: index), to: target) }
    }

    // MARK: Library

    private var library: some View {
        Section {
            ForEach(JournalGroup.allCases) { group in
                let factors = choosable.filter { $0.group == group }
                if !factors.isEmpty { JournalSetupGroup(group: group, factors: factors) { open($0) } }
            }
            Button { writeNew() } label: {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "plus")
                    Text(tr("Write your own question", "Eigene Frage schreiben")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } header: {
            SettingsHeader(tr("All questions", "Alle Fragen"))
        }
        .listRowBackground(Palette.card)
    }

    private var automatic: some View {
        Section {
            DisclosureGroup {
                ForEach(app.store.automaticFactors) { factor in
                    JournalSetupLink(factor: factor) { open(factor) }
                }
            } label: {
                JournalSetupGroupLabel(symbol: JournalSlot.automatic.symbol, tint: Palette.info, title: JournalSlot.automatic.title,
                                       detail: "\(app.store.automaticFactors.count)")
            }
        } footer: {
            SettingsFooter(tr("Hera fills these in from your data, without asking.", "Diese füllt Hera aus deinen Daten aus, ohne zu fragen."))
        }
        .listRowBackground(Palette.card)
    }

    private var intimacy: some View {
        Section {
            Toggle(isOn: Binding { showsIntimacy } set: { setIntimacy($0) }) {
                Label(tr("Show questions about intimacy", "Fragen zu Intimität zeigen"), systemImage: JournalGroup.intimacy.symbol)
                    .font(.subheadline)
                    .foregroundStyle(Palette.text)
            }
            .tint(Palette.accent)
        } footer: {
            SettingsFooter(tr("Hidden until you want them. Switching this off stops the questions; your answers stay.",
                              "Ausgeblendet, bis du sie möchtest. Beim Ausschalten enden die Fragen, deine Antworten bleiben."))
        }
        .listRowBackground(Palette.card)
    }

    // MARK: Search

    @ViewBuilder private var results: some View {
        let found = JournalCatalog.search(search, in: choosable), measured = JournalCatalog.search(search, in: app.store.automaticFactors)
        if !found.isEmpty {
            Section {
                ForEach(found) { factor in JournalSetupRow(factor: factor, isOn: app.store.isOn(factor)) { open(factor) } }
            }
            .listRowBackground(Palette.card)
        }
        if !measured.isEmpty {
            Section(heading: JournalSlot.automatic.title) {
                ForEach(measured) { factor in
                    JournalSetupLink(factor: factor) { open(factor) }
                }
            }
            .listRowBackground(Palette.card)
        }
        if found.isEmpty, measured.isEmpty {
            Section {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"),
                          message: tr("You can write your own question instead.", "Du kannst stattdessen eine eigene Frage schreiben."),
                          actionTitle: tr("Write your own question", "Eigene Frage schreiben")) { writeNew() }
            }
            .listRowBackground(Palette.card)
        }
    }

    // MARK: Intimacy

    private static let intimacyKey = "journal.showsIntimacy"

    private func read() {
        guard !hasRead else { return }
        hasRead = true
        let known: Bool? = app.store.setting(Self.intimacyKey)
        showsIntimacy = known ?? asked.contains { $0.group == .intimacy }
    }

    private func setIntimacy(_ isOn: Bool) {
        withAnimation(.snappy) { showsIntimacy = isOn }
        app.store.setSetting(Self.intimacyKey, isOn)
        app.store.save(.display)
        guard !isOn else { return }
        for factor in asked where factor.group == .intimacy { app.store.setOn(false, factor: factor) }
    }
}
