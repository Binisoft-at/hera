import SwiftUI
import HeraCore

/// The ring for a score. The state is always visible: a dashed track means "still learning", an open end "today isn't over",
/// a dash instead of a number "no data".
struct ScoreRing: View {
    let score: ScoreResult
    var size: CGFloat = 84
    var lineWidth: CGFloat = 9
    /// Today's target zone for strain, 0…100.
    var target: ClosedRange<Double>?
    var showsNumber = true
    /// The number may still move: "≈" before it, and no glow.
    var isAbout = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    private var percent: Double { score.value ?? 0 }
    private var isLearning: Bool {
        switch score.state {
        case .tooEarly, .calibrating: true
        default: false
        }
    }

    var body: some View {
        ZStack {
            track
            if let target { targetArc(target) }
            if score.state.hasNumber { fill }
            if showsNumber { number }
        }
        .frame(width: size, height: size)
        .onAppear { animate(to: percent) }
        .onChange(of: percent) { _, new in animate(to: new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.kind.title)
        .accessibilityValue(isAbout && score.state.hasNumber ? AboutText.spoken(score.kind.metric.text(score.value)) : spokenValue)
    }

    private func animate(to value: Double) {
        guard !reduceMotion else { shown = value; return }
        withAnimation(.smooth(duration: 0.8)) { shown = value }
    }

    private var track: some View {
        Circle()
            .inset(by: lineWidth / 2)
            .stroke(Palette.track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, dash: isLearning ? [3, 5] : []))
    }

    private var fill: some View {
        // A value under 2 % still shows a dot, so "1 %" doesn't look like nothing.
        Circle()
            .inset(by: lineWidth / 2)
            .trim(from: 0, to: max(0.004, min(1, shown / 100)))
            .stroke(score.kind.ringGradient(filled: percent / 100), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .shadow(color: isAbout || score.state == .provisional ? .clear : score.kind.gradient[1].opacity(0.35), radius: lineWidth * 0.5)
    }

    private func targetArc(_ range: ClosedRange<Double>) -> some View {
        Circle()
            .inset(by: lineWidth / 2)
            .trim(from: max(0, range.lowerBound / 100), to: min(1, range.upperBound / 100))
            // The first colour of the ring was hardly there on the light track.
            .stroke(score.kind.ink.opacity(0.6), style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, dash: [2, 2]))
            .rotationEffect(.degrees(-90))
    }

    @ViewBuilder private var number: some View {
        switch score.state {
        case .tooEarly(let have, let need):
            Text(verbatim: "\(have)/\(need)")
                .font(.system(size: size * 0.24, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.label)
        case .noData:
            Text(verbatim: "–")
                .font(.system(size: size * 0.3, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.label)
        default:
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if isAbout { Text(verbatim: "≈").font(.system(size: size * 0.29, weight: .semibold, design: .rounded)).foregroundStyle(Palette.label) }
                Text(verbatim: "\(score.rounded ?? 0)")
                    .font(.system(size: size * 0.29, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if !isAbout, !score.kind.metric.info.unit.en.isEmpty {
                    Text(verbatim: "%").font(.system(size: size * 0.16, weight: .medium, design: .rounded))
                }
            }
            .foregroundStyle(Palette.text)
        }
    }

    private var spokenValue: String {
        switch score.state {
        case .tooEarly(let have, let need): tr("\(have) of \(need) nights", "\(have) von \(need) Nächten")
        case .noData(let reason): reason.text
        case .calibrating: score.kind.metric.text(score.value) + ", " + tr("still learning", "lernt noch")
        case .provisional: score.kind.metric.text(score.value) + ", " + tr("so far today", "bis jetzt")
        default: score.kind.metric.text(score.value)
        }
    }
}

/// What is said about a number that may still move, because the night might not be over.
enum AboutText {
    /// Under the word of a score.
    static var note: String { tr("≈ for now", "≈ vorläufig") }
    static func spoken(_ value: String) -> String {
        tr("about \(value), the night may not be over", "ungefähr \(value), die Nacht ist vielleicht noch nicht vorbei")
    }
}

extension ScoreState {
    /// The short line under a ring. nil when everything is fine.
    var note: String? {
        switch self {
        case .ready: nil
        case .provisional: tr("so far", "bis jetzt")
        case .tooEarly(let have, let need): tr("\(have)/\(need) nights", "\(have)/\(need) Nächte")
        case .calibrating(let have, let need): tr("learning \(have)/\(need)", "lernt \(have)/\(need)")
        case .partial: tr("some data missing", "Daten fehlen")
        case .noData(let reason): reason.text
        }
    }

    /// The same for VoiceOver, which would read "3/7" as a fraction.
    var spokenNote: String? {
        if case .tooEarly(let have, let need) = self { return tr("\(have) of \(need) nights", "\(have) von \(need) Nächten") }
        return note
    }
}
