#if !os(watchOS)
import SwiftUI
import WidgetKit
import HeraCore

// The Home Screen widgets. Shared, so the app can show them on a page for the pictures CI takes: nobody can put a widget on the
// Home Screen of a simulator from a script. A small one has 123 to 138 points inside, depending on the iPhone, so the texts take what
// they need and the rings what is left.
//
// Each has three states: today's numbers; the last ones, paler and with their day; or nothing at all. Only the last one may show Hera.

/// One score with its word and its most important reason.
struct SmallFace: View {
    let entry: FaceEntry

    var body: some View {
        let content = entry.content([entry.kind])
        VStack(alignment: .leading, spacing: 5) {
            Label(entry.kind.title, systemImage: entry.kind.symbol)
                .font(.caption.weight(.semibold)).foregroundStyle(entry.kind.ink).lineLimit(1).widgetAccentable().accessibilityHidden(content != .nothing)
            switch content {
            case .today:
                ring(isOlder: false)
                today(entry.result(entry.kind)).layoutPriority(1)
            case .older(let age):
                ring(isOlder: true)
                Text(FaceText.asOf(age)).font(.caption2).foregroundStyle(Palette.label).lineLimit(2).minimumScaleFactor(0.8).layoutPriority(1)
            case .nothing:
                Spacer(minLength: 0)
                OpenHera(entry: entry, height: 40, isStacked: true).layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .privacySensitive(content != .nothing)
        .widgetURL(content == .nothing ? FaceLink.home : FaceLink.url(entry.kind))
    }

    private func ring(isOlder: Bool) -> some View {
        StillRing(result: entry.lastResult(entry.kind), isOlder: isOlder, isAbout: entry.isAbout(entry.kind))
            .frame(minHeight: 40, maxHeight: 76)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func today(_ result: ScoreResult) -> some View {
        let word = entry.word(entry.kind)
        return VStack(alignment: .leading, spacing: 1) {
            if !word.isEmpty { Text(word).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text) }
            details(result.state, isAbout: entry.isAbout(entry.kind)).font(.caption2).foregroundStyle(Palette.label)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// The name of the reason above its value.
    @ViewBuilder private func details(_ state: ScoreState, isAbout: Bool) -> some View {
        if isAbout {
            Text(AboutText.note).accessibilityHidden(true)
        } else if let first = reason(state) {
            Text(first.title)
            Text(first.detail)
        } else if let note = state.note {
            Text(note).lineLimit(2).accessibilityLabel(state.spokenNote ?? note)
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
    private static let kinds: [ScoreKind] = [.strain, .recovery, .sleep]

    var body: some View {
        let content = entry.content(Self.kinds)
        VStack(alignment: .leading, spacing: isLarge ? (content == .today ? Space.medium : Space.large) : Space.small) {
            if content == .nothing {
                OpenHera(entry: entry, height: isLarge ? 88 : 48, isStacked: isLarge, isCentred: isLarge)
            } else {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(Self.kinds) { kind in
                        if let url = FaceLink.url(kind) { Link(destination: url) { column(kind, isOlder: content != .today) } }
                    }
                }
                texts(content).layoutPriority(1)
            }
        }
        // Only today's texts and plan fill the large one. Older numbers and Hera stand in the middle of it, not above an empty half.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLarge && content == .today ? .topLeading : .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .privacySensitive(content != .nothing)
        .widgetURL(FaceLink.home)
    }

    @ViewBuilder private func texts(_ content: FaceEntry.Content) -> some View {
        if let snapshot = entry.snapshot {
            switch content {
            case .today where isLarge:
                large(snapshot)
            case .today:
                Text(snapshot.insight(upTo: 95)).font(.caption).foregroundStyle(Palette.body).lineLimit(2)
            case .older(let age):
                VStack(alignment: .leading, spacing: isLarge ? Space.medium : 1) {
                    VStack(alignment: .leading, spacing: isLarge ? 3 : 1) {
                        Text(FaceText.asOf(age)).font((isLarge ? Font.subheadline : .caption).weight(.semibold)).foregroundStyle(Palette.text)
                        Text(FaceText.openForToday).font(isLarge ? Font.footnote : .caption).foregroundStyle(Palette.body)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    if isLarge {
                        Divider()
                        reasons(snapshot)
                    }
                }
            case .nothing:
                EmptyView()
            }
        }
    }

    private func column(_ kind: ScoreKind, isOlder: Bool) -> some View {
        // Yesterday's "ready for more" is no advice for today.
        let word = entry.word(kind)
        return VStack(spacing: 3) {
            StillRing(result: entry.lastResult(kind), isOlder: isOlder, isAbout: entry.isAbout(kind)).frame(minHeight: 40, maxHeight: isLarge ? 84 : 64)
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
                    // As wide as the symbols of the rows below, so that all the words start at one edge.
                    Image(systemName: ScoreKind.energy.symbol).frame(width: 20).foregroundStyle(ScoreKind.energy.ink).widgetAccentable().accessibilityHidden(true)
                    Text(ScoreKind.energy.title).foregroundStyle(ScoreKind.energy.ink).widgetAccentable()
                    Gauge(value: energy, in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryLinearCapacity).tint(Gradient(colors: ScoreKind.energy.gradient)).accessibilityHidden(true)
                    Text(ScoreKind.energy.metric.text(energy)).foregroundStyle(Palette.text).monospacedDigit()
                }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            if snapshot.plan.isEmpty {
                reasons(snapshot)
            } else {
                ForEach(snapshot.planAhead(at: entry.date).prefix(3)) { item in row(item) }
            }
        }
    }

    private func row(_ item: HeraSnapshot.PlanItem) -> some View {
        HStack {
            Image(systemName: item.isDone ? "checkmark.circle.fill" : item.symbol)
                .frame(width: 20).foregroundStyle(item.isDone ? Palette.better : Palette.label).widgetAccentable()
                .accessibilityLabel(item.isDone ? tr("Done", "Erledigt") : "")
            Text(item.title).foregroundStyle(item.isDone ? Palette.label : Palette.body)
            Spacer(minLength: Space.small)
            if let time = item.time { Text(ClockTime(time).text).foregroundStyle(Palette.label).monospacedDigit() }
        }
        .font(.footnote)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// Without a plan there is room for what stands behind each ring.
    private func reasons(_ snapshot: HeraSnapshot) -> some View {
        ForEach([ScoreKind.recovery, .sleep, .strain]) { kind in reason(kind, in: snapshot) }
    }

    @ViewBuilder private func reason(_ kind: ScoreKind, in snapshot: HeraSnapshot) -> some View {
        if let reason = snapshot.score(kind)?.reasons.first {
            HStack {
                Image(systemName: kind.symbol).frame(width: 20).foregroundStyle(kind.ink).widgetAccentable().accessibilityLabel(kind.title)
                Text(reason.title).foregroundStyle(Palette.body)
                Spacer(minLength: Space.small)
                Text(reason.detail).foregroundStyle(Palette.label).monospacedDigit()
            }
            .font(.footnote)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Nothing to show: before the first start, or after midnight where only energy or stress would stand.
private struct OpenHera: View {
    let entry: FaceEntry
    let height: CGFloat
    /// The picture above the words instead of next to them.
    let isStacked: Bool
    /// In the middle, where there is a lot of room around her.
    var isCentred = false

    var body: some View {
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: isCentred ? .center : .leading, spacing: isCentred ? Space.medium : 6))
            : AnyLayout(HStackLayout(spacing: Space.large))
        layout {
            if entry.snapshot == nil {
                // A still picture and not `BuddyFigure`, because nothing moves or waits in a widget. On a tinted Home Screen she turns grey with everything else.
                Image("hera_avatar_\(BuddyMood.idle.rawValue)")
                    .resizable()
                    .widgetAccentedRenderingMode(.desaturated)
                    .scaledToFit()
                    .frame(minWidth: 24, maxWidth: height, minHeight: 24, maxHeight: height, alignment: .leading)
                    .accessibilityHidden(true)
            }
            VStack(alignment: isCentred ? .center : .leading, spacing: isCentred ? 3 : 1) {
                Text(FaceText.openHera).font((isCentred ? Font.subheadline : .footnote).weight(.semibold)).foregroundStyle(Palette.text)
                Text(FaceText.thenNumbers).font(isCentred ? Font.footnote : .caption2).foregroundStyle(Palette.label).lineLimit(3)
            }
            .multilineTextAlignment(isCentred ? .center : .leading)
            .minimumScaleFactor(0.85)
            .layoutPriority(1)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: isCentred ? .infinity : nil)
    }
}

/// `ScoreRing` without movement: widgets are pictures. As large as the place it gets.
private struct StillRing: View {
    @Environment(\.widgetRenderingMode) private var mode
    let result: ScoreResult
    /// From an earlier day: paler, so nobody takes it for today's at a glance.
    let isOlder: Bool
    /// The night may not be over: "≈" before the number, as on every other face.
    let isAbout: Bool

    private var isLearning: Bool {
        switch result.state {
        case .tooEarly, .calibrating: true
        default: false
        }
    }

    var body: some View {
        GeometryReader { space in ring(min(space.size.width, space.size.height)) }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(result.kind.title)
            .accessibilityValue(FaceText.spoken(result, isAbout: isAbout))
    }

    private func ring(_ size: CGFloat) -> some View {
        let line = size * 0.107
        return ZStack {
            // On a tinted or clear Home Screen every colour becomes white and only the opacity is left.
            Circle().inset(by: line / 2)
                .stroke(Palette.track, style: StrokeStyle(lineWidth: line, dash: isLearning ? [3, 5] : []))
                .opacity(mode == .fullColor ? 1 : 0.25)
            if let value = result.value, result.state.hasNumber {
                Circle().inset(by: line / 2).trim(from: 0, to: max(0.004, min(1, value / 100)))
                    .stroke(result.kind.ringGradient(filled: value / 100), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .opacity(isOlder ? 0.45 : 1)
                    .widgetAccentable()
            }
            number(size)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private func number(_ size: CGFloat) -> some View {
        if let rounded = result.rounded, result.state.hasNumber {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if isAbout { Text(verbatim: "≈").font(.system(size: size * 0.29, weight: .semibold, design: .rounded)).foregroundStyle(Palette.label) }
                Text(verbatim: "\(rounded)").font(.system(size: size * 0.29, weight: .semibold, design: .rounded)).monospacedDigit()
                if !isAbout, !result.kind.metric.info.unit.en.isEmpty { Text(verbatim: "%").font(.system(size: size * 0.16, weight: .medium, design: .rounded)) }
            }
            .foregroundStyle(isOlder ? Palette.label : Palette.text)
        } else if case .tooEarly(let have, let need) = result.state {
            Text(verbatim: "\(have)/\(need)").font(.system(size: size * 0.24, weight: .semibold, design: .rounded)).foregroundStyle(Palette.label)
        } else {
            Text(verbatim: "–").font(.system(size: size * 0.3, weight: .semibold, design: .rounded)).foregroundStyle(Palette.label)
        }
    }
}
#endif
