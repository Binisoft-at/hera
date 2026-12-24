import SwiftUI
import HeraCore

/// Two dials: the last seven days for the heart and for the muscles, with your usual range as the outer arc.
struct FitnessLoadSection: View {
    let record: DayRecord

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Training load", "Trainingsbelastung"), detail: tr("Last 7 days against your usual week", "Letzte 7 Tage gegen deine übliche Woche"))
            layout {
                FitnessLoadCard(title: "Cardio", load: record.cardioLoad, metric: .cardioLoad, info: .cardioLoad)
                FitnessLoadCard(title: tr("Muscles", "Muskeln"), load: record.muscularLoad, metric: .muscularLoad, info: .muscularLoad)
            }
        }
    }

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.medium)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.medium))
    }
}

private struct FitnessLoadCard: View {
    let title: String
    let load: LoadSummary
    let metric: MetricID
    let info: LoadInfo

    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .title2) private var dial: CGFloat = 124

    var body: some View {
        Button { app.open(.metric(metric)) } label: {
            VStack(spacing: Space.small) {
                Text(title).font(.headline).foregroundStyle(Palette.text).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                Label(load.status.title, systemImage: symbol)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ArcDial(value: isLearning ? learned : load.week, range: 0...scaleEnd, band: isLearning ? nil : band, colors: ScoreKind.strain.gradient, size: min(dial, 168)) { center }
                    .overlay(alignment: .bottom) { if !isLearning, load.week != nil { ends } }
                    .padding(.top, 4)
                shownFooter.font(.footnote).foregroundStyle(Palette.label).monospacedDigit().multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(Space.large)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
        }
        .pressable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        // On one line with the title.
        .overlay(alignment: .topTrailing) { FitnessInfoButton(info: info).padding(.top, Space.small).padding(.trailing, 4) }
        .animation(.snappy, value: load)
    }

    @ViewBuilder private var center: some View {
        VStack(spacing: 0) {
            Text(centerText)
                .font(.title2.weight(.semibold))
                .foregroundStyle(load.week == nil && !isLearning ? Palette.label : Palette.text)
                .monospacedDigit()
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(isLearning ? tr("days", "Tage") : tr("points", "Punkte")).font(.caption2).foregroundStyle(Palette.label)
        }
        .frame(maxWidth: dial * 0.6)
    }

    /// Where the scale starts and ends, at the two open ends of the arc.
    private var ends: some View {
        let size = min(dial, 168)
        return HStack(spacing: size * 0.26) {
            Text(verbatim: "0").frame(width: size * 0.32)
            Text(HeraFormat.number(scaleEnd)).frame(width: size * 0.32)
        }
        .font(.caption2)
        .foregroundStyle(Palette.axis)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    // MARK: Numbers

    /// Three weeks are needed before there is a usual week. Until then the dial shows how far that is.
    private var isLearning: Bool { load.status == .calibrating }
    private var learned: Double { Double(min(load.historyDays, LoadEngine.daysNeeded)) }

    private var scaleEnd: Double {
        if isLearning { return Double(LoadEngine.daysNeeded) }
        return max(load.scaleEnd ?? (load.week ?? 0) * 1.4, 1)
    }

    private var band: ClosedRange<Double>? {
        guard let band = load.band, band.lowerBound < scaleEnd else { return nil }
        return max(0, band.lowerBound)...min(scaleEnd, band.upperBound)
    }

    private var centerText: String {
        isLearning ? "\(Int(learned))/\(LoadEngine.daysNeeded)" : load.week.map { HeraFormat.number($0) } ?? "–"
    }

    private var footer: String {
        guard !isLearning, let band = load.band else { return load.status.explanation }
        return "Optimal: \(HeraFormat.number(band.lowerBound))–\(HeraFormat.number(band.upperBound))"
    }

    /// The same with the sign for a target instead of the word.
    private var shownFooter: Text {
        guard !isLearning, let band = load.band else { return Text(footer) }
        return Text("\(StatSign.target.inline) \(HeraFormat.number(band.lowerBound))–\(HeraFormat.number(band.upperBound))")
    }

    private var symbol: String {
        switch load.status {
        case .calibrating: "hourglass"
        case .noData: "questionmark"
        case .paused: "pause.fill"
        case .peaking: "sparkles"
        case .easingOff: "arrow.down.right"
        case .detraining: "arrow.down"
        case .maintaining: "equal"
        case .productive: "arrow.up.right"
        case .overreaching, .high: "arrow.up"
        }
    }

    private var tint: Color {
        switch load.status {
        case .calibrating, .noData, .paused: Palette.label
        case .peaking, .maintaining, .productive: Palette.better
        case .easingOff, .detraining: Palette.info
        case .overreaching, .high: Palette.worse
        }
    }

    private var spoken: String {
        let value = isLearning ? load.text : load.week.map { tr("\(HeraFormat.number($0)) points", "\(HeraFormat.number($0)) Punkte") } ?? ""
        return [title, load.status.title, value, footer].filter { !$0.isEmpty }.map(HeraFormat.spoken).joined(separator: ", ")
    }
}
