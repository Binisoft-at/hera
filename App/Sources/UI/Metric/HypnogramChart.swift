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

    private static let barHeight: CGFloat = 22, laneHeight: CGFloat = 31

    static func color(_ stage: SleepStageKind) -> Color {
        switch stage {
        case .awake: ScoreKind.strain.gradient[0]
        case .rem: ScoreKind.stress.gradient[0]
        case .core, .unspecified: ScoreKind.sleep.gradient[0]
        case .deep: ScoreKind.sleep.gradient[1]
        case .inBed: Palette.track
        }
    }

    var body: some View {
        let shown = parts.filter { $0.stage != .inBed && $0.end > $0.start }
        if let from = shown.map(\.start).min(), let to = shown.map(\.end).max() {
            let hours = hours(from, to)
            Grid(alignment: .leading, horizontalSpacing: Space.small, verticalSpacing: 0) {
                ForEach(stages(shown), id: \.self) { stage in
                    GridRow {
                        Text(stage.title).font(.caption2).foregroundStyle(Palette.label)
                        lane(shown.filter { row($0.stage, shown) == stage }, hours, from, to)
                    }
                }
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    clock(hours, from, to)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Sleep stages through the night", "Schlafphasen in der Nacht"))
            .accessibilityValue(tr("From \(time(from)) to \(time(to))", "Von \(time(from)) bis \(time(to))"))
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
                ForEach(hours, id: \.self) { hour in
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
        .frame(minHeight: Self.laneHeight)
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

    /// The hours below their lines, kept inside at both ends.
    private func clock(_ hours: [Date], _ from: Date, _ to: Date) -> some View {
        Text(verbatim: "00:00").hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        ForEach(hours, id: \.self) { hour in
                            let place = share(hour, from, to)
                            Text(time(hour)).fixedSize()
                                .frame(width: 0, alignment: place < 0.06 ? .leading : place > 0.94 ? .trailing : .center)
                                .offset(x: proxy.size.width * place)
                        }
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(Palette.axis)
            .monospacedDigit()
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.top, 3)
    }
}
