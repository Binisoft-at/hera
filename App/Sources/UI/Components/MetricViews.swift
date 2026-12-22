import SwiftUI
import HeraCore

extension HealthCenter {
    /// Value, usual range and small line of a metric on a day, ready to show.
    func glance(_ metric: MetricID, on day: DayKey) -> MetricGlance {
        MetricGlance(metric, series: self[metric], tile: records[day]?.tiles.first { $0.metric == metric }, on: day,
                     hrvKind: records[day]?.recovery.hrvKind)
    }
}

extension AppModel {
    /// The word next to a value. Rows, tiles and the metric's own page all ask here.
    func word(_ glance: MetricGlance) -> MetricGlance.Word? {
        glance.word(on: MetricGaugeCard.scale(for: glance.metric, glance: glance, app: self), isRunning: isToday)
    }
}

extension RangeTone {
    /// Never the only sign: the word and its arrow stand next to it.
    var color: Color {
        switch self {
        case .quiet: Palette.label
        case .usual: Palette.better
        case .favourable: Palette.info
        case .watch: Palette.worse
        }
    }
}

/// One metric as a small card: name, value, a word, and the rail or a small line. Opens the metric's page.
struct MetricTile: View {
    let metric: MetricID
    /// The rail of the Health Monitor instead of the small line.
    var showsRail = false
    /// One more line that says where the value is heading. For values that change over weeks.
    var showsTrend = false

    @Environment(AppModel.self) private var app
    /// Symbols are not all equally high. With one height for the title, the numbers of a row stand on one line.
    @ScaledMetric(relativeTo: .footnote) private var titleHeight: CGFloat = 20

    private static let line = CGSize(width: 60, height: 26)
    private static let height: CGFloat = 104
    static let heightWithTrend: CGFloat = 120

    var body: some View {
        let glance = app.health.glance(metric, on: app.day), hasLine = !showsRail && glance.hasLine
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                // The name has the whole width: "Handgelenktemperatur" doesn't fit beside the rail.
                Label(metric.title, systemImage: metric.symbol)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(metric.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minHeight: titleHeight)
                HStack(alignment: .top, spacing: Space.small) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(glance.valueText)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(glance.value == nil ? Palette.label : Palette.text)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        VStack(alignment: .leading, spacing: 3) {
                            GlanceNote(glance: glance)
                            if showsTrend, let trend = glance.trend { TrendNote(trend: trend) }
                        }
                        // The small line has its own place, so long words don't run into it.
                        .padding(.trailing, hasLine ? Self.line.width + 4 : 0)
                    }
                    Spacer(minLength: 0)
                    if showsRail {
                        VitalRail(position: glance.range.rail, tone: glance.range.tone(metric)).frame(height: 54)
                    }
                }
            }
            // Its own height. Told to fit into the height of the tile, the number would get smaller in one tile and not in the next.
            .fixedSize(horizontal: false, vertical: true)
            .padding(Space.medium)
            // As high as its neighbour in the grid when that one needs two lines.
            .frame(maxWidth: .infinity, minHeight: showsTrend ? Self.heightWithTrend : Self.height, maxHeight: .infinity, alignment: .topLeading)
            // In the corner of the tile, clear of a long value such as "46,1 ml/kg/min".
            .overlay(alignment: .bottomTrailing) {
                if hasLine {
                    Sparkline(values: glance.line, colors: metric.gradient, reference: metric.info.zero, size: Self.line).opacity(0.9).padding(Space.medium)
                }
            }
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .metricMenu(metric)
        .accessibilityElement(children: .combine)
    }
}

/// One metric as a list row with a small line and the usual range behind it. Opens the metric's page.
struct MetricRow: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app

    var body: some View {
        let glance = app.health.glance(metric, on: app.day)
        Button { app.open(.metric(metric)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: metric.symbol, tint: metric.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric.title).font(.subheadline).foregroundStyle(Palette.body)
                    Text(glance.valueText).font(.headline).foregroundStyle(glance.value == nil ? Palette.label : Palette.text).monospacedDigit()
                    GlanceNote(glance: glance)
                }
                Spacer(minLength: Space.small)
                if glance.hasLine {
                    Sparkline(values: glance.line, colors: metric.gradient, usual: metric.info.hasUsualRange ? glance.usual : nil, reference: metric.info.zero)
                }
            }
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .metricMenu(metric)
        .accessibilityElement(children: .combine)
    }
}

/// The small text under a value: a word with its symbol, how old the value is, or what is usual.
struct GlanceNote: View {
    let glance: MetricGlance

    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if glance.value == nil {
                Text(app.health.isPreparing ? tr("Calculating", "Wird berechnet") : nothing).foregroundStyle(Palette.label)
            } else if glance.isOlder, let day = glance.day {
                Text(older(day)).foregroundStyle(Palette.label)
            } else if let word = app.word(glance) {
                label(word).foregroundStyle(word.tone.color).accessibilityElement(children: .ignore).accessibilityLabel(word.spoken)
            } else if let usual = glance.usualText(isRunning: app.isToday) {
                Text(usual).foregroundStyle(Palette.label)
            } else {
                Text(verbatim: " ")
            }
        }
        .font(.caption)
        .labelStyle(TightLabelStyle())
        // Three lines beside the small line of a tile: "Below average · 12 December".
        .lineLimit(3)
        .minimumScaleFactor(0.8)
    }

    /// Beside a line full of values "no data" would be wrong: only this day has none.
    private var nothing: String {
        guard glance.hasLine else { return tr("No data", "Keine Daten") }
        return app.isToday ? tr("No data today", "Heute keine Daten") : tr("No data on this day", "Keine Daten an diesem Tag")
    }

    /// "Good · Yesterday"
    private func older(_ day: DayKey) -> String {
        let date = HeraFormat.relativeDay(day, today: DayKey(Date()))
        guard let word = app.word(glance) else { return date }
        return word.text + " · " + date
    }

    @ViewBuilder private func label(_ word: MetricGlance.Word) -> some View {
        if let symbol = word.symbol { Label(word.text, systemImage: symbol) } else { Text(word.text) }
    }
}

