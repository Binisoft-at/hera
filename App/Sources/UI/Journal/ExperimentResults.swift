import SwiftUI
import HeraCore

/// What is known about an experiment right now.
struct ExperimentOutlook: Sendable {
    var days: [ExperimentDay]
    var result: ExperimentResult
}

extension AppModel {
    /// Counts the days and, once the experiment is over, compares its two sides. The comparison shuffles the days a few
    /// thousand times, so it runs in the background.
    func outlook(_ item: ExperimentItem) async -> ExperimentOutlook {
        let experiment = item.experiment, factor = item.factor, today = DayKey(Date())
        let book = await journalBook(from: experiment.firstDay, to: min(today, experiment.lastDay + 2))
        var values: [MetricID: [DayKey: Double]] = [:]
        for metric in experiment.outcomes + [.strain] {
            // The weeks before show how much the number drifts by itself.
            values[metric] = health[metric].dictionary(from: experiment.firstDay - ExperimentEngine.noiseDays, to: min(today, experiment.lastDay + 2))
        }
        let sick = Set(store.dayModes.marked(through: today).filter { $0.value == .sick }.map(\.key)), known = values
        return await Task.detached(priority: .userInitiated) {
            ExperimentOutlook(days: experiment.days(factor: factor, answers: book, today: today),
                              result: ExperimentEngine.result(experiment, factor: factor, answers: book, values: known, sickDays: sick, today: today))
        }.value
    }
}

/// The comparison in numbers and one honest sentence.
struct ExperimentResultCard: View {
    let item: ExperimentItem
    let result: ExperimentResult

    var body: some View {
        if let problem = ExperimentText.problem(result, item.experiment) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(alignment: .top, spacing: Space.medium) {
                        SymbolBadge(symbol: result.problem == .notFinished ? "hourglass" : "scalemass", tint: Palette.info)
                        Text(problem).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                    }
                    // Averages may be shown without a verdict.
                    if result.problem != .notFinished {
                        ForEach(result.outcomes.filter { $0.averageChanged != nil && $0.averageUsual != nil }) { outcome in bars(outcome) }
                    }
                }
            }
        } else {
            ForEach(result.outcomes) { outcome in card(outcome) }
        }
    }

    private func card(_ outcome: ExperimentOutcome) -> some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .firstTextBaseline) {
                    Text(outcome.metric.title).font(.headline).foregroundStyle(Palette.text)
                    Spacer(minLength: Space.small)
                    InsightTierPill(tier: outcome.tier)
                }
                if outcome.tier.isFinding, let estimate = outcome.estimate {
                    HStack(spacing: Space.small) {
                        Image(systemName: estimate.difference > 0 ? "arrow.up.right" : "arrow.down.right").accessibilityHidden(true)
                        Text(InsightText.difference(estimate.difference, outcome.metric))
                    }
                    .font(.title2.weight(.bold))
                    .foregroundStyle(tint(outcome))
                }
                bars(outcome)
                Text(ExperimentText.sentence(outcome, of: result, item.experiment, item.factor))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bars(_ outcome: ExperimentOutcome) -> some View {
        ComparisonBars(metric: outcome.metric,
                       first: .init(title: tr("With the change", "Mit der Änderung"), value: outcome.averageChanged, days: outcome.daysChanged, tint: outcome.metric.tint),
                       second: .init(title: tr("As usual", "Wie gewohnt"), value: outcome.averageUsual, days: outcome.daysUsual, tint: Palette.label.opacity(0.6)))
    }

    private func tint(_ outcome: ExperimentOutcome) -> Color {
        guard let difference = outcome.estimate?.difference, let higher = JournalOutcome.of(outcome.metric)?.higherIsBetter else { return Palette.text }
        return (difference > 0) == higher ? Palette.better : Palette.worse
    }
}
