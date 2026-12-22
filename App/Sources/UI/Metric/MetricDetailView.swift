import SwiftUI
import HeraCore

/// The page of one metric. One template for all 91; the scores get their own panels in the middle. The chips on top change
/// the metric in place, a row inside a card opens the next page.
struct MetricDetailView: View {
    @State private var metric: MetricID
    /// What the metric does to Biological Age. Worked out next to the page, because it follows a whole curve.
    @State private var bio: (metric: MetricID, scale: BioScale)?
    private let family: [MetricID]

    @Environment(AppModel.self) private var app

    init(metric: MetricID) {
        _metric = State(initialValue: metric)
        family = metric.family
    }

    var body: some View {
        HeraPage(spacing: Space.large) {
            if metric == .biologicalAge {
                BioAgePanel()
            } else {
                MetricHeader(metric: metric)
                if family.count > 1 { chips }
                numbers
            }
            MetricPatterns(metric: metric)
            MetricGuideSections(metric: metric)
            // The panel of the Biological Age ends with its own method.
            if metric != .biologicalAge { MetricMethod(metric: metric) }
            MetricFooter()
        }
        .navigationTitle(metric.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { buttons }
        .refreshable { await app.health.refresh() }
        .task(id: "\(metric.rawValue)|\(app.health.version)") { await loadBio() }
    }

    private func loadBio() async {
        let metric = metric
        guard metric != .biologicalAge, let result = app.health.currentBioAge else { bio = nil; return }
        let scale = await Task.detached(priority: .userInitiated) { BioScale.of(metric, in: result) }.value
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { bio = scale.map { (metric, $0) } }
    }

    private var chips: some View {
        ChipRow(items: family, selection: $metric, title: { $0.title }, symbol: { $0.symbol })
            // The row scrolls to the edges of the screen, the cards below don't.
            .padding(.horizontal, -Space.large)
    }

    @ViewBuilder private var numbers: some View {
        if app.health.phase == .starting {
            MetricPlaceholder()
        } else if let kind = metric.scoreKind {
            MetricGaugeCard(metric: metric)
            MetricDayReader { record in
                MetricScorePanel(kind: kind, record: record)
            }
            MetricHistoryCard(metric: metric)
            if let bio, bio.metric == metric { MetricBioCard(metric: metric, scale: bio.scale) }
        } else if app.health[metric].isEmpty {
            MetricEmptyCard(metric: metric)
        } else {
            MetricHistoryCard(metric: metric)
            MetricGaugeCard(metric: metric)
            MetricExtras(metric: metric)
            MetricEntriesCard(metric: metric)
            if let bio, bio.metric == metric { MetricBioCard(metric: metric, scale: bio.scale) }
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
            .padding(.horizontal, 4)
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
        VStack(alignment: .leading, spacing: Space.large) {
            if let record = app.health.record(day), !record.isEmpty {
                content(record)
            } else if app.health.phase == .starting || searched != day || (app.health.isCalculating && app.isToday) {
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
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.large) {
            if let progress = app.health.progress {
                VStack(alignment: .leading, spacing: Space.small) {
                    Text(tr("Hera is going through your history.", "Hera geht gerade deinen Verlauf durch."))
                        .font(.footnote).foregroundStyle(Palette.label)
                    ProgressView(value: progress).tint(Palette.accent)
                }
            }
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

    var body: some View {
        HeraCard {
            if let latest = latestDay, latest != app.day {
                EmptyHint(symbol: "calendar.badge.exclamationmark", title: tr("Nothing recorded on this day", "An diesem Tag wurde nichts aufgezeichnet"),
                          message: tr("Without your watch or your entries Hera shows no number. She never guesses one.",
                                      "Ohne deine Uhr oder deine Einträge zeigt Hera keine Zahl. Sie erfindet nie eine."),
                          actionTitle: tr("Show \(HeraFormat.day(latest))", "\(HeraFormat.day(latest)) zeigen")) {
                    withAnimation(.snappy) { app.day = latest }
                }
            } else {
                MetricSourceHint(title: tr("No data yet", "Noch keine Daten"), symbol: "heart.text.square")
            }
        }
    }

    private var latestDay: DayKey? {
        app.health.records.values.filter { !$0.isEmpty && $0.day <= app.day }.map(\.day).max()
            ?? app.health.records.values.filter { !$0.isEmpty }.map(\.day).max()
    }
}

/// The metric has never had a value.
struct MetricEmptyCard: View {
    let metric: MetricID
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                if metric.isMeasuredAtHome {
                    EmptyHint(symbol: metric.symbol, title: tr("No value yet", "Noch kein Wert"), message: source,
                              actionTitle: tr("Enter a value", "Wert eintragen")) { app.open(.newMeasurement(metric)) }
                } else if metric.info.group == .food {
                    EmptyHint(symbol: metric.symbol, title: tr("Nothing logged yet", "Noch nichts eingetragen"), message: source,
                              actionTitle: tr("See connected apps", "Verbundene Apps ansehen")) { app.open(.apps) }
                } else if metric.info.group == .life {
                    EmptyHint(symbol: metric.symbol, title: tr("No data yet", "Noch keine Daten"), message: source,
                              actionTitle: tr("See connected apps", "Verbundene Apps ansehen")) { app.open(.apps) }
                } else {
                    MetricSourceHint(title: tr("No data yet", "Noch keine Daten"), symbol: metric.symbol, source: source)
                }
            }
        }
    }

    private var source: String { MetricGuide.guide(for: metric).howHeraGetsIt.text }
}

/// What to do when Apple Health gives nothing: allow it, look at the switches, or import.
struct MetricSourceHint: View {
    let title: String
    let symbol: String
    var source: String?

    @Environment(AppModel.self) private var app
    @State private var isAsking = false

    var body: some View {
        if app.health.isMirror {
            EmptyHint(symbol: "iphone", title: title,
                      message: tr("Your iPhone reads Apple Health and sends the results to this Mac. Open Hera there once.",
                                  "Dein iPhone liest Apple Health und schickt die Ergebnisse an diesen Mac. Öffne Hera dort einmal."))
        } else if !app.health.hasBeenAsked {
            EmptyHint(symbol: symbol, title: title, message: source ?? HealthReading.intro,
                      actionTitle: isAsking ? nil : tr("Allow Apple Health", "Apple Health erlauben")) { ask() }
        } else {
            EmptyHint(symbol: symbol, title: title, message: [source, HealthReading.deniedLooksEmpty].compactMap { $0 }.joined(separator: "\n\n"),
                      actionTitle: tr("Import my data", "Meine Daten importieren")) { app.open(.importData(.choose)) }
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
