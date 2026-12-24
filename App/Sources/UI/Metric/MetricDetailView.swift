import SwiftUI
import HeraCore

/// The page of one metric. One template for all 95; the scores get their own panels in the middle. The chips on top change
/// the metric in place, a row inside a card opens the next page.
struct MetricDetailView: View {
    /// The metric this page was opened with, or the one the chips of Biology are at.
    private let opened: MetricID
    private let family: [MetricID]
    /// Opened from Biology: the chips lead through the values of the group there, not through the family.
    private let group: BioChips?
    /// Chosen from the family.
    @State private var chosen: MetricID?
    /// What the metric does to Biological Age. Worked out next to the page, because it follows a whole curve.
    @State private var bio: (metric: MetricID, scale: BioScale, result: BioAgeResult)?
    @AccessibilityFocusState private var isAgeCardFocused: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let ageCard = "age"

    init(metric: MetricID, chips: BioChips? = nil) {
        opened = metric
        family = metric.family
        group = chips
    }

    private var metric: MetricID { chosen ?? opened }
    /// Without the numbers only another app could fill.
    private var shownFamily: [MetricID] { family.filter { $0 == metric || $0.isOffered(hasData: !app.health[$0].isEmpty) } }
    private var pillar: HealthPillar? { HealthPillar.allCases.first { $0.metric == metric } }

    var body: some View {
        ScrollViewReader { proxy in page { showAge(proxy) } }
    }

    private func page(showAge: @escaping () -> Void) -> some View {
        HeraPage(spacing: Space.section, topOnMac: metric == .biologicalAge ? Space.medium : 0) {
            switch metric {
            case .biologicalAge:
                BioAgePanel()
                MetricFooter()
            case .healthScore: HealthPanel()
            default:
                top(showAge)
                numbers
                if let pillar { PillarParts(pillar: pillar) }
                MetricPatterns(metric: metric)
                MetricGuideSections(metric: metric)
                MetricMethod(metric: metric)
                MetricFooter()
            }
        }
        .environment(\.openMetric, metric)
        // Two buttons stand next to it, so with very large text a long name would be cut off.
        .navigationTitle(typeSize.isAccessibilitySize ? metric.barTitle : metric.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { buttons }
        .workSign()
        .refreshable { await app.pulledToRefresh() }
        .task(id: bioKey) { await loadBio() }
    }

    // MARK: Biological Age

    /// The week of the chosen day, as on the Biology page, so both always show the same number.
    private var result: BioAgeResult? { app.health.bioAge.result(on: app.day) }

    /// Only when there is a Biological Age they could be part of.
    private var shownYears: Double? {
        guard let bio = shownBio, bio.result.hasNumber else { return nil }
        return bio.scale.row.years
    }

    /// Never the card of the metric before while the next one is being worked out.
    private var shownBio: (metric: MetricID, scale: BioScale, result: BioAgeResult)? { bio?.metric == metric ? bio : nil }

    /// Everything the card is worked out from. The size of the glass can change in the settings while the page is open.
    private var bioKey: String {
        let week = result.map { app.health.key($0) } ?? ""
        return "\(metric.rawValue)|\(week)|\(app.store.person.gramsPerDrink)"
    }

    private func loadBio() async {
        let metric = metric, grams = app.store.person.gramsPerDrink
        guard metric != .biologicalAge, let result, !result.isUrgent else { bio = nil; return }
        let scale = await Task.detached(priority: .userInitiated) { BioScale.of(metric, in: result, gramsPerDrink: grams) }.value
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .snappy) { bio = scale.map { (metric, $0, result) } }
    }

    @ViewBuilder private var age: some View {
        if let bio = shownBio {
            MetricBioCard(metric: metric, scale: bio.scale, result: bio.result, focus: $isAgeCardFocused)
                .id(Self.ageCard)
        }
    }

