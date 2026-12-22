import SwiftUI
import BinisoftKit
import HeraCore

/// All lab values: how many are in range, the reports, what is missing for Biological Age, and every marker to search and filter.
struct BiomarkersView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        BiomarkersPage(overview: app.labOverview())
            .navigationTitle(tr("Lab values", "Laborwerte"))
    }
}

/// What the "+" menu opens on this page.
enum LabSheet: Identifiable {
    case entry(markerID: String?)

    var id: String {
        switch self {
        case .entry(let id): "entry-" + (id ?? "")
        }
    }
}

private struct BiomarkersPage: View {
    let overview: LabOverview

    @Environment(AppModel.self) private var app
    @AppStorage("labs.alphabetical") private var isAlphabetical = false
    @State private var filter = LabFilter.measured
    @State private var search = ""
    @State private var sheet: LabSheet?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.medium) {
                    if isSearching { results } else { page(proxy) }
                }
                .padding(.horizontal, Space.large)
                .padding(.bottom, Space.section)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .modifier(DemoScroll())
            .background(Palette.background.ignoresSafeArea())
            .overlay(alignment: .trailing) {
                if showsIndex {
                    LabIndexBar(letters: sections.map(\.title)) { letter in proxy.scrollTo("letter-" + letter, anchor: .top) }
                }
            }
        }
        .modifier(LabSearch(text: $search))
        .toolbar { toolbar }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .entry(let id): LabEntrySheet(markerID: id).environment(app).tint(Palette.accent)
            }
        }
    }

    // MARK: Choosing

    private var favourites: Set<String> { app.store.labFavourites }
    private var filters: [LabFilter] { overview.filters(favourites: favourites) }
    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    /// A chip can disappear, for example after the last value outside the range is back inside.
    private var current: LabFilter { filters.contains(filter) ? filter : filters.first ?? .all }

    private var sections: [LabListSection] {
        let items = overview.items(current, favourites: favourites)
        return isAlphabetical ? overview.byLetter(items) : overview.byTopic(items)
    }

    private var showsIndex: Bool { isAlphabetical && !isSearching && sections.count > 6 }

    private var banners: [RedFlagBanner] {
        overview.history.banners(today: overview.today) { day in app.trainedHard(before: day) }
    }

    private func show(_ filter: LabFilter, _ proxy: ScrollViewProxy) {
        withAnimation(.snappy) {
            self.filter = filter
            proxy.scrollTo("list", anchor: .top)
        }
    }

    // MARK: Parts

    @ViewBuilder private func page(_ proxy: ScrollViewProxy) -> some View {
        ForEach(banners, id: \.markerId) { banner in
            LabBannerCard(banner: banner, marker: overview.history.engine.library[banner.markerId], region: app.labRegion) {
                app.open(.biomarker(banner.markerId))
            }
        }
        if overview.hasResults {
            LabSummaryCard(overview: overview) { show(.outside, proxy) }
            BuddyNote(screen: .labs)
            LabReportsCard(history: overview.history)
        } else {
            LabWelcomeCard()
        }
        LabSuggestionsCard(overview: overview)
        list(proxy)
        if !overview.history.unknownTests.isEmpty, current == .measured || current == .all {
            LabUnknownCard(points: overview.history.unknownTests)
        }
        LabFooter(isMirror: app.health.isMirror, showsGuide: true)
    }

    @ViewBuilder private func list(_ proxy: ScrollViewProxy) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) { listTitle; order }
            VStack(alignment: .leading, spacing: Space.small) { listTitle; order }
        }
        .padding(.top, Space.large)
        .id("list")
        ChipRow(items: filters, selection: Binding { current } set: { filter = $0 }, title: { $0.title }, symbol: { $0.symbol })
            .padding(.horizontal, -Space.large)
        if sections.isEmpty {
            HeraCard {
                EmptyHint(symbol: "line.3.horizontal.decrease.circle", title: tr("Nothing here", "Hier ist nichts"),
                          message: tr("No value matches this choice.", "Kein Wert passt zu dieser Auswahl."),
                          actionTitle: tr("Show all", "Alle zeigen")) { show(.all, proxy) }
            }
        }
        ForEach(sections) { section in
            VStack(alignment: .leading, spacing: Space.small) {
                LabSectionHeader(section: section)
                LabRows(items: section.items, favourites: favourites)
            }
            .padding(.top, 6)
            .padding(.trailing, showsIndex ? 14 : 0)
            .id(section.id)
        }
    }

    private var listTitle: some View { SectionTitle(tr("All values", "Alle Werte")) }

    private var order: some View {
        Picker(tr("Order", "Reihenfolge"), selection: $isAlphabetical.animation(.snappy)) {
            Text(tr("Topics", "Themen")).tag(false)
            Text(verbatim: "A–Z").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 180)
    }

    @ViewBuilder private var results: some View {
        let found = overview.search(search)
        if found.isEmpty {
            HeraCard {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"),
                          message: tr("Try the German or the English name, or a short form like LDL.",
                                      "Versuch den deutschen oder den englischen Namen, oder ein Kürzel wie LDL."))
            }
        } else {
            LabRows(items: Array(found.prefix(40)), favourites: favourites)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(tr("Read a report", "Befund einlesen"), systemImage: "doc.text.viewfinder") { app.open(.labScan) }
                Button(tr("Enter a value", "Wert eintragen"), systemImage: "square.and.pencil") { sheet = .entry(markerID: nil) }
                Button(tr("Import CSV", "CSV importieren"), systemImage: "tablecells") { app.open(.importData(.choose)) }
                if overview.hasResults {
                    Divider()
                    ShareLink(item: LabExport(reports: overview.history.reports, library: overview.history.engine.library),
                              preview: SharePreview(tr("Lab values", "Laborwerte"))) {
                        Label(tr("Export as CSV", "Als CSV exportieren"), systemImage: "square.and.arrow.up")
                    }
                }
            } label: {
                Label(tr("Add", "Hinzufügen"), systemImage: "doc.badge.plus")
            }
        }
    }
}

