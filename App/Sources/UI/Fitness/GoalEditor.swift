import SwiftUI
import HeraCore

/// An own goal: one number, a direction, a value and, if wanted, a day. The bottom card shows at once what that means.
struct GoalEditor: View {
    /// nil = a new goal.
    let key: String?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GoalDraft?
    /// The suggestion as it was made, to see whether somebody has changed it.
    @State private var suggested: GoalDraft?

    var body: some View {
        HeraPage {
            if let draft {
                metricCard(draft)
                GoalValueCard(draft: binding(draft))
                dateCard(draft)
                wordsCard(draft)
                GoalPreviewCard(draft: draft)
                if let stored { endCard(stored) }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(stored == nil ? tr("New goal", "Neues Ziel") : tr("Goal", "Ziel"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Save", "Sichern")) { save() }.disabled(draft?.isValid != true)
            }
        }
        .onAppear { if draft == nil { load() } }
        // Opened before the values were there, the suggestion was only the middle of the scale.
        .onChange(of: app.health.version) { if stored == nil, let suggested, draft == suggested { load() } }
        .animation(.snappy, value: draft?.hasDate)
        .animation(.snappy, value: draft?.comparison)
    }

    private var stored: StoredPlan<GoalPlan>? { key.flatMap { key in app.store.goals.first { $0.key == key } } }

    /// The cards only exist while there is a draft, so the fallback is never written.
    private func binding(_ fallback: GoalDraft) -> Binding<GoalDraft> { Binding { draft ?? fallback } set: { draft = $0 } }

    // MARK: Cards

    private func metricCard(_ draft: GoalDraft) -> some View {
        NavigationLink {
            GoalMetricPicker(selection: draft.metric) { metric in
                self.draft?.choose(metric, current: current(metric))
            }
        } label: {
            HeraCard {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: draft.metric.symbol, tint: draft.metric.tint, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draft.metric.title).font(.headline).foregroundStyle(Palette.text)
                        now(draft.metric).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    Text(tr("Change", "Ändern")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Choose another number", "Eine andere Zahl wählen"))
    }

    private func now(_ metric: MetricID) -> Text {
        guard let value = current(metric) else { return Text(tr("No value yet", "Noch kein Wert")) }
        let text = metric.text(value)
        if case .latest = metric.info.daily { return Text("\(StatSign.last.inline) \(text)").accessibilityLabel(tr("Latest: \(text)", "Zuletzt: \(text)")) }
        return Text(tr("Counts: Ø\u{00A0}\(text)", "Fürs Ziel: Ø\u{00A0}\(text)"))
            .accessibilityLabel(tr("Counts for the goal: \(text) on average", "Zählt fürs Ziel: im Durchschnitt \(text)"))
    }

    private func dateCard(_ draft: GoalDraft) -> some View {
        let today = DayKey(Date())
        let date = Binding<Date> { draft.day.start().addingTimeInterval(12 * 3_600) } set: { self.draft?.day = DayKey($0) }
        let isOn = Binding<Bool> { draft.hasDate } set: { self.draft?.hasDate = $0 }
        // An old goal may have a day that is already over.
        let first = min(today + 1, draft.day)
        return HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                Toggle(isOn: isOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Until a certain day", "Bis zu einem Tag")).font(.headline).foregroundStyle(Palette.text)
                        Text(tr("Without one, the goal simply stays.", "Ohne Tag bleibt das Ziel einfach bestehen.")).font(.footnote).foregroundStyle(Palette.label)
                    }
                }
                .tint(Palette.accent)
                if draft.hasDate {
                    Hairline()
                    DatePicker(tr("Day", "Tag"), selection: date, in: first.start()...max(today + 1_095, draft.day).end(), displayedComponents: .date)
                        .foregroundStyle(Palette.text)
                        .environment(\.locale, HeraLanguage.locale)
                }
            }
        }
    }

    private func wordsCard(_ draft: GoalDraft) -> some View {
        let title = Binding<String> { draft.title } set: { self.draft?.title = $0 }
        let text = Binding<String> { draft.text } set: { self.draft?.text = $0 }
        return HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                TextField(text: title, prompt: Text(draft.metric.title).foregroundStyle(Palette.axis)) { Text(tr("Name", "Name")) }
                    .font(.headline)
                Hairline()
                TextField(text: text, prompt: Text(tr("Why it matters to you (optional)", "Warum es dir wichtig ist (freiwillig)")).foregroundStyle(Palette.axis), axis: .vertical) { Text(tr("Reason", "Grund")) }
                    .lineLimit(1...5)
                    .font(.subheadline)
            }
            .textFieldStyle(.plain)
            .foregroundStyle(Palette.text)
        }
    }

    private func endCard(_ stored: StoredPlan<GoalPlan>) -> some View {
        HStack(spacing: Space.small) {
            Button(stored.isFinished ? tr("Open again", "Wieder öffnen") : tr("Finish", "Abschließen"), systemImage: stored.isFinished ? "arrow.uturn.backward" : "checkmark") {
                app.store.setFinished(!stored.isFinished, plan: stored.id)
                dismiss()
            }
            .buttonStyle(.hera)
            Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) {
                app.store.deletePlan(stored.id)
                dismiss()
            }
            .buttonStyle(.heraDelete)
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.medium))
        .padding(.top, Space.small)
    }

    // MARK: Data

    private func current(_ metric: MetricID) -> Double? { GoalHelp.current(metric, app.health[metric], today: DayKey(Date())) }

    private func load() {
        if let stored {
            draft = GoalDraft(stored.content, today: DayKey(Date()))
        } else {
            let new = GoalDraft(metric: .steps, current: current(.steps), today: DayKey(Date()))
            (draft, suggested) = (new, new)
        }
    }

    private func save() {
        guard let draft, draft.isValid else { return }
        app.store.saveGoal(draft.plan(key: key))
        app.store.tell(tr("Goal saved", "Ziel gesichert"), symbol: "target")
        dismiss()
    }
}