/// "Stable", "Rising" or "Falling" with its arrow. Always grey: whether that is good depends on what the person wants.
struct TrendNote: View {
    let trend: RangeTrend
    /// Which of two numbers it is about, for blood pressure.
    var subject: String?

    private var text: String {
        guard let subject else { return trend.word }
        return subject + ": " + trend.word.lowercased()
    }

    var body: some View {
        Label(text, systemImage: trend.symbol)
            .font(.caption)
            .labelStyle(TightLabelStyle())
            .foregroundStyle(Palette.label)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension View {
    /// Long press or right click on any metric: favourite, ask Hera.
    func metricMenu(_ metric: MetricID) -> some View { modifier(MetricMenu(metric: metric)) }
}

private struct MetricMenu: ViewModifier {
    let metric: MetricID
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.contextMenu {
            Button(app.store.isFavourite(metric) ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Add to favourites", "Zu Favoriten"),
                   systemImage: app.store.isFavourite(metric) ? "star.slash" : "star") { app.store.toggleFavourite(metric) }
            Button(tr("Ask Hera about it", "Hera dazu fragen"), systemImage: "bubble.left.and.text.bubble.right") {
                app.open(.buddy(question: tr("What does my \(metric.title) tell me?", "Was sagt mir mein Wert bei \(metric.title)?")))
            }
        }
    }
}

/// One line from Hera about the page, with her face. Tap it for the summary and questions.
struct BuddyNote: View {
    let screen: BuddyScreen

    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        if let hint = app.buddy.hint(screen) {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                    HStack(alignment: .center, spacing: Space.medium) {
                        BuddyFigure(mood: buddyMood(message: hint), size: 38)
                        Text(hint.lines.first?.text ?? hint.title)
                            .font(.subheadline)
                            .foregroundStyle(Palette.body)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .padding(Space.medium)
                    .contentShape(.rect)
                }
                .pressable()
                .accessibilityHint(isOpen ? tr("Hides the summary", "Blendet die Zusammenfassung aus")
                                   : tr("Shows a summary of this page", "Zeigt eine Zusammenfassung dieser Seite"))
                // Outside the button, because it has buttons of its own.
                if isOpen {
                    VStack(alignment: .leading, spacing: Space.medium) { details(without: hint.lines.first?.text) }
                        .padding([.horizontal, .bottom], Space.medium)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
    }

    /// The summary, without the sentence that already stands at the top.
    @ViewBuilder private func details(without shown: String?) -> some View {
        if let summary = app.buddy.summary(screen) {
            ForEach(Array(summary.lines.filter { $0.text != shown }.enumerated()), id: \.offset) { _, line in
                Label { Text(line.text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: line.symbol).foregroundStyle(Palette.accent) }
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
            }
            if let action = summary.action {
                Button(action.title) { app.buddy.perform(action) }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Palette.accent)
            }
        }
        ForEach(app.buddy.suggestions(screen), id: \.self) { question in
            Button { app.open(.buddy(question: question)) } label: {
                Label(question, systemImage: "bubble.left").font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

/// One item of today's plan: tick it off, or open its session.
struct PlanRow: View {
    let item: PlannedItem

    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: Space.medium) {
            if isOffer {
                Image(systemName: item.item.kind.symbol)
                    .font(.body)
                    .foregroundStyle(Palette.label)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
            } else {
                tick
            }
            Button { app.open(isSession ? .session(.planned(id: item.id, day: item.day)) : .program(key: item.program)) } label: {
                HStack(spacing: Space.small) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.item.title).font(.subheadline.weight(.medium)).foregroundStyle(isAway ? Palette.label : Palette.text)
                            .strikethrough(item.state == .leftOut || item.state == .skipped)
                        Text(details).font(.footnote).foregroundStyle(Palette.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    if isSession, !isAway { Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Palette.accent) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: 48)
    }

    private var tick: some View {
        Button { withAnimation(.snappy) { app.store.toggle(item) } } label: {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(item.state == .done ? Palette.better : Palette.label)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isAway)
        .sensoryFeedback(.success, trigger: item.state == .done) { _, new in new }
        .accessibilityLabel(item.state == .done ? tr("Done", "Erledigt") : tr("Mark as done", "Als erledigt markieren"))
    }

    /// "13:45", "07:30 · optional". An optional item isn't part of "2 of 6 done", so it says what it is.
    private var details: String {
        let kind = isOffer ? item.item.kind.title : item.item.isOptional ? tr("optional", "freiwillig") : nil
        return [item.timeText, kind, item.reason].compactMap { $0 }.joined(separator: " · ")
    }

    /// Reminders and things to read are nothing to tick off, and "2 of 6 done" leaves them out.
    private var isOffer: Bool { !item.item.kind.counts && item.mark == nil }
    private var isSession: Bool { item.item.kind == .session }
    private var isAway: Bool { if case .moved = item.state { true } else { item.state == .leftOut } }
    private var symbol: String {
        switch item.state {
        case .done: "checkmark.circle.fill"
        case .partly: "circle.lefthalf.filled"
        case .skipped: "xmark.circle"
        case .leftOut: "minus.circle"
        case .moved: "arrow.right.circle"
        case .open: "circle"
        }
    }
}
