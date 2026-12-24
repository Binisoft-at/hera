import SwiftUI
import HeraCore

/// One pattern: a headline to read in passing, and the numbers behind it on tap.
struct InsightFindingCard: View {
    let card: InsightCard

    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        if let result = card.results.first, let factor = app.store.factors[result.factorID] {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    Button { withAnimation(.snappy) { isOpen.toggle() } } label: { summary(result, factor) }
                        .buttonStyle(.plain)
                        .accessibilityHint(isOpen ? tr("Hides the numbers", "Blendet die Zahlen aus") : tr("Shows the numbers", "Zeigt die Zahlen"))
                    if isOpen { details(result, factor) }
                }
            }
        }
    }

    private func summary(_ result: InsightResult, _ factor: JournalFactor) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(alignment: .top, spacing: Space.medium) {
                SymbolBadge(symbol: factor.symbol, tint: factor.group.rowTint, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(names(factor)).font(.headline).foregroundStyle(Palette.text)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: arrow(result)).imageScale(.small).accessibilityHidden(true)
                        Text(change(result, factor))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint(result))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0)).padding(.top, 4)
                    .accessibilityHidden(true)
            }
            if saysMore(factor) { sentence }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) { strength(result, factor) }
                VStack(alignment: .leading, spacing: 6) { strength(result, factor) }
            }
            if let since = InsightText.since(result, today: DayKey(Date())) {
                Label(since, systemImage: "clock").font(.caption).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    @ViewBuilder private func strength(_ result: InsightResult, _ factor: JournalFactor) -> some View {
        InsightTierPill(tier: result.tier)
        Text(InsightText.days(result, factor)).font(.caption).foregroundStyle(Palette.label)
    }

    /// Mostly the headline, the link and the days in one sentence, so it waits until the card is open. Two habits that can't be told
    /// apart and medicine say something that the headline doesn't.
    private func saysMore(_ factor: JournalFactor) -> Bool { card.factorIDs.count > 1 || factor.isMedicine }

    private var sentence: some View {
        Text(InsightText.sentence(card, factors: app.store.factors.all))
            .font(.subheadline)
            .foregroundStyle(Palette.body)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func names(_ factor: JournalFactor) -> String {
        let all = card.factorIDs.compactMap { app.store.factors[$0]?.title.text }
        return all.count > 1 ? all.joined(separator: " + ") : factor.title.text
    }

    /// "Recovery 7 points lower", "Time asleep 12 min shorter, per 100 mg".
    private func change(_ result: InsightResult, _ factor: JournalFactor) -> String {
        guard let estimate = result.estimate else { return result.metric.title }
        let step = factor.answer.effectStepText.map { ", " + $0 } ?? ""
        return result.metric.title + " " + InsightText.difference(estimate.difference, result.metric) + step
    }

    private func arrow(_ result: InsightResult) -> String { (result.estimate?.difference ?? 0) < 0 ? "arrow.down.right" : "arrow.up.right" }

    private func tint(_ result: InsightResult) -> Color {
        guard let isGood = result.isGood else { return Palette.text }
        return isGood ? Palette.better : Palette.worse
    }

    // MARK: Numbers

    @ViewBuilder private func details(_ result: InsightResult, _ factor: JournalFactor) -> some View {
        Hairline()
        if !saysMore(factor) { sentence }
        ComparisonBars(metric: result.metric,
                       first: .init(title: words(result).with, value: result.averageWith, days: result.daysWith, tint: result.metric.tint),
                       second: .init(title: words(result).without, value: result.averageWithout, days: result.daysWithout, tint: Palette.label.opacity(0.6)))
        if result.copiedDays > 0 {
            Text(result.copiedDays == 1 ? tr("One of these days has a copied answer. It counts half.", "Einer dieser Tage hat eine übernommene Antwort. Sie zählt halb.")
                : tr("\(result.copiedDays) of these days have copied answers. They count half.", "\(result.copiedDays) dieser Tage haben übernommene Antworten. Sie zählen halb."))
                .font(.caption)
                .foregroundStyle(Palette.label)
                .fixedSize(horizontal: false, vertical: true)
        }
        VStack(spacing: 0) {
            link(tr("Open \(result.metric.title)", "\(result.metric.title) öffnen"), result.metric.symbol) { app.open(.metric(result.metric)) }
            link(tr("Try it as an experiment", "Als Experiment ausprobieren"), "flask") { app.open(.experiment(key: ExperimentDraft.key(factor: factor.id))) }
            link(tr("Open question", "Frage öffnen"), "checklist") { app.open(.journalFactor(id: factor.id)) }
        }
    }

    private func words(_ result: InsightResult) -> (with: String, without: String) {
        switch result.split {
        case .yesNo, .anyAgainstNone: (tr("With", "Mit"), tr("Without", "Ohne"))
        case .aboveMedian: (tr("More or later", "Mehr oder später"), tr("Less or earlier", "Weniger oder früher"))
        }
    }

    private func link(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.medium) {
                Image(systemName: symbol).frame(width: 22)
                Text(title)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.label).accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Palette.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// This week through the glasses of the last 90 days.
struct InsightWeekCard: View {
    let run: InsightRun

    @Environment(AppModel.self) private var app
    @State private var book: JournalBook?

    private var today: DayKey { DayKey(Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Your week", "Deine Woche"))
            HeraCard {
                if let book {
                    content(JournalWeek.overview(run, factors: app.store.patternFactors, answers: book, on: today))
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                }
            }
        }
        .task(id: "\(app.health.version)|\(app.store.answers.count)") { book = await app.journalBook(from: today.weekStart, to: today) }
    }

    private func content(_ week: JournalWeek) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in
                        Capsule().fill(index < week.answeredDays ? Palette.better : Palette.track).frame(width: 14, height: 6)
                    }
                }
                .accessibilityHidden(true)
                ShortText(tr("\(week.answeredDays)/\(week.totalDays) days", "\(week.answeredDays)/\(week.totalDays) Tage"),
                          spoken: tr("Answered on \(week.answeredDays) of \(week.totalDays) days", "An \(week.answeredDays) von \(week.totalDays) Tagen beantwortet"))
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
            }
            Text(week.summary).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            group(JournalWeek.helpedTitle, week.helped, symbol: "arrow.up.right", tint: Palette.better)
            group(JournalWeek.hurtTitle, week.hurt, symbol: "arrow.down.right", tint: Palette.worse)
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [JournalWeek.Item], symbol: String, tint: Color) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                ForEach(items) { item in
                    if let factor = app.store.factors[item.result.factorID] { row(item, factor) }
                }
            }
        }
    }

    private func row(_ item: JournalWeek.Item, _ factor: JournalFactor) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            SymbolBadge(symbol: factor.symbol, tint: factor.group.rowTint, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(InsightText.headline(item.result, factor)).font(.subheadline).foregroundStyle(Palette.body)
                Text(item.daysThisWeek == 1 ? tr("1 day this week", "1 Tag diese Woche") : tr("\(item.daysThisWeek) days this week", "\(item.daysThisWeek) Tage diese Woche"))
                    .font(.caption)
                    .foregroundStyle(Palette.label)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Questions that need only a few more days.
struct InsightAlmostReady: View {
    let results: [InsightResult]

    @Environment(AppModel.self) private var app
    @State private var showsAll = false

    private static let few = 4

    var body: some View {
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionTitle(JournalWeek.almostReadyTitle)
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.large) {
                        ForEach(showsAll ? results : Array(results.prefix(Self.few))) { result in
                            if let factor = app.store.factors[result.factorID] { row(result, factor) }
                        }
                        if results.count > Self.few {
                            Button(showsAll ? tr("Show fewer", "Weniger zeigen") : tr("Show all \(results.count)", "Alle \(results.count) zeigen")) {
                                withAnimation(.snappy) { showsAll.toggle() }
                            }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.plain)
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                    }
                }
            }
        }
    }

    private func row(_ result: InsightResult, _ factor: JournalFactor) -> some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: factor.symbol, tint: factor.group.rowTint)
            VStack(alignment: .leading, spacing: 5) {
                Text(factor.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                // Something is still missing in every row here, so no bar looks finished.
                SegmentBar(share: min(result.readiness, 0.9), tint: Palette.info).frame(maxWidth: 220)
                Text(result.missingText).font(.caption).foregroundStyle(Palette.label)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What showed nothing. An honest answer too, but it doesn't have to take up room.
struct InsightUnclear: View {
    let items: [InsightBoard.Unclear]

    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        if !items.isEmpty {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                        HStack(spacing: Space.medium) {
                            SymbolBadge(symbol: "equal", tint: Palette.label)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr("No clear link", "Kein klarer Zusammenhang")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                                Text(items.count == 1 ? tr("1 question", "1 Frage") : tr("\(items.count) questions", "\(items.count) Fragen")).font(.caption).foregroundStyle(Palette.label)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if isOpen {
                        ForEach(items) { item in
                            if let factor = app.store.factors[item.factorID] { row(item, factor) }
                        }
                    }
                }
            }
        }
    }

    private func row(_ item: InsightBoard.Unclear, _ factor: JournalFactor) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Hairline()
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Image(systemName: factor.symbol).foregroundStyle(factor.group.rowTint).frame(width: 24)
                Text(factor.title.text).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Spacer(minLength: Space.small)
                if item.isInseparable { InsightTierPill(tier: .notSeparable) }
            }
            if let first = item.results.first {
                Text(InsightText.sentence(first, factor)).font(.footnote).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
            }
            if item.results.count > 1 {
                Text(tr("Also compared: ", "Auch verglichen: ") + item.results.dropFirst().map(\.metric.title).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Palette.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
