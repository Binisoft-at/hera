import SwiftUI
import HeraCore

/// Everyday movement: steps and stairs, each with its last seven days.
struct FitnessStepsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Steps and stairs", "Schritte und Stiegen"))
            FitnessGrid {
                FitnessWeekCard(metric: .steps)
                FitnessWeekCard(metric: .flights)
                FitnessWeekCard(metric: .distanceWalkRun)
                FitnessWeekCard(metric: .standHours)
            }
        }
    }
}

/// The value of the day and seven bars that end with it.
private struct FitnessWeekCard: View {
    let metric: MetricID

    @Environment(AppModel.self) private var app

    var body: some View {
        let glance = app.health.glance(metric, on: app.day)
        let week = app.health[metric].values(from: app.day - 6, to: app.day)
        Button { app.open(.metric(metric)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                FitnessCardTitle(title: metric.shortTitle, symbol: metric.symbol, tint: metric.tint)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(metric.title)
                Text(glance.valueText)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(glance.value == nil ? Palette.label : Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(note).font(.caption).foregroundStyle(Palette.label).lineLimit(2, reservesSpace: true)
                bars(week).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(Space.medium)
            // As high as its neighbour, also when a name or a note needs two lines.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
        }
        .pressable()
        .metricMenu(metric)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Opens the history", "Öffnet den Verlauf"))
    }

    /// The same number as on the metric's own page: a day that still goes on doesn't pull it down.
    private var note: String {
        let week = ChartData.make(app.health[metric], metric: metric, range: .week, end: app.day)
        guard week.points.count > 2, let average = week.average else { return tr("No comparison yet", "Noch kein Vergleich") }
        return "Ø\u{00A0}\(metric.text(average)) · " + tr("7\u{00A0}d", "7\u{00A0}T")
    }

    private func bars(_ week: [Double?]) -> some View {
        let most = max(week.compactMap { $0 }.max() ?? 0, metric.info.minimumSpan)
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(week.enumerated()), id: \.offset) { index, value in
                VStack(spacing: 3) {
                    Capsule()
                        .fill(index == week.count - 1 ? AnyShapeStyle(LinearGradient(colors: metric.gradient, startPoint: .bottom, endPoint: .top)) : AnyShapeStyle(Palette.track))
                        .frame(height: max(3, 30 * CGFloat((value ?? 0) / most)))
                    Text(HeraFormat.shortWeekday((app.day - (week.count - 1 - index)).weekday).prefix(1)).font(.system(size: 9)).foregroundStyle(Palette.label)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 46, alignment: .bottom)
        .accessibilityHidden(true)
    }
}
