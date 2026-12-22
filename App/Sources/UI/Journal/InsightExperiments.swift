import SwiftUI
import HeraCore

/// Experiments on the patterns page: running, results, plans from files, ideas, and what was filed away.
struct InsightExperiments: View {
    @Environment(AppModel.self) private var app
    @State private var showsFiled = false

    private var today: DayKey { DayKey(Date()) }

    var body: some View {
        let items = app.store.startedExperiments
        let open = items.filter { !$0.stored.isFinished }, filed = items.filter { $0.stored.isFinished }
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(tr("Experiments", "Experimente"), detail: tr("Change one thing, then compare.", "Ändere eine Sache und vergleiche."),
                         actionTitle: tr("New", "Neu")) { app.open(.experiment(key: nil)) }
            ForEach(open) { item in ExperimentCard(item: item) }
            waiting
        }
        ideas(open)
        if !filed.isEmpty { filedSection(filed) }
    }

    /// Without a first day: from a file, or with a question that is missing here.
    @ViewBuilder private var waiting: some View {
        let factors = app.store.factors
        ForEach(app.store.experiments.filter { ExperimentItem($0, factors: factors) == nil && !$0.isFinished }) { stored in
            Button { app.open(.experiment(key: stored.key)) } label: {
                HeraCard {
                    HStack(spacing: Space.medium) {
                        SymbolBadge(symbol: factors.factor(named: stored.content.factor)?.symbol ?? "flask", size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(stored.content.question).font(.headline).foregroundStyle(Palette.text)
                            Text(tr("Ready when you are", "Bereit, wenn du es bist")).font(.footnote).foregroundStyle(Palette.label)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
                    }
                }
            }
            .pressable()
        }
    }

    // MARK: Ideas

    /// Nothing that is being tried right now.
    @ViewBuilder private func ideas(_ open: [ExperimentItem]) -> some View {
        let busy = Set(open.map(\.factor.id))
        let ideas = ExperimentPlan.ideas(factors: app.store.factors, smokes: app.health.currentBioAge?.smokesNow == true).filter { !busy.contains($0.factor) }
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: Space.small) {
                SectionTitle(tr("Ideas to try", "Ideen zum Ausprobieren"))
                HeraCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(ideas) { idea in
                            if idea.key != ideas.first?.key { Hairline().padding(.leading, 60) }
                            row(idea)
                        }
                    }
                }
            }
        }
    }

    private func row(_ idea: ExperimentPlan) -> some View {
        let factor = app.store.factors[idea.factor]
        return Button { app.open(.experiment(key: idea.key)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: factor?.symbol ?? "flask", tint: factor?.group.rowTint ?? Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(factor.map { ExperimentText.goal(idea.change.goal, $0) } ?? idea.question).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(tr("\(idea.outcome.title), 2 × \(idea.testDays) days", "\(idea.outcome.title), 2 × \(idea.testDays) Tage")).font(.caption).foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
            }
            .padding(.horizontal, Space.large)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: Filed

    private func filedSection(_ items: [ExperimentItem]) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Button { withAnimation(.snappy) { showsFiled.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(tr("Filed: \(items.count)", "Abgelegt: \(items.count)"))
                    Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(showsFiled ? 180 : 0))
                    Spacer(minLength: 0)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.label)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            if showsFiled { ForEach(items) { item in ExperimentCard(item: item) } }
        }
    }
}

/// One experiment: where it stands, or what came out.
struct ExperimentCard: View {
    let item: ExperimentItem

    @Environment(AppModel.self) private var app
    @State private var outlook: ExperimentOutlook?

    private var today: DayKey { DayKey(Date()) }
    private var experiment: JournalExperiment { item.experiment }
    private var isOver: Bool { today > experiment.lastDay }

    var body: some View {
        Button { app.open(.experiment(key: item.stored.key)) } label: {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    HStack(alignment: .top, spacing: Space.medium) {
                        SymbolBadge(symbol: item.factor.symbol, tint: item.factor.group.rowTint, size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.stored.content.question).font(.headline).foregroundStyle(Palette.text)
                            Text(ExperimentText.title(experiment, item.factor)).font(.footnote).foregroundStyle(Palette.label)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).padding(.top, 4).accessibilityHidden(true)
                    }
                    if isOver { outcome } else { running }
                }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .task(id: "\(app.health.version)|\(experiment.lastDay.text)") { if isOver { outlook = await app.outlook(item) } }
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 6) {
            ExperimentPhaseBar(experiment: experiment, day: today)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) {
                    status
                    Spacer(minLength: Space.small)
                    resultDay
                }
                VStack(alignment: .leading, spacing: 2) {
                    status
                    resultDay
                }
            }
            .font(.footnote)
            .monospacedDigit()
        }
    }

    private var status: some View { Text(ExperimentText.status(experiment, today: today)).foregroundStyle(Palette.body) }

    private var resultDay: some View {
        Text(tr("Result on \(HeraFormat.day(experiment.resultDay))", "Ergebnis am \(HeraFormat.day(experiment.resultDay))")).foregroundStyle(Palette.label)
    }

    @ViewBuilder private var outcome: some View {
        if let result = outlook?.result {
            if let problem = ExperimentText.problem(result, experiment) {
                Text(problem).font(.subheadline).foregroundStyle(Palette.body).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            } else if let first = result.outcomes.first {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Text(headline(first)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    InsightTierPill(tier: first.tier)
                }
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func headline(_ outcome: ExperimentOutcome) -> String {
        guard outcome.tier.isFinding, let estimate = outcome.estimate else { return outcome.metric.title }
        return outcome.metric.title + " " + InsightText.difference(estimate.difference, outcome.metric)
    }
}
