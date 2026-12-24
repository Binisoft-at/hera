import SwiftUI
import HeraCore

/// The reasons behind a score. Every row opens the page it talks about.
struct MetricReasons: View {
    let card: ScoreCard
    /// One line under the rows, for example how the points add up.
    var footnote: String?

    /// Recovery looks at eight things, and on most days half of them change nothing. They share one line; their values stand below.
    private var quiet: [ScoreCard.Row] {
        card.kind == .recovery ? card.rows.filter { $0.isAvailable && $0.points == 0 } : []
    }

    /// A food log says nothing about half of the parts. The reason stands there once, with their names.
    private var gaps: [ScoreCard.Gap] { card.kind == .nutrition ? card.gaps : [] }

    var body: some View {
        if !card.rows.isEmpty {
            let quiet = quiet, gaps = gaps, grouped = quiet + gaps.flatMap(\.rows)
            let rows = card.rows.filter { row in !grouped.contains { $0.id == row.id } }
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("What is behind it", "Was dahintersteckt"), detail: detail)
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 { Hairline() }
                            MetricReasonRow(row: row, kind: card.kind)
                        }
                        if !quiet.isEmpty {
                            if !rows.isEmpty { Hairline() }
                            let names = quiet.map(\.title).joined(separator: ", ")
                            MetricNote(tr("Hardly different from usual, so no effect: \(names).", "Kaum anders als sonst, darum ohne Einfluss: \(names)."))
                        }
                        ForEach(gaps) { gap in
                            if gap.id != gaps.first?.id || !rows.isEmpty { Hairline() }
                            missing(gap)
                        }
                        if let footnote {
                            Hairline()
                            MetricNote(unbroken(footnote))
                        }
                    }
                }
            }
        }
    }

    private func missing(_ gap: ScoreCard.Gap) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: "circle.dotted", tint: Palette.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(gap.names).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                MetricNote(gap.reason)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Sleep +6 ·" stays together, so no line starts with a dot or a lonely number.
    private func unbroken(_ line: String) -> String {
        [" ·", " +", " −", " ="].reduce(line) { $0.replacingOccurrences(of: $1, with: "\u{00A0}" + String($1.dropFirst())) }
    }

    private var detail: String {
        switch card.kind {
        case .strain: tr("What each part added, in %", "Was jeder Teil gebracht hat, in\u{00A0}%")
        case .sleep, .nutrition: tr("How well each part went", "Wie gut jeder Teil war")
        case .recovery, .stress, .energy: tr("What raised it and what lowered it", "Was den Wert gehoben und gesenkt hat")
        }
    }
}

/// One reason: name, value, what is usual, a sentence, and either points or a bar.
struct MetricReasonRow: View {
    let row: ScoreCard.Row
    let kind: ScoreKind

    @Environment(AppModel.self) private var app

    var body: some View {
        if let place {
            Button { app.open(place) } label: {
                HStack(spacing: Space.small) {
                    content
                    OpensPage()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Opens the page", "Öffnet die Seite"))
        } else {
            content
        }
    }

    private var place: AppPlace? {
        if let id = row.workoutID { return .workout(id) }
        guard let metric = row.metric, metric != kind.metric else { return nil }
        return .metric(metric)
    }

    @ViewBuilder private var content: some View {
        if let quality = row.quality, row.isAvailable {
            graded(quality)
        } else {
            DriverRow(title: row.title, detail: detail, spokenDetail: spokenDetail, symbol: symbol, tint: tint, effect: Double(row.points ?? 0),
                      isAvailable: row.isAvailable && row.points != nil,
                      plus: kind == .strain ? .onlyAdds : kind == .stress ? .isWorse : .isBetter)
        }
    }

    private func graded(_ quality: Double) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: Space.small) {
                MetricLine { title } number: { value }
                SegmentBar(share: quality / 100, tint: tint, segments: 16)
                if !row.detail.isEmpty {
                    Text(row.detail.keepingTimes).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.title, row.value ?? "–", row.detail].joined(separator: ", "))
        .accessibilityValue(tr("\(HeraFormat.number(quality)) of 100", "\(HeraFormat.number(quality)) von 100"))
    }

    private var title: some View { Text(row.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text) }
    private var value: some View { Text(row.value ?? "–").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit() }

    /// Strain adds up from points, and those already stand at the end of the row.
    private var amount: String? { kind == .strain && row.isAvailable && row.points != nil ? nil : row.value }

    private var detail: Text {
        let sentence = row.detail.keepingTimes
        guard let numbers else { return Text(sentence) }
        return sentence.isEmpty ? numbers : Text("\(numbers)\(Text(verbatim: "\n" + sentence))")
    }