/// Always visible on the iPhone: with more than 150 markers, searching is the fastest way.
private struct LabSearch: ViewModifier {
    @Binding var text: String

    func body(content: Content) -> some View {
        let prompt = tr("LDL, ferritin, vitamin D", "LDL, Ferritin, Vitamin D")
        #if os(iOS)
        content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
        content.searchable(text: $text, prompt: prompt)
        #endif
    }
}

private struct LabSectionHeader: View {
    let section: LabListSection

    var body: some View {
        HStack(spacing: 6) {
            if let symbol = section.symbol { Image(systemName: symbol).foregroundStyle(Palette.accent).accessibilityHidden(true) }
            Text(section.title).foregroundStyle(Palette.body)
            Text(verbatim: "\(section.items.count)").foregroundStyle(Palette.label).monospacedDigit().accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The letters at the edge. Tap one, or slide along them.
struct LabIndexBar: View {
    let letters: [String]
    let choose: (String) -> Void
    @State private var active: String?
    @State private var height: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            ForEach(letters, id: \.self) { letter in
                Text(verbatim: letter)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(letter == active ? Palette.text : Palette.accent)
                    .frame(width: 26)
                    .frame(maxHeight: 17)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = max(1, $0) }
        .gesture(DragGesture(minimumDistance: 0).onChanged { move(to: $0.location.y) }.onEnded { _ in active = nil })
        .sensoryFeedback(.selection, trigger: active)
        .padding(.vertical, Space.medium)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Letters", "Buchstaben"))
        .accessibilityValue(active ?? letters.first ?? "")
        .accessibilityAdjustableAction { direction in
            let index = letters.firstIndex(of: active ?? "") ?? 0
            let next = direction == .increment ? index + 1 : index - 1
            guard letters.indices.contains(next) else { return }
            active = letters[next]
            choose(letters[next])
        }
    }

    private func move(to y: CGFloat) {
        guard !letters.isEmpty else { return }
        let index = min(letters.count - 1, max(0, Int(y / height * CGFloat(letters.count))))
        guard letters[index] != active else { return }
        active = letters[index]
        choose(letters[index])
    }
}
