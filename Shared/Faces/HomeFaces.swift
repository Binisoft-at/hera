#if !os(watchOS)
import SwiftUI
import WidgetKit
import HeraCore

// The Home Screen widgets. Shared, so the app can show them on a page for the pictures CI takes: nobody can put a widget on the
// Home Screen of a simulator from a script. A small one has 123 to 138 points inside, depending on the iPhone, so the texts take what
// they need and the rings what is left.

/// One score with its word and its most important reason.
struct SmallFace: View {
    let entry: FaceEntry

    var body: some View {
        let result = entry.result(entry.kind)
        VStack(alignment: .leading, spacing: 5) {
            Label(entry.kind.title, systemImage: entry.kind.symbol)
                .font(.caption.weight(.semibold)).foregroundStyle(entry.kind.ink).lineLimit(1).widgetAccentable().accessibilityHidden(true)
            StillRing(result: result).frame(minHeight: 40, maxHeight: 76).frame(maxWidth: .infinity, maxHeight: .infinity)
            texts(result).layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .privacySensitive()
        .widgetURL(FaceLink.url(entry.kind))
    }

    @ViewBuilder private func texts(_ result: ScoreResult) -> some View {
        if entry.isCurrent {
            let word = entry.word(entry.kind)
            VStack(alignment: .leading, spacing: 1) {
                if !word.isEmpty { Text(word).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text) }
                details(result.state).font(.caption2).foregroundStyle(Palette.label)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else {
            OpenHera(font: .caption2)
        }
    }

    /// The name of the reason above its value.
    @ViewBuilder private func details(_ state: ScoreState) -> some View {
        if let first = reason(state) {
            Text(first.title)
            Text(first.detail)
        } else if let note = state.note {
            Text(note).lineLimit(2)
        }
    }

    /// While Hera is still learning, that is more important than any reason.
    private func reason(_ state: ScoreState) -> HeraSnapshot.Reason? {
        if case .calibrating = state { return nil }
        return entry.snapshot?.score(entry.kind)?.reasons.first
    }
}

/// The three rings with their words, and below them what they mean for today.
struct TodayFace: View {
    let entry: FaceEntry
    let isLarge: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: isLarge ? 12 : 8) {
            HStack(alignment: .top, spacing: 4) {
                ForEach([ScoreKind.strain, .recovery, .sleep]) { kind in
                    if let url = FaceLink.url(kind) { Link(destination: url) { column(kind) } }
                }
            }
            if entry.isCurrent, let snapshot = entry.snapshot {
                if isLarge {
                    large(snapshot).layoutPriority(1)
                } else {
                    Text(snapshot.insight(upTo: 95)).font(.caption).foregroundStyle(Palette.body).lineLimit(2).layoutPriority(1)
                }
            } else {
                OpenHera(font: .footnote).frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .privacySensitive()
        .widgetURL(URL(string: "hera://home"))
    }

    private func column(_ kind: ScoreKind) -> some View {
        let word = entry.word(kind)
        return VStack(spacing: 3) {
            StillRing(result: entry.result(kind)).frame(minHeight: 40, maxHeight: isLarge ? 84 : 64)
            VStack(spacing: 0) {
                Text(kind.title).font((isLarge ? Font.footnote : .caption2).weight(.semibold)).foregroundStyle(Palette.text).accessibilityHidden(true)
                if !word.isEmpty { Text(word).font(isLarge ? Font.caption : .caption2).foregroundStyle(kind.ink) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .layoutPriority(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func large(_ snapshot: HeraSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(snapshot.headline).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                Text(snapshot.insight(upTo: 130)).font(.footnote).foregroundStyle(Palette.body).lineLimit(3)
            }
            Divider()
            if let energy = entry.result(.energy).value {
                HStack {
                    Label(ScoreKind.energy.title, systemImage: ScoreKind.energy.symbol).foregroundStyle(ScoreKind.energy.ink).widgetAccentable()
                    Gauge(value: energy, in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity).tint(Gradient(colors: ScoreKind.energy.gradient)).accessibilityHidden(true)
                    Text(ScoreKind.energy.metric.text(energy)).foregroundStyle(Palette.text).monospacedDigit()
                }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            if snapshot.plan.isEmpty {
                ForEach([ScoreKind.recovery, .sleep, .strain]) { kind in reason(kind, in: snapshot) }
            } else {
                ForEach(snapshot.planAhead(at: entry.date).prefix(3)) { item in row(item) }
            }
        }
    }

    private func row(_ item: HeraSnapshot.PlanItem) -> some View {
        HStack {
            Image(systemName: item.isDone ? "checkmark.circle.fill" : item.symbol)
                .frame(width: 20).foregroundStyle(item.isDone ? Palette.better : Palette.accent).widgetAccentable()
                .accessibilityLabel(item.isDone ? tr("Done", "Erledigt") : "")
            Text(item.title).foregroundStyle(item.isDone ? Palette.label : Palette.body)
            Spacer(minLength: 8)
            if let time = item.time { Text(ClockTime(time).text).foregroundStyle(Palette.label).monospacedDigit() }
        }
        .font(.footnote)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// Without a plan there is room for what stands behind each ring.
    @ViewBuilder private func reason(_ kind: ScoreKind, in snapshot: HeraSnapshot) -> some View {
        if let reason = snapshot.score(kind)?.reasons.first {
            HStack {
                Image(systemName: kind.symbol).frame(width: 20).foregroundStyle(kind.ink).widgetAccentable().accessibilityLabel(kind.title)
                Text(reason.title).foregroundStyle(Palette.body)
                Spacer(minLength: 8)
                Text(reason.detail).foregroundStyle(Palette.label).monospacedDigit()
            }
            .font(.footnote)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Nothing from today yet: before the first start, after midnight, or when the health data were deleted.
private struct OpenHera: View {
    let font: Font

    var body: some View {
        Text(tr("Open Hera for today's numbers", "Öffne Hera für die Werte von heute")).font(font).foregroundStyle(Palette.label).lineLimit(2)
    }
}

/// `ScoreRing` without movement: widgets are pictures. As large as the place it gets.
private struct StillRing: View {
    @Environment(\.widgetRenderingMode) private var mode
    let result: ScoreResult

    var body: some View {
        GeometryReader { space in ring(min(space.size.width, space.size.height)) }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(result.kind.title)
            .accessibilityValue(result.kind.metric.text(result.value))
    }

    private func ring(_ size: CGFloat) -> some View {
        let line = size * 0.115
        return ZStack {
            // On a tinted or clear Home Screen every colour becomes white and only the opacity is left.
            Circle().inset(by: line / 2).stroke(Palette.track, lineWidth: line).opacity(mode == .fullColor ? 1 : 0.25)
            if let value = result.value, result.state.hasNumber {
                Circle().inset(by: line / 2).trim(from: 0, to: max(0.004, min(1, value / 100)))
                    .stroke(result.kind.ringGradient(filled: value / 100), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            Text(result.rounded.map(String.init) ?? "–").font(.system(size: size * 0.32, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text)
        }
        .frame(width: size, height: size)
    }
}
#endif
