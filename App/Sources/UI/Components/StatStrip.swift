import SwiftUI
import HeraCore

/// Small numbers side by side, each with its sign in front. A stat with a metric opens its page.
struct StatStrip: View {
    let stats: [Stat]
    var minimumWidth: CGFloat = 92
    /// The colour of the dot of "now", the one of its chart.
    var nowTint: Color?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The columns get wider with the text, so there are fewer of them and no number is cut off.
    @ScaledMetric(relativeTo: .title3) private var growth: CGFloat = 1

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(minimumWidth * max(growth, 1), 240)), spacing: Space.medium, alignment: .topLeading)],
                  alignment: .leading, spacing: Space.large) {
            ForEach(stats) { stat in
                if let metric = stat.metric {
                    Button { app.open(.metric(metric)) } label: { cell(stat) }.buttonStyle(.plain)
                } else {
                    cell(stat)
                }
            }
        }
    }

    private func cell(_ stat: Stat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if typeSize.isAccessibilitySize {
                mark(stat.sign)
                number(stat)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    mark(stat.sign)
                    number(stat)
                }
            }
            if let detail = stat.detail {
                Text(detail).font(.caption2).foregroundStyle(Palette.label).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stat.spoken)
    }

    @ViewBuilder private func mark(_ sign: StatSign) -> some View {
        if sign == .now {
            // A full-size dot would be louder than the number.
            sign.inline.font(.caption2).foregroundStyle(nowTint ?? Palette.label)
        } else {
            StatMark(sign: sign).font(.footnote.weight(.medium)).lineLimit(1).fixedSize()
        }
    }

    private func number(_ stat: Stat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(stat.value)
                .font(.title3.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(Palette.text)
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if stat.metric != nil { OpensPage() }
        }
    }
}

/// How far a value is from the usual one, or from the time before: arrow and number, or only "=". Grey, because an arrow is no judgement.
/// The font comes from outside.
struct DeltaLabel: View {
    let delta: MetricDelta

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Image(systemName: delta.symbol).imageScale(.small).fontWeight(.semibold)
            if !delta.text.isEmpty { Text(HeraFormat.withoutSign(delta.text)).monospacedDigit().lineLimit(1) }
        }
        .foregroundStyle(Palette.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(delta.spoken)
    }
}

/// The usual value next to today's: the green line and the number. The font comes from outside.
struct UsualNote: View {
    let glance: MetricGlance
    let isRunning: Bool

    var body: some View {
        if let value = glance.usualValue(isRunning: isRunning) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                StatMark(sign: .usual).imageScale(.small)
                Text(value).foregroundStyle(Palette.label).monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glance.usualText(isRunning: isRunning) ?? value)
        }
    }
}

/// Text with signs in it. VoiceOver hears the words.
struct ShortText: View {
    private let text: String
    private let spoken: String

    init(_ text: String, spoken: String? = nil) {
        self.text = text
        self.spoken = spoken ?? HeraFormat.spoken(text)
    }

    var body: some View { Text(text).accessibilityLabel(spoken) }
}
