import SwiftUI
import HeraCore

/// Everything about one lab value: the number, how it moved, what it means and what can change it.
struct BiomarkerDetailView: View {
    let id: String
    /// Opened from Biology: the chips lead through the values that belong together there.
    var chips: BioChips?

    @Environment(AppModel.self) private var app
    /// The chips at the top change the value in place, without another page on the stack.
    @State private var chosen: String?

    var body: some View {
        let history = app.store.labHistory
        let marker = history.engine.library[chosen ?? id].flatMap { history.engine.library[$0.cardId] }
        if let marker {
            if let metric = marker.healthMetric, history.latest(marker.id) == nil {
                MetricDetailView(metric: metric, chips: chips)
            } else {
                BiomarkerPage(marker: marker, history: history, chips: chips) { chosen = $0 }
            }
        } else {
            HeraPage {
                chips
                HeraCard {
                    EmptyHint(symbol: "testtube.2", title: tr("Hera doesn't know this value", "Diesen Wert kennt Hera nicht"),
                              message: tr("Search the list for another name.", "Such in der Liste nach einem anderen Namen."),
                              actionTitle: tr("Open the list", "Liste öffnen"), action: { app.open(.biomarkers) }, hera: .uncertain)
                }
            }
            .navigationTitle(tr("Lab value", "Laborwert"))
        }
    }
}

private struct BiomarkerPage: View {
    let marker: Biomarker
    let history: LabHistory
    let chips: BioChips?
    let choose: (String) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var window = LabWindow.all
    @State private var end = DayKey(Date())
    @State private var isAdding = false
    @State private var edited: LabEditTarget?

    private var points: [LabPoint] { history.points(for: marker.id) }
    private var unit: LabUnit { app.store.labUnit(marker) }
    private var today: DayKey { DayKey(Date()) }

    var body: some View {
        ScrollViewReader { proxy in
            page.toolbar { actions(proxy) }
        }
        .respectsReduceMotion()
        .navigationTitle(marker.name)
        .sheet(isPresented: $isAdding) { LabEntrySheet(markerID: marker.id).environment(app).tint(Palette.accent) }
        .sheet(item: $edited) { target in LabEditSheet(target: target).environment(app).tint(Palette.accent) }
        .onChange(of: marker.id) {
            window = .all
            end = today
        }
    }

    private var page: some View {
        HeraPage {
            if let chips { chips } else { siblings }
            if let banner = history.banner(for: marker.id, today: today, trainedHard: { day in app.trainedHard(before: day) }) {
                // Named only when it is about another value of this page, such as corrected calcium.
                LabBannerCard(banner: banner, marker: banner.markerId == marker.id ? nil : history.engine.library[banner.markerId], region: app.labRegion)
            }
            if let latest = points.last {
                valueCard(latest)
                LabNotesCard(notes: history.notes(for: latest))
                if let change = history.change(marker.id) { LabTrendCard(change: change, marker: marker, unit: unit) }
            } else {
                BiomarkerEmptyCard(marker: marker) { isAdding = true }
            }
            BiomarkerAboutCard(marker: marker)
            BiomarkerTipsCard(marker: marker)
            BiomarkerInfluenceCard(marker: marker, library: history.engine.library)
            BiomarkerRangeCard(marker: marker, latest: points.last, engine: history.engine, unit: unit)
            MetricSources(sources: marker.sources)
            BiomarkerRelatedCard(marker: marker, history: history)
            BiomarkerTestsCard(marker: marker, points: points, unit: unit, add: { isAdding = true }, edit: { edited = $0 })
                .id(Self.tests)
            LabFooter(isMirror: app.health.isMirror)
        }
    }

    // MARK: Head

    /// Measured values of the same topic, to go from one to the next.
    @ViewBuilder private var siblings: some View {
        let measured = history.markers.filter { $0.category == marker.category || $0.id == marker.id }
        if measured.count > 1 {
            ChipRow(items: measured.map(\.id), selection: Binding { marker.id } set: { choose($0) },
                    title: { history.engine.library[$0]?.name ?? $0 }, symbol: { symbol(of: $0) })
                .toScreenEdge()
        }
    }

    private func symbol(of id: String) -> String? {
        history.latest(id)?.status?.tone == .outside ? history.latest(id)?.status?.symbol : nil
    }

