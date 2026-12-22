#if !os(watchOS)
import SwiftUI
import WidgetKit
import HeraCore

// The Home Screen widgets. Shared, so the app can show them on a page for the pictures CI takes: nobody can put a widget on the
// Home Screen of a simulator from a script.

/// One score with its most important reason.
struct SmallFace: View {
    let entry: FaceEntry

    var body: some View {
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
    }
}

/// The three rings, and below them what they mean for today.
struct TodayFace: View {
    let entry: FaceEntry
    let isLarge: Bool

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
                if isLarge { large(snapshot) } else {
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
#endif
