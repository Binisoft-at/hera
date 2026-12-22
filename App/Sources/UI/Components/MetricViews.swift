import SwiftUI
import HeraCore

extension HealthCenter {
    /// Value, usual range and small line of a metric on a day, ready to show.
    func glance(_ metric: MetricID, on day: DayKey) -> MetricGlance {
        MetricGlance(metric, series: self[metric], tile: records[day]?.tiles.first { $0.metric == metric }, on: day)
    }
}

/// One metric as a small card: name, value, a word, and the rail or a small line. Opens the metric's page.
struct MetricTile: View {
    let metric: MetricID
    /// The rail of the Health Monitor instead of the small line.
    var showsRail = false

    @Environment(AppModel.self) private var app

    var body: some View {
        let glance = app.health.glance(metric, on: app.day)
        Button { app.open(.metric(metric)) } label: {
            HStack(alignment: .top, spacing: Space.small) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(metric.title, systemImage: metric.symbol)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(metric.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(glance.valueText)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(glance.value == nil ? Palette.label : Palette.text)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    GlanceNote(glance: glance)
                }
                Spacer(minLength: 0)
                if showsRail {
                    VitalRail(position: glance.range.rail, isUsual: !glance.range.status.isOutside).frame(height: 74)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !showsRail, glance.line.contains(where: { $0 != nil }) {
                    Sparkline(values: glance.line, colors: metric.gradient).frame(width: 60, height: 26).opacity(0.9)
                }
            }
            .padding(Space.medium)
            .frame(maxWidth: .infinity, minHeight: 98, alignment: .topLeading)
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
                Sparkline(values: glance.line, colors: metric.gradient, usual: metric.info.hasUsualRange ? glance.usual : nil)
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
                Text(app.health.isPreparing ? tr("Calculating", "Wird berechnet") : tr("No data", "Keine Daten")).foregroundStyle(Palette.label)
            } else if glance.isOlder, let day = glance.day {
                Text(HeraFormat.relativeDay(day, today: DayKey(Date()))).foregroundStyle(Palette.label)
            } else if let status = glance.status {
                Label(status.title, systemImage: status.symbol).foregroundStyle(status == .normal ? Palette.better : status.isOutside ? Palette.info : Palette.label)
            } else if let usual = glance.usualText {
                Text(usual).foregroundStyle(Palette.label)
            } else {
                Text(verbatim: " ")
            }
        }
        .font(.caption)
        .labelStyle(TightLabelStyle())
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
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(alignment: .center, spacing: Space.medium) {
                        BuddyFace(mood: buddyMood(message: hint), size: 38)
                        Text(hint.lines.first?.text ?? hint.title)
                            .font(.subheadline)
                            .foregroundStyle(Palette.body)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.label).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    if isOpen { details }
                }
                .padding(Space.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
            }
            .pressable()
            .accessibilityHint(tr("Shows a summary of this page", "Zeigt eine Zusammenfassung dieser Seite"))
        }
    }

    @ViewBuilder private var details: some View {
        if let summary = app.buddy.summary(screen) {
            ForEach(Array(summary.lines.enumerated()), id: \.offset) { _, line in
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
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(.rect)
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
            Button { app.open(isSession ? .session(.planned(id: item.id, day: item.day)) : .program(key: item.program)) } label: {
                HStack(spacing: Space.small) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.item.title).font(.subheadline.weight(.medium)).foregroundStyle(isAway ? Palette.label : Palette.text)
                            .strikethrough(item.state == .leftOut || item.state == .skipped)
                        Text([item.timeText, item.reason].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(Palette.label)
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
