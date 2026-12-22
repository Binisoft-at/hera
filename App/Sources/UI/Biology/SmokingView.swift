import SwiftUI
import HeraCore

/// Smoking and nicotine: where the person stands, what stopping changes and what helps with it. Facts only, no blame.
struct SmokingView: View {
    var chips: BioChips?

    @Environment(AppModel.self) private var app

    var body: some View {
        let result = app.health.bioAge.result(on: app.day)
        let row = result?.allRows.first { $0.item.id == .smoking }
        HeraPage(spacing: Space.large) {
            chips
            if let result, let row {
                SmokingStatusCard(row: row, result: result)
                if row.usesNicotine {
                    if result.smokesNow {
                        SmokeFreeYears(result: result)
                        SmokeFreeExperiment()
                    }
                    help
                }
                reasons(row, result)
            } else {
                HeraCard {
                    EmptyHint(symbol: BioItemID.smoking.symbol, title: tr("No number yet", "Noch keine Zahl"),
                              message: tr("As soon as Hera can estimate your Biological Age, you see here what smoking does to it.",
                                          "Sobald Hera dein biologisches Alter schätzen kann, siehst du hier, was Rauchen daran ändert."),
                              hera: .uncertain)
                }
            }
            MetricFooter()
        }
        .respectsReduceMotion()
        .navigationTitle(BioItemID.smoking.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("What helps with stopping", "Was beim Aufhören hilft"))
            HeraCard {
                VStack(alignment: .leading, spacing: Space.large) {
                    ForEach(SmokingGuide.tips) { tip in MetricTipRow(tip: tip, tint: Palette.label) }
                }
            }
            HeraCard {
                MetricParagraph(title: GuideHeading.goodToKnow.title, text: SmokingGuide.goodToKnow.text, symbol: "lightbulb", tint: Palette.label)
            }
        }
    }

    private func reasons(_ row: BioRow, _ result: BioAgeResult) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(GuideHeading.howItIsCalculated.title)
            HeraCard { BioReasonDetail(row: row, result: result, isOwnPage: true) }
        }
    }
}

private extension BioRow {
    var usesNicotine: Bool {
        guard let smoking = item.smoking else { return false }
        return smoking.smokesNow || smoking.vaping != .none || smoking.usesPouches
    }
}

/// The answer, its years, and the way to change it.
private struct SmokingStatusCard: View {
    let row: BioRow
    let result: BioAgeResult

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                if row.item.smoking == nil { missing } else { headline }
                if !app.health.isMirror {
                    Button { app.open(.questionnaire) } label: {
                        Label(row.item.smoking == nil ? tr("Answer the questions", "Fragen beantworten") : tr("Change my answers", "Meine Antworten ändern"),
                              systemImage: "checklist")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var missing: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("No answer yet", "Noch keine Antwort")).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
            MetricNote(tr("Hera doesn't know whether you smoke and leaves it out until you say so.",
                          "Hera weiß nicht, ob du rauchst, und lässt es weg, bis du es ihr sagst."))
        }
        .accessibilityElement(children: .combine)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Side by side, or below each other with very large text.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    status
                    Spacer(minLength: Space.small)
                    years
                }
                VStack(alignment: .leading, spacing: 4) {
                    status.fixedSize(horizontal: false, vertical: true)
                    years
                }
            }
            if let note { MetricNote(note) }
        }
        .accessibilityElement(children: .combine)
    }

    private var status: some View {
        Text(row.valueText).font(.title3.weight(.semibold)).foregroundStyle(Palette.text)
    }

    @ViewBuilder private var years: some View {
        if result.hasNumber, row.years != nil { YearsText(years: row.years) }
    }

    private var note: String? {
        let parts = [result.window(of: row).map { $0 + "." }, result.peers(of: row)?.sentence].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// How fast stopping pays off: the same person some years after the last cigarette.
private struct SmokeFreeYears: View {
    let result: BioAgeResult

    @Environment(AppModel.self) private var app
    @State private var steps: [BioSmokeFree] = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            if !steps.isEmpty {
                SectionTitle(tr("If you stopped today", "Wenn du heute aufhörst"),
                             detail: tr("Your Biological Age against going on like now", "Dein biologisches Alter im Vergleich zum Weiterrauchen"))
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.small) {
                        ForEach(steps) { step in line(step) }
                        MetricNote(tr("A comparison between groups of people, not a promise. Everything else stays as it is today.",
                                      "Ein Vergleich zwischen Gruppen von Menschen, kein Versprechen. Alles andere bleibt dabei wie heute."))
                    }
                }
            }
        }
        .task(id: app.health.key(result)) { steps = BioAgeEngine.smokeFree(in: result) }
    }

    private func line(_ step: BioSmokeFree) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Text(step.after == 1 ? tr("After 1 year", "Nach 1 Jahr") : tr("After \(step.after) years", "Nach \(step.after) Jahren"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.body)
                    .monospacedDigit()
                Spacer(minLength: Space.small)
                YearsText(years: step.years)
            }
            ProgressView(value: min(1, max(0, step.years / widest))).tint(YearsText.color(step.years)).accessibilityHidden(true)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    /// The last step gains the most, so the bars show how much of it is there after the first years.
    private var widest: Double { min(-0.01, steps.map(\.years).min() ?? -1) }
}

/// The running experiment without cigarettes, or the offer to start one.
private struct SmokeFreeExperiment: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let running = app.store.startedExperiments.first { $0.factor.id == ExperimentPlan.smokingFactor && !$0.stored.isFinished }
        if let running {
            ExperimentCard(item: running)
        } else {
            Button { app.open(.experiment(key: ExperimentPlan.smokeFreeKey)) } label: {
                HeraCard {
                    HStack(spacing: Space.medium) {
                        SymbolBadge(symbol: "flask", size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Try it without cigarettes", "Ohne Zigaretten ausprobieren")).font(.headline).foregroundStyle(Palette.text)
                            Text(tr("Start an experiment and see what your pulse asleep does.", "Starte ein Experiment und schau, was dein Schlafpuls macht."))
                                .font(.footnote)
                                .foregroundStyle(Palette.label)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label).accessibilityHidden(true)
                    }
                }
            }
            .pressable()
            .accessibilityElement(children: .combine)
        }
    }
}
