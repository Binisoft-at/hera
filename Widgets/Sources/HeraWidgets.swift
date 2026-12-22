import SwiftUI
import WidgetKit
import HeraCore

/// Home and Lock Screen widgets. They only show the snapshot the app wrote.
@main
struct HeraWidgets: WidgetBundle {
    // The names in the widget gallery are needed before any timeline.
    init() { _ = WidgetBridge.read() }

    var body: some Widget {
        TodayWidget()
        ScoreWidget()
        LockOverviewWidget()
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraToday", provider: OverviewProvider()) { entry in
            TodayWidgetView(entry: entry).containerBackground(Palette.card, for: .widget)
        }
        .configurationDisplayName(tr("Today", "Heute"))
        .description(tr("Strain, recovery and sleep, and what they mean for today.", "Belastung, Erholung und Schlaf, und was sie für heute bedeuten."))
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct ScoreWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HeraScore", intent: FaceIntent.self, provider: FaceProvider()) { entry in
            ScoreWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("One Score", "Ein Score"))
        .description(tr("One score with its most important reason.", "Ein Score mit seinem wichtigsten Grund."))
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct LockOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HeraLock", provider: OverviewProvider()) { entry in
            LockOverviewView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(tr("Hera Today", "Hera heute"))
        .description(tr("Recovery, strain and sleep.", "Erholung, Belastung und Schlaf."))
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

private struct LockOverviewView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryInline { InlineFace(entry: entry) } else { RectangularFace(entry: entry) }
    }
}

private struct ScoreWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        if family == .accessoryCircular {
            CircularFace(entry: entry).containerBackground(.clear, for: .widget)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(entry.kind.title, systemImage: entry.kind.symbol).font(.caption.weight(.semibold)).foregroundStyle(entry.kind.ink)
                    Spacer()
                }
                StillRing(result: entry.result(entry.kind), size: 72, lineWidth: 8).frame(maxWidth: .infinity)
                if entry.isCurrent, let score = entry.snapshot?.score(entry.kind) {
                    Text(score.reasons.first.map { "\($0.title): \($0.detail)" } ?? score.word)
                        .font(.caption2).foregroundStyle(Palette.label).lineLimit(2)
                } else {
                    Text(tr("Open Hera", "Hera öffnen")).font(.caption2).foregroundStyle(Palette.label)
                }
            }
            .privacySensitive()
            .widgetURL(FaceLink.url(entry.kind))
            .containerBackground(Palette.card, for: .widget)
        }
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FaceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ForEach([ScoreKind.strain, .recovery, .sleep]) { kind in
                    if let url = FaceLink.url(kind) {
                        Link(destination: url) {
                            VStack(spacing: 4) {
                                StillRing(result: entry.result(kind), size: 62, lineWidth: 7)
                                Text(kind.title).font(.caption2.weight(.medium)).foregroundStyle(kind.ink)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            if entry.isCurrent, let snapshot = entry.snapshot {
                if family == .systemLarge { large(snapshot) } else {
                    Text(snapshot.headline).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                }
            } else {
                Text(tr("Open Hera for today's numbers", "Öffne Hera für die Werte von heute")).font(.footnote).foregroundStyle(Palette.label)
            }
        }
        .privacySensitive()
        .widgetURL(URL(string: "hera://home"))
    }

    private func large(_ snapshot: HeraSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(snapshot.headline).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
            Text(snapshot.insight).font(.footnote).foregroundStyle(Palette.body).lineLimit(3)
            Divider()
            HStack {
                Label(ScoreKind.energy.title, systemImage: ScoreKind.energy.symbol).foregroundStyle(ScoreKind.energy.ink)
                Gauge(value: entry.result(.energy).value ?? 0, in: 0...100) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity).tint(Gradient(colors: ScoreKind.energy.gradient))
                Text(ScoreKind.energy.metric.text(entry.result(.energy).value)).foregroundStyle(Palette.text).monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            ForEach(snapshot.plan.prefix(3)) { item in
                HStack {
                    Image(systemName: item.isDone ? "checkmark.circle.fill" : item.symbol).foregroundStyle(item.isDone ? Palette.better : Palette.accent)
                    Text(item.title).foregroundStyle(Palette.body).lineLimit(1)
                    Spacer()
                    if let time = item.time { Text(ClockTime(time).text).foregroundStyle(Palette.label).monospacedDigit() }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
        }
    }
}

/// `ScoreRing` without movement: widgets are pictures.
private struct StillRing: View {
    @Environment(\.widgetRenderingMode) private var mode
    let result: ScoreResult
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            // On a tinted or clear Home Screen every colour becomes white and only the opacity is left.
            Circle().inset(by: lineWidth / 2).stroke(Palette.track, lineWidth: lineWidth).opacity(mode == .fullColor ? 1 : 0.25)
            if let value = result.value, result.state.hasNumber {
                Circle().inset(by: lineWidth / 2).trim(from: 0, to: max(0.004, min(1, value / 100)))
                    .stroke(result.kind.ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            Text(result.rounded.map(String.init) ?? "–").font(.system(size: size * 0.32, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(result.kind.title)
        .accessibilityValue(result.kind.metric.text(result.value))
    }
}
