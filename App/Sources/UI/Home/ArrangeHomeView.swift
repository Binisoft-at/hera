import SwiftUI
import BinisoftKit
import HeraCore

/// Which cards Home shows and in which order, the favourites and the own groups. Everything counts at once.
struct ArrangeHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var step: Step?

    private enum Step: Hashable {
        case favourites
        case group(UUID?)
    }

    private var layout: HomeLayout { app.store.layout }

    var body: some View {
        List {
            rings
            cards
            favourites
            groups
            reset
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background.ignoresSafeArea())
        #if os(iOS)
        .contentMargins(.horizontal, Space.page, for: .scrollContent)
        .headerProminence(.increased)
        // Shows the handles for moving all the time.
        .environment(\.editMode, .constant(.active))
        #endif
        .navigationTitle(tr("Arrange Home", "Start anordnen"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Fertig")) { dismiss() } }
        }
        .navigationDestination(item: $step) { step in
            switch step {
            case .favourites: MetricPicker(title: tr("Choose favourites", "Favoriten wählen"), selection: chosenFavourites)
            case .group(let id): MetricGroupEditor(id: id)
            }
        }
    }

    // MARK: Cards

    private var rings: some View {
        Section {
            BadgeLabel(title: tr("Strain, Recovery, Sleep", "Belastung, Erholung, Schlaf"), symbol: "circle.circle.fill")
            cardRow(.insight).disabled(!app.buddy.presence.speaksUnasked)
            if app.buddy.isBriefingAway, !layout.hidden.contains(.insight) {
                Button(tr("Show it again today", "Heute wieder zeigen")) { app.buddy.bringBriefingBack() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Palette.accent)
            }
        } header: {
            SettingsHeader(tr("Always on top", "Immer ganz oben"))
        } footer: {
            if !app.buddy.presence.speaksUnasked {
                SettingsFooter(tr("Hera's card is off, because you set her to “Quiet” in the buddy settings.", "Heras Karte ist aus, weil du Hera in den Buddy-Einstellungen auf „Ruhig“ gestellt hast."))
            }
        }
        .listRowBackground(Palette.card)
    }

    private var movable: [HomeCard] { layout.cards.filter { $0 != .insight } }

    private var cards: some View {
        Section {
            ForEach(movable) { card in cardRow(card) }
                .onMove { source, target in
                    var next = movable
                    next.move(fromOffsets: source, toOffset: target)
                    app.store.updateLayout { layout in layout.cards = [.insight] + next }
                }
        } header: {
            SettingsHeader(tr("Cards", "Karten"))
        } footer: {
            SettingsFooter(tr("Drag to change the order. Switch off what you don't need every day.", "Zieh sie in deine Reihenfolge. Schalte aus, was du nicht jeden Tag brauchst."))
        }
        .listRowBackground(Palette.card)
    }

    private func cardRow(_ card: HomeCard) -> some View {
        Toggle(isOn: isShown(card)) {
            BadgeLabel(title: card.title, symbol: card.symbol)
        }
        .tint(Palette.accent)
    }

    private func isShown(_ card: HomeCard) -> Binding<Bool> {
        Binding { !layout.hidden.contains(card) } set: { isOn in
            app.store.updateLayout { layout in layout.hidden = isOn ? layout.hidden.subtracting([card]) : layout.hidden.union([card]) }
        }
    }

    // MARK: Favourites

    private var favourites: some View {
        Section {
            ForEach(layout.favourites, id: \.self) { metric in
                HStack(spacing: Space.medium) {
                    BadgeLabel(title: metric.title, symbol: metric.symbol, tint: metric.tint)
                    Spacer(minLength: Space.small)
                    RemoveButton(title: tr("Remove \(metric.title)", "\(metric.title) entfernen")) { app.store.toggleFavourite(metric) }
                }
            }
            .onMove { source, target in
                app.store.updateLayout { layout in layout.favourites.move(fromOffsets: source, toOffset: target) }
            }
            AddRow(title: tr("Add favourites", "Favoriten hinzufügen")) { step = .favourites }
        } header: {
            SettingsHeader(tr("Favourites", "Favoriten"))
        }
        .listRowBackground(Palette.card)
    }

    private var chosenFavourites: Binding<[MetricID]> {
        Binding { app.store.layout.favourites } set: { new in app.store.updateLayout { layout in layout.favourites = new } }
    }

    // MARK: Own groups

    private var groups: some View {
        Section {
            ForEach(layout.groups) { group in
                HStack(spacing: Space.medium) {
                    Button { step = .group(group.id) } label: {
                        HStack(spacing: Space.medium) {
                            SymbolBadge(symbol: group.symbol)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.title).foregroundStyle(Palette.text)
                                Text(count(group)).font(.footnote).foregroundStyle(Palette.label)
                            }
                            Spacer(minLength: Space.small)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    Toggle(isOn: isOnHome(group.id)) { SettingsTitle(tr("Show \(group.title) on Home", "\(group.title) auf der Startseite zeigen")) }.labelsHidden().tint(Palette.accent)
                }
            }
            .onMove { source, target in
                app.store.updateLayout { layout in layout.groups.move(fromOffsets: source, toOffset: target) }
            }
            AddRow(title: tr("New group", "Neue Gruppe")) { step = .group(nil) }
        } header: {
            SettingsHeader(tr("Your groups", "Deine Gruppen"))
        } footer: {
            SettingsFooter(tr("Tap a group to change it.", "Tippe auf eine Gruppe, um sie zu ändern."))
        }
        .listRowBackground(Palette.card)
    }

    private func count(_ group: OwnGroup) -> String {
        group.metrics.count == 1 ? tr("1 metric", "1 Messwert") : tr("\(group.metrics.count) metrics", "\(group.metrics.count) Messwerte")
    }

    private func isOnHome(_ id: UUID) -> Binding<Bool> {
        Binding { app.store.layout.groups.first { $0.id == id }?.isOnHome ?? false } set: { isOn in
            app.store.updateLayout { layout in
                guard let index = layout.groups.firstIndex(where: { $0.id == id }) else { return }
                layout.groups[index].isOnHome = isOn
            }
        }
    }

    // MARK: Back to the start

    private var reset: some View {
        Section {
            Button(tr("Restore the original order", "Reihenfolge zurücksetzen")) {
                let before = layout, store = app.store
                store.updateLayout { layout in
                    layout.cards = HomeCard.allCases
                    layout.hidden = []
                }
                app.store.tell(tr("Home is back to its original order", "Die Startseite ist wieder wie am Anfang"), symbol: "arrow.uturn.backward") {
                    store.updateLayout { layout in
                        layout.cards = before.cards
                        layout.hidden = before.hidden
                    }
                }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Palette.accent)
            .disabled(layout.cards == HomeCard.allCases && layout.hidden.isEmpty)
        }
        .listRowBackground(Palette.card)
    }
}

/// Badge and title of a list row. A system label would indent the badge differently from rows that have more in them.
struct BadgeLabel: View {
    let title: String
    let symbol: String
    var tint: Color = Palette.label

    var body: some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint)
            Text(title).foregroundStyle(Palette.text)
        }
    }
}

/// A round minus at the end of a row.
struct RemoveButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Image(systemName: "minus.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Palette.label)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        // Easy to hit, and the row stays as high as one with a switch.
        .padding(.vertical, -6)
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
    }
}

/// The last row of a list that can grow.
struct AddRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "plus")
                Text(title).fontWeight(.medium).foregroundStyle(Palette.accent)
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
    }
}