    private func showAge(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(Self.ageCard, anchor: .top) }
        isAgeCardFocused = true
    }

    /// The number comes first, with its word and its day. For a score its scale and Hera's one sentence belong to it.
    private func top(_ showAge: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Space.large) {
            MetricHeader(metric: metric, years: shownYears, showAge: showAge)
            chips
            if let kind = metric.scoreKind, !app.health.isPreparing {
                MetricGaugeCard(metric: metric)
                // Only next to numbers she can talk about. A day without any has her in its empty card.
                if app.isToday, hasNumbers { BuddyNote(screen: .of(kind)) }
            }
        }
    }

    private var hasNumbers: Bool { app.health.record(app.day).map { !$0.isEmpty } ?? false }

    @ViewBuilder private var chips: some View {
        if let group {
            group
        } else if shownFamily.count > 1 {
            ChipRow(items: shownFamily, selection: Binding { metric } set: { chosen = $0 }, title: { $0.shortTitle }, symbol: { $0.symbol }, spoken: { $0.title })
                // It scrolls under the edges of the screen, and its first chip stands exactly above the cards.
                .contentMargins(.horizontal, Space.page - Space.large, for: .scrollContent)
                .padding(.horizontal, -Space.page)
        }
    }

    @ViewBuilder private var numbers: some View {
        if app.health.isPreparing {
            MetricPlaceholder()
        } else if let kind = metric.scoreKind {
            MetricDayReader { record in
                MetricScorePanel(kind: kind, record: record)
            }
            MetricHistoryCard(metric: metric)
            age
        } else if app.health[metric].isEmpty {
            MetricEmptyCard(metric: metric)
            age
        } else {
            VStack(alignment: .leading, spacing: Space.large) {
                MetricHistoryCard(metric: metric)
                MetricGaugeCard(metric: metric)
            }
            MetricExtras(metric: metric)
            MetricEntriesCard(metric: metric)
            age
        }
    }

    // MARK: Toolbar

    private var isFavourite: Bool { app.store.isFavourite(metric) }

    private var question: String {
        tr("What does my \(metric.title) tell me?", "Was sagt mir mein Wert bei \(metric.title)?")
    }

    @ToolbarContentBuilder private var buttons: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(tr("Ask Hera", "Hera fragen"), systemImage: "bubble.left.and.text.bubble.right") {
                app.open(.buddy(question: question))
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button(isFavourite ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Add to favourites", "Zu Favoriten"),
                   systemImage: isFavourite ? "star.fill" : "star") {
                app.store.toggleFavourite(metric)
            }
            .contentTransition(.symbolEffect(.replace))
            .sensoryFeedback(.selection, trigger: isFavourite)
        }
    }
}

/// The last line of every page with health numbers.
struct MetricFooter: View {
    var body: some View {
        Label(tr("Hera is not a medical device. Talk to a doctor before making medical decisions.",
                 "Hera ist kein Medizinprodukt. Sprich mit einer Ärztin oder einem Arzt, bevor du medizinische Entscheidungen triffst."),
              systemImage: "cross.case")
            .font(.footnote)
            .foregroundStyle(Palette.label)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Loading and nothing to show

/// Hands the chosen day's results to its content. Shows a calm placeholder while they are read, and says what is missing
/// when the day has none.
struct MetricDayReader<Content: View>: View {
    @ViewBuilder var content: (DayRecord) -> Content

    @Environment(AppModel.self) private var app
    /// The last day the archive was asked about.
    @State private var searched: DayKey?

    var body: some View {
        let day = app.day
        VStack(alignment: .leading, spacing: Space.section) {
            if let record = app.health.record(day), !record.isEmpty {
                content(record)
            } else if app.health.isPreparing || searched != day || (app.health.isCalculating && app.isToday) {
                MetricPlaceholder()
            } else {
                MetricNoDayCard()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(day.number)|\(app.health.version)") {
            _ = await app.health.loadedRecord(day)
            // Give the page the moment it needs to pick the record up, so "no data" doesn't flash.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            searched = day
        }
    }
}

/// Grey shapes in the size of the cards that follow.
struct MetricPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.large) {
            ForEach(0..<2, id: \.self) { _ in card }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Loading", "Lädt"))
    }

    private var card: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Capsule().fill(Palette.raised).frame(width: 150, height: 16)
                RoundedRectangle(cornerRadius: Space.smallCorner, style: .continuous).fill(Palette.raised).frame(height: 120)
                Capsule().fill(Palette.raised).frame(width: 230, height: 12)
            }
        }
    }
}

/// The day exists but nothing was recorded.
private struct MetricNoDayCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HeraCard {
            if let latest = latestDay, latest != app.day {
                EmptyHint(symbol: "calendar", title: tr("Nothing recorded on this day", "An diesem Tag wurde nichts aufgezeichnet"),
                          message: tr("Without your watch or your entries I show no number. I never guess one.",
                                      "Ohne deine Uhr oder deine Einträge zeige ich keine Zahl. Ich erfinde nie eine."),
                          actionTitle: tr("Show \(HeraFormat.day(latest))", "\(HeraFormat.day(latest)) zeigen"), action: {
                    withAnimation(reduceMotion ? nil : .snappy) { app.day = latest }
                }, hera: .uncertain)
            } else {
                MetricSourceHint(title: tr("No data yet", "Noch keine Daten"), symbol: "heart.text.square", hera: .uncertain)
            }
        }
    }

    private var latestDay: DayKey? {
        app.health.records.values.filter { !$0.isEmpty && $0.day <= app.day }.map(\.day).max()
            ?? app.health.records.values.filter { !$0.isEmpty }.map(\.day).max()
    }
}