    /// "59 ms · 58 ms", the usual one behind its sign.
    private var numbers: Text? {
        let amount = amount.map { Text($0.keepingTimes) }
        guard let usual = row.usual else { return amount }
        let mark: Text = usual.sign.inline.foregroundStyle(usual.sign == .usual ? Palette.better : Palette.label)
        let normal = Text("\(mark)\u{00A0}\(usual.value.keepingTimes)")
        return amount.map { Text("\($0) · \(normal)") } ?? normal
    }

    private var spokenDetail: String {
        [amount, row.typical, row.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var tint: Color { row.metric?.tint ?? kind.ink }

    private var symbol: String {
        if let id = row.workoutID, let workout = app.health.records[app.day]?.workouts.first(where: { $0.id == id }) { return workout.kind.symbol }
        if let metric = row.metric { return metric == kind.metric ? kind.symbol : metric.symbol }
        switch kind {
        case .strain: return "figure.walk"
        case .recovery: return "face.smiling"
        case .sleep: return "moon.fill"
        case .stress, .energy: return kind.symbol
        case .nutrition: return NutritionPart(rawValue: row.id)?.rowSymbol ?? "leaf"
        }
    }
}

private extension NutritionPart {
    /// For the parts that have no metric of their own.
    var rowSymbol: String {
        switch self {
        case .energy: "fork.knife"
        case .protein: "fish"
        case .fibre: "carrot"
        case .sugar: "cube"
        case .saturatedFat, .fatQuality: "drop"
        case .sodium: "circle.grid.cross"
        case .vegetables: "carrot"
        case .fruit: "leaf.circle"
        case .wholeGrains: "laurel.leading"
        case .nutsLegumes: "leaf"
        case .redMeat: "flame"
        case .diversity: "square.grid.2x2"
        }
    }
}

/// What the journal says about this metric: links that are more than chance, or what is still missing for one.
struct MetricPatterns: View {
    let metric: MetricID
    @Environment(AppModel.self) private var app

    private var results: [InsightResult] {
        let all = app.health.insights?.results(for: metric) ?? []
        return all.filter { $0.tier.isFinding }.sorted { $0.importance > $1.importance }
    }

    var body: some View {
        // Only some metrics are compared with the journal.
        if JournalOutcome.of(metric) != nil {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(tr("Patterns from your journal", "Muster aus deinem Journal"), actionTitle: tr("All", "Alle")) { app.open(.insights) }
                HeraCard {
                    if results.isEmpty { nothing } else { list }
                }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            ForEach(Array(results.prefix(4).enumerated()), id: \.element.factorID) { index, result in
                if let factor = app.store.factors[result.factorID] {
                    if index > 0 { Hairline() }
                    row(result, factor)
                }
            }
            Text(tr("A pattern, not proof of a cause.", "Ein Muster, kein Beweis für eine Ursache."))
                .font(.caption)
                .foregroundStyle(Palette.label)
        }
    }

    private func row(_ result: InsightResult, _ factor: JournalFactor) -> some View {
        Button { app.open(.insights) } label: {
            HStack(alignment: .top, spacing: Space.medium) {
                SymbolBadge(symbol: factor.symbol, tint: tint(result))
                VStack(alignment: .leading, spacing: 3) {
                    Text(InsightText.headline(result, factor)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if let brief = InsightText.brief(result, factor) { Text(brief).font(.footnote).foregroundStyle(Palette.label) }
                    Label(result.tier.title, systemImage: "checkmark.seal").font(.caption).foregroundStyle(tint(result))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func tint(_ result: InsightResult) -> Color {
        switch result.isGood {
        case true?: Palette.better
        case false?: Palette.worse
        case nil: Palette.info
        }
    }

    private var needed: Int { InsightSettings.daysForClaim }

    @ViewBuilder private var nothing: some View {
        if app.health.isSearchingPatterns, app.health.insights == nil {
            HStack(spacing: Space.medium) {
                ProgressView()
                Text(tr("I am comparing your days.", "Ich vergleiche gerade deine Tage.")).font(.subheadline).foregroundStyle(Palette.label)
            }
        } else {
            VStack(alignment: .leading, spacing: Space.medium) {
                Text(tr("Nothing stands out yet. I need at least \(needed) days with and \(needed) days without a habit before I call it a pattern.",
                        "Noch fällt nichts auf. Ich brauche mindestens \(needed) Tage mit und \(needed) Tage ohne eine Gewohnheit, bevor ich von einem Muster spreche."))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
                Button(tr("Open the journal", "Journal öffnen")) { app.show(.journal) }
                    .buttonStyle(.hera)
            }
        }
    }
}
