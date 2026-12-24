import SwiftUI
import HeraCore

/// Small numbers side by side, each with its sign.
struct StatStrip: View {
    let stats: [Stat]
    var minimumWidth: CGFloat = 92
    /// The colour of the dot of "now", the one of its chart.
    var nowTint: Color?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), alignment: .leading)], alignment: .leading, spacing: Space.small) {
            ForEach(stats) { stat in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    StatMark(sign: stat.sign).foregroundStyle(stat.sign == .now ? nowTint ?? Palette.label : Palette.label)
                    Text(stat.value).foregroundStyle(Palette.text)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stat.spoken)
            }
        }
    }
}

/// How far a value is from the usual one, or from the time before.
struct DeltaLabel: View {
    let delta: MetricDelta

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: delta.symbol)
            Text(delta.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(delta.spoken)
    }
}

/// The usual value next to today's.
struct UsualNote: View {
    let glance: MetricGlance
    let isRunning: Bool

    var body: some View {
        if let value = glance.usualValue(isRunning: isRunning) {
            HStack(spacing: 4) {
                StatMark(sign: .usual)
                Text(value)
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
