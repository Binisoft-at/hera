import SwiftUI
import HeraCore

/// The night as steps: awake on top, deep sleep at the bottom. The names have a column of their own, so they never lie on the bars,
/// and the rows grow with the text.
struct HypnogramChart: View {
    struct Part: Identifiable {
        let start: Date
        let end: Date
        let stage: SleepStageKind
        var id: Date { start }
    }

    let parts: [Part]
    /// Where the night was slept.
    var timeZone = TimeZone.current
    /// How long each stage was, for VoiceOver. It comes with the night, so it is the same number as in the rows below.
    var amounts: String?

    /// Height of a small line of text, so the rows grow with it.
    @ScaledMetric(relativeTo: .caption2) private var textHeight: CGFloat = 16

    private static let barHeight: CGFloat = 22
    private var laneHeight: CGFloat { max(31, textHeight) }

    /// Every colour has at least 3 : 1 on a card, in light and in dark. Being awake is no kind of sleep and nothing bad: it stays grey.
    static func color(_ stage: SleepStageKind) -> Color {
        switch stage {
        case .awake: Palette.control
        case .rem: ScoreKind.stress.gradient[1]
        case .core, .unspecified: ScoreKind.sleep.gradient[0].mix(with: ScoreKind.sleep.ink, by: 0.4)
        case .deep: ScoreKind.sleep.gradient[1]
        case .inBed: Palette.track
        }
    }

    var body: some View {
        let shown = parts.filter { $0.stage != .inBed && $0.end > $0.start }
        if let from = shown.map(\.start).min(), let to = shown.map(\.end).max() {
            let hours = hours(from, to), stages = stages(shown)
            // The names take what they need and the night gets all the rest.
            HStack(alignment: .top, spacing: Space.small) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(stages, id: \.self) { stage in
                        Text(stage.title).font(.caption2).foregroundStyle(Palette.label).frame(height: laneHeight)
                    }
                }
                .fixedSize()
                VStack(spacing: 0) {
                    ForEach(stages, id: \.self) { stage in
                        lane(shown.filter { row($0.stage, shown) == stage }, hours, from, to)
                    }
                    clock(hours, from, to)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Sleep stages through the night", "Schlafphasen in der Nacht"))
            .accessibilityValue([tr("From \(time(from)) to \(time(to))", "Von \(time(from)) bis \(time(to))"), amounts].compactMap { $0 }.joined(separator: ". "))
        }
    }

    // MARK: Rows

    /// Without stages there is only asleep and awake.
    private func hasStages(_ shown: [Part]) -> Bool { shown.contains { $0.stage != .awake && $0.stage != .unspecified } }

    private func stages(_ shown: [Part]) -> [SleepStageKind] { hasStages(shown) ? [.awake, .rem, .core, .deep] : [.awake, .unspecified] }

    private func row(_ stage: SleepStageKind, _ shown: [Part]) -> SleepStageKind { stage == .unspecified && hasStages(shown) ? .core : stage }

    private func lane(_ parts: [Part], _ hours: [Date], _ from: Date, _ to: Date) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                ForEach(named(hours, from, to, width), id: \.self) { hour in
                    Rectangle().fill(Palette.hairline).frame(width: 1).offset(x: width * share(hour, from, to))
                }
                ForEach(parts) { part in
                    let start = width * share(part.start, from, to), end = width * share(part.end, from, to)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Self.color(part.stage))
                        .frame(width: max(2, end - start), height: Self.barHeight)
                        .offset(x: start)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: laneHeight)
    }

    // MARK: Time

    private func share(_ date: Date, _ from: Date, _ to: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(from) / max(to.timeIntervalSince(from), 1))
    }

    private func time(_ date: Date) -> String { ClockTime(date, timeZone: timeZone).text }

    /// Full hours, every second one in a normal night.
    private func hours(_ from: Date, _ to: Date) -> [Date] {
        let step = to.timeIntervalSince(from) > 5 * 3_600 ? 2 : 1
        let first = from.addingTimeInterval(Double((60 - ClockTime(from, timeZone: timeZone).minutes % 60) % 60) * 60)
        return stride(from: first, through: to, by: 3_600).filter { ClockTime($0, timeZone: timeZone).minutes / 60 % step == 0 }
    }

    /// The full hours that have room between the start and the end of the night. Only they get a line, so no line is without its time.
    private func named(_ hours: [Date], _ from: Date, _ to: Date, _ width: CGFloat) -> [Date] {
        let room = width > 0 ? textHeight * 3.3 / width : 1
        return hours.filter { share($0, from, to) > room && share($0, from, to) < 1 - room }
    }

    /// The real start and end at both edges, the full hours below their lines.
    private func clock(_ hours: [Date], _ from: Date, _ to: Date) -> some View {
        HStack {
            Text(time(from))
            Spacer(minLength: Space.small)
            Text(time(to))
        }
        .overlay {
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    ForEach(named(hours, from, to, proxy.size.width), id: \.self) { hour in
                        Text(time(hour)).fixedSize()
                            .frame(width: 0)
                            .offset(x: proxy.size.width * share(hour, from, to))
                    }
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(Palette.axis)
        .monospacedDigit()
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.top, 3)
    }
}