/// What is being edited. Kept apart from the stored goal, so closing the sheet changes nothing.
struct GoalDraft: Equatable {
    var metric: MetricID
    var comparison: Comparison
    var value: Double
    /// Upper end, used only for a range.
    var upper: Double
    var hasDate = false
    var day: DayKey
    var title = ""
    var text = ""
    private var program: String?

    init(metric: MetricID, current: Double?, today: DayKey) {
        self.metric = metric
        comparison = .atLeast
        value = 0
        upper = 0
        // Twelve weeks: long enough to change something, short enough to stay in sight.
        day = today + 84
        choose(metric, current: current)
    }

    init(_ plan: GoalPlan, today: DayKey) {
        metric = plan.metric
        comparison = plan.goal.comparison
        value = plan.goal.value
        upper = plan.goal.upper ?? plan.goal.value + GoalHelp.step(for: plan.metric)
        hasDate = plan.by != nil
        day = plan.by ?? today + 84
        title = plan.title == plan.metric.title ? "" : plan.title
        text = plan.text
        program = plan.program
    }

    /// Another number needs another direction and another value.
    mutating func choose(_ metric: MetricID, current: Double?) {
        self.metric = metric
        comparison = GoalHelp.comparison(for: metric)
        value = GoalHelp.start(for: metric, current: current, comparison: comparison)
        upper = value + GoalHelp.step(for: metric) * 4
    }

    var goal: ValueGoal { ValueGoal(comparison, value, upper: comparison == .between ? upper : nil) }
    var isValid: Bool { value.isFinite && (comparison != .between || upper > value) }

    func plan(key: String?) -> GoalPlan {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = key ?? "goal-\(metric.rawValue)-\(UUID().uuidString.prefix(8).lowercased())"
        return GoalPlan(key: key, title: name.isEmpty ? metric.title : name, text: text.trimmingCharacters(in: .whitespacesAndNewlines), metric: metric,
                        goal: goal, by: hasDate ? day : nil, program: program)
    }
}

/// What the goal means from today: how far, how fast, and the line it follows.
private struct GoalPreviewCard: View {
    let draft: GoalDraft

    @Environment(AppModel.self) private var app

    var body: some View {
        let today = DayKey(Date())
        let series = app.health[draft.metric]
        let current = GoalHelp.current(draft.metric, series, today: today)
        HeraCard {
            HStack(alignment: .center, spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("To your goal", "Bis zum Ziel")).font(.footnote.weight(.medium)).foregroundStyle(Palette.label)
                    if let current {
                        Text(GoalHelp.distanceText(draft.goal, metric: draft.metric, current: current))
                            .font(.title3.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit().contentTransition(.numericText())
                        if let pace = GoalHelp.paceText(draft.goal, metric: draft.metric, current: current, today: today, by: draft.hasDate ? draft.day : nil) {
                            Text(pace).font(.subheadline).foregroundStyle(Palette.body)
                        }
                    } else {
                        Text(tr("Hera starts counting with the first value.", "Hera zählt ab dem ersten Wert.")).font(.subheadline).foregroundStyle(Palette.body)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.small)
                Sparkline(values: MetricGlance.line(draft.metric, series: series, on: today), colors: draft.metric.gradient, reference: draft.metric.info.zero,
                          isRunning: draft.metric.info.movesAllDay)
            }
        }
        .animation(.snappy, value: draft)
        .accessibilityElement(children: .combine)
    }
}
