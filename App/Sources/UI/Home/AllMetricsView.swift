import SwiftUI
import BinisoftKit
import HeraCore

/// Every number Hera knows, with search and a filter. Own groups and favourites first, then the scores, then the rest.
struct AllMetricsView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var showsMissing = false

    private enum Filter: Hashable {
        case all
        case group(MetricGroup)

        var title: String {
            switch self {
            case .all: tr("All", "Alle")
            case .group(let group): group == .scores ? AllMetricsView.main : group.title
            }
        }

        static let choices: [Filter] = [.all] + MetricGroup.allCases.map(Filter.group)
    }

    private static var main: String { tr("Main", "Wichtigste") }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            // Lazy, because every row reads four weeks of values.
            LazyVStack(alignment: .leading, spacing: Space.section) {
                ChipRow(items: Filter.choices, selection: $filter, title: { $0.title })
                    // To the edges of the screen; its own margin and this one together are the margin of the page.
                    .contentMargins(.horizontal, Space.page - Space.large, for: .scrollContent)
                    .padding(.horizontal, -Space.page)
                    // The chips are taller to the finger than to the eye, so the gap below them looked twice as large.
                    .padding(.bottom, -Space.medium)
                if app.health.isPreparing { MetricPlaceholder() } else { content }
            }
            .padding(.horizontal, Space.page)
            .padding(.bottom, Space.section)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .modifier(DemoScroll())
        .background(Palette.background.ignoresSafeArea())
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $search, prompt: Text(tr("Search metrics", "Messwerte suchen")))
        .refreshable { await app.pulledToRefresh() }
        .navigationTitle(tr("All metrics", "Alle Messwerte"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("New group", "Neue Gruppe"), systemImage: "rectangle.stack.badge.plus") { app.open(.metricGroup(nil)) }
            }
        }
        .workSign()
    }

    @ViewBuilder private var content: some View {
        if filter == .all, !isSearching { personal }
        ForEach(MetricGroup.allCases, id: \.self) { group in
            if isShown(group) { MetricSection(title: title(group), metrics: metrics(in: group).filter(hasData)) }
        }
        if missing.isEmpty == false { withoutData }
        if isEmpty { nothing }
    }

    // MARK: Own groups and favourites

    @ViewBuilder private var personal: some View {
        ForEach(app.store.layout.groups.filter { !$0.metrics.isEmpty }) { group in
            MetricSection(title: group.title, metrics: group.metrics, actionTitle: tr("Edit", "Bearbeiten")) { app.open(.metricGroup(group.id)) }
        }
        if !app.store.layout.favourites.isEmpty {
            MetricSection(title: tr("Favourites", "Favoriten"), metrics: app.store.layout.favourites, actionTitle: tr("Edit", "Bearbeiten")) { app.open(.arrangeHome) }
        }
    }

    // MARK: Groups

    private func title(_ group: MetricGroup) -> String { group == .scores ? Self.main : group.title }

    private func isShown(_ group: MetricGroup) -> Bool {
        switch filter {
        case .all: true
        case .group(let chosen): chosen == group
        }
    }

    /// The scores are the main numbers; Biological Age stands with the body.
    private func metrics(in group: MetricGroup) -> [MetricID] {
        let all: [MetricID] = switch group {
        case .scores: [.healthScore] + ScoreKind.allCases.map(\.metric) + HealthPillar.allCases.map(\.metric)
        case .body: [.biologicalAge] + MetricCatalog.metrics(in: .body)
        default: MetricCatalog.metrics(in: group)
        }
        return all.filter { $0.matches(search) && $0.isOffered(hasData: hasData($0)) }
    }

    private func hasData(_ metric: MetricID) -> Bool { !app.health[metric].isEmpty }

    private var missing: [MetricID] {
        MetricGroup.allCases.filter(isShown).flatMap { metrics(in: $0) }.filter { !hasData($0) }
    }

    private var isEmpty: Bool {
        missing.isEmpty && MetricGroup.allCases.filter(isShown).allSatisfy { metrics(in: $0).isEmpty }
    }

    private var withoutData: some View {
        let list = missing, isOpen = showsMissing || isSearching
        return VStack(alignment: .leading, spacing: Space.medium) {
            Button { withAnimation(.snappy) { showsMissing.toggle() } } label: {
                HStack(spacing: Space.small) {
                    Text(tr("Without data (\(list.count))", "Ohne Daten (\(list.count))")).font(.title3.weight(.semibold)).foregroundStyle(Palette.label)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? tr("Hides them", "Blendet sie aus") : tr("Shows them", "Zeigt sie"))
            if isOpen {
                Text(tr("They fill up as soon as Apple Health or another app has values for them.", "Sie füllen sich, sobald Apple Health oder eine andere App Werte dafür hat."))
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
                HeraCard(padding: 0) { MetricRows(metrics: list) }
            }
        }
    }

    private var nothing: some View {
        EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"),
                  message: tr("Try a shorter word, or ask Hera about it.", "Probier ein kürzeres Wort oder frag Hera danach."), actionTitle: tr("Ask Hera", "Frag Hera")) {
            app.open(.buddy(question: search))
        }
    }
}

/// A heading and its metrics in one card. Nothing at all without metrics.
private struct MetricSection: View {
    let title: String
    let metrics: [MetricID]
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        if !metrics.isEmpty {
            HomeSection(title: title, actionTitle: actionTitle, action: action) {
                HeraCard(padding: 0) { MetricRows(metrics: metrics) }
            }
        }
    }
}

private struct MetricRows: View {
    let metrics: [MetricID]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(metrics, id: \.self) { metric in
                if metric != metrics.first { Hairline().padding(.leading, 60) }
                MetricRow(metric: metric).padding(.horizontal, Space.large)
            }
        }
        .padding(.vertical, 4)
    }
}