/// The metric has never had a value. Nothing else on its page has room for Hera, so she says it here.
struct MetricEmptyCard: View {
    let metric: MetricID
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                if metric.isMeasuredAtHome {
                    EmptyHint(symbol: metric.symbol, title: tr("No value yet", "Noch kein Wert"), message: source,
                              actionTitle: tr("Enter a value", "Wert eintragen"), action: { app.open(.newMeasurement(metric)) }, hera: .uncertain)
                } else if metric == .alcohol {
                    EmptyHint(symbol: metric.symbol, title: tr("Nothing logged yet", "Noch nichts eingetragen"), message: source,
                              actionTitle: tr("Open today's journal", "Heutiges Journal öffnen"), action: { app.openTodaysJournal() }, hera: .uncertain)
                } else if metric == .soulScore, !app.health.isMirror, !app.soulQuestions.isEmpty {
                    // The journal can only fill it once it asks for these things.
                    EmptyHint(symbol: metric.symbol, title: tr("No value yet", "Noch kein Wert"), message: source,
                              actionTitle: tr("Ask me about it", "Frag mich danach"), action: { app.askForSoul() }, hera: .uncertain)
                } else if metric == .soulScore || metric == .mindScore, !app.health.isMirror {
                    EmptyHint(symbol: metric.symbol, title: tr("No value yet", "Noch kein Wert"), message: source,
                              actionTitle: tr("Open today's journal", "Heutiges Journal öffnen"), action: { app.openTodaysJournal() }, hera: .uncertain)
                } else if metric.info.group == .food {
                    let hasNina = SiblingApps.knows(.nina)
                    EmptyHint(symbol: metric.symbol, title: tr("Nothing logged yet", "Noch nichts eingetragen"), message: source,
                              actionTitle: hasNina ? tr("See connected apps", "Verbundene Apps ansehen") : tr("How that works", "So geht das"),
                              action: { app.open(hasNina ? .apps : .guideTopic(.healthReading)) }, hera: .uncertain)
                } else if metric.info.group == .life {
                    EmptyHint(symbol: metric.symbol, title: tr("No data yet", "Noch keine Daten"), message: source,
                              actionTitle: tr("See connected apps", "Verbundene Apps ansehen"), action: { app.open(.apps) }, hera: .uncertain)
                } else {
                    MetricSourceHint(title: tr("No data yet", "Noch keine Daten"), symbol: metric.symbol, source: source, hera: .uncertain)
                }
            }
        }
    }

    private var source: String { MetricGuide.guide(for: metric).howHeraGetsIt.text }
}

/// What to do when Apple Health gives nothing: allow it, wait for the past, look at the switches, or import.
struct MetricSourceHint: View {
    let title: String
    let symbol: String
    var source: String?
    /// Only where she isn't on the page already.
    var hera: BuddyMood?

    @Environment(AppModel.self) private var app
    @State private var isAsking = false

    var body: some View {
        if app.health.isMirror {
            EmptyHint(symbol: "iphone", title: title,
                      message: tr("Your iPhone reads Apple Health and sends the results to this Mac. Open Hera there once.",
                                  "Dein iPhone liest Apple Health und schickt die Ergebnisse an diesen Mac. Öffne Hera dort einmal."), hera: hera)
        } else if !app.health.hasBeenAsked {
            EmptyHint(symbol: symbol, title: title, message: source ?? HealthReading.intro,
                      actionTitle: isAsking ? nil : tr("Allow Apple Health", "Apple Health erlauben"), action: { ask() },
                      hera: hera.map { _ in BuddyMood.encouraging })
        } else if app.health.isReadingPast {
            EmptyHint(symbol: symbol, title: title,
                      message: [source, tr("I'm still reading your earlier days. Maybe this fills up in a moment.",
                                           "Ich lese gerade noch deine früheren Tage. Vielleicht füllt sich das hier gleich.")].compactMap { $0 }.joined(separator: "\n\n"),
                      hera: hera.map { _ in BuddyMood.thinking })
        } else {
            EmptyHint(symbol: symbol, title: title, message: [source, HealthReading.deniedLooksEmpty].compactMap { $0 }.joined(separator: "\n\n"),
                      actionTitle: tr("Import my data", "Meine Daten importieren"), action: { app.open(.importData(.choose)) }, hera: hera)
        }
    }

    private func ask() {
        #if os(iOS)
        isAsking = true
        Task {
            await app.health.sync?.requestAccess()
            isAsking = false
        }
        #endif
    }
}