    private func valueCard(_ latest: LabPoint) -> some View {
        let chart = LabChart(marker, points: points, engine: history.engine, unit: unit, window: window, end: end)
        return HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                BiomarkerHead(marker: marker, latest: latest, unit: unit, today: today)
                if latest.result.canonical != nil {
                    BiomarkerChart(chart: chart, marker: marker, unit: unit, newest: points.last?.id)
                    if hasLongHistory { windowControl(chart) }
                    LabBandBar(latest: latest, marker: marker, unit: unit)
                }
                Text(caption(latest)).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func caption(_ latest: LabPoint) -> String {
        latest.status?.source == .report
            ? tr("Ranges are from your report.", "Die Bereiche stammen aus deinem Befund.")
            : tr("Your report has no range. Grey is typical for adults and not verified.", "Dein Befund nennt keinen Bereich. Grau ist typisch für Erwachsene und nicht geprüft.")
    }

    // MARK: Window

    private var hasLongHistory: Bool {
        guard let first = points.first, let last = points.last else { return false }
        return last.day - first.day > 330
    }

    private func windowControl(_ chart: LabChart) -> some View {
        VStack(spacing: Space.small) {
            Picker(tr("Time", "Zeitraum"), selection: $window.animation(.snappy)) {
                ForEach(LabWindow.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let days = window.days {
                HStack {
                    step("chevron.left", tr("Earlier", "Früher"), by: -days, isEnabled: points.contains { $0.day < chart.from })
                    Spacer(minLength: 0)
                    Text(verbatim: "\(HeraFormat.month(chart.from.month)) \(chart.from.year) – \(HeraFormat.month(chart.to.month)) \(chart.to.year)")
                        .font(.footnote).foregroundStyle(Palette.label).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    step("chevron.right", tr("Later", "Später"), by: days, isEnabled: end < today)
                }
            }
        }
    }

    private func step(_ symbol: String, _ title: String, by days: Int, isEnabled: Bool) -> some View {
        Button { withAnimation(.snappy) { end = min(today, end + days) } } label: {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? Palette.accent : Palette.track)
        .disabled(!isEnabled)
        .accessibilityLabel(title)
    }

    // MARK: Toolbar

    private static let tests = "tests"
    private var isFavourite: Bool { app.store.labFavourites.contains(marker.id) }

    @ToolbarContentBuilder private func actions(_ proxy: ScrollViewProxy) -> some ToolbarContent {
        // With one or two tests the chart already shows them all.
        if points.count > 2 {
            ToolbarItem(placement: .primaryAction) {
                Button { withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(Self.tests, anchor: .top) } } label: {
                    Label(tr("All measurements", "Alle Messungen"), systemImage: "list.bullet")
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button { app.store.toggleLabFavourite(marker.id) } label: {
                Label(isFavourite ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Add to favourites", "Zu Favoriten"),
                      systemImage: isFavourite ? "star.fill" : "star")
            }
            .sensoryFeedback(.selection, trigger: isFavourite)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(tr("Enter a value", "Wert eintragen"), systemImage: "square.and.pencil") { isAdding = true }
                Button(tr("Read a report", "Befund einlesen"), systemImage: "doc.text.viewfinder") { app.open(.labScan) }
                Button(tr("Ask Hera about it", "Hera dazu fragen"), systemImage: "bubble.left.and.text.bubble.right") { app.open(.buddy(question: marker.question)) }
            } label: {
                Label(tr("More", "Mehr"), systemImage: "ellipsis")
            }
            .toolbarMenu()
        }
    }
}

/// The large number with its unit, the day, and one word about the range.
private struct BiomarkerHead: View {
    let marker: Biomarker
    let latest: LabPoint
    let unit: LabUnit
    let today: DayKey

    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 50

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) {
                    number
                    Spacer(minLength: Space.medium)
                    words(.trailing).padding(.top, Space.medium)
                }
                VStack(alignment: .leading, spacing: Space.small) { number; words(.leading) }
            }
            if let status = latest.status, status.source == .report || status.source == .general {
                Text(status.sentence(marker, in: unit)).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var number: some View {
        let headline = latest.headline(marker, in: unit)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(headline.value)
                    .font(.system(size: min(numberSize, 80), weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                unitMenu(headline.unit)
            }
            Text(when).font(.footnote).foregroundStyle(Palette.label)
            if let printed = latest.result.printedForm(of: marker, in: unit) { Text(printed).font(.footnote).foregroundStyle(Palette.label) }
        }
        .animation(.snappy, value: headline.value)
        .accessibilityElement(children: .contain)
    }

    private var when: String {
        let fasting = latest.fasting.map { $0 ? tr("fasting", "nüchtern") : tr("not fasting", "nicht nüchtern") }
        return [HeraFormat.day(latest.day, withYear: true), latest.lab, fasting].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private func unitMenu(_ name: String) -> some View {
        if marker.units.count > 1, latest.result.canonical != nil {
            Menu {
                ForEach(marker.units, id: \.unit) { choice in
                    Button { withAnimation(.snappy) { app.store.setLabUnit(choice, for: marker) } } label: {
                        if choice == unit { Label(title(choice), systemImage: "checkmark") } else { Text(title(choice)) }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(name.isEmpty ? title(unit) : name)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(tr("Unit \(title(unit)), change", "Einheit \(title(unit)), ändern"))
        } else {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.label)
        }
    }

    private func title(_ unit: LabUnit) -> String { unit.unit == "ratio" ? tr("Ratio", "Verhältnis") : LabDisplay.unitText(unit.unit) }

    private func words(_ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 6) {
            if let status = latest.status {
                Pill(text: status.source == .report ? status.word : tr("No range", "Kein Bereich"), symbol: status.symbol, tint: status.tint)
                // Outside the range and outside the best zone is one message, and the range says it already.
                if let word = status.optimalWord, status.tone != .outside || status.isOptimal == true {
                    HStack(spacing: 3) {
                        Image(systemName: status.isOptimal == true ? "sparkles" : "scope").imageScale(.small).accessibilityHidden(true)
                        Text(word)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(status.isOptimal == true ? Palette.info : Palette.label)
                }
            }
            if let old = LabFreshness(latest.day, today: today).text { Text(old).font(.caption).foregroundStyle(Palette.label) }
        }
        .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
    }
}
