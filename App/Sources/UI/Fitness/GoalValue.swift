import SwiftUI
import HeraCore

/// Direction and value: one big number, plus and minus for small steps, a slider for big ones.
struct GoalValueCard: View {
    @Binding var draft: GoalDraft

    var body: some View {
        HeraCard {
            VStack(spacing: Space.large) {
                Picker(tr("Direction", "Richtung"), selection: direction) {
                    ForEach(directions, id: \.self) { item in Text(title(item)).tag(item) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if draft.comparison == .between {
                    GoalNumber(title: tr("From", "Von"), metric: draft.metric, value: low)
                    Hairline()
                    GoalNumber(title: tr("To", "Bis"), metric: draft.metric, value: high)
                } else {
                    GoalNumber(title: nil, metric: draft.metric, value: low)
                }
            }
        }
    }

    // MARK: Direction

    /// Goals from a file can also say "more than" or "exactly"; that choice stays visible.
    private var directions: [Comparison] {
        let usual: [Comparison] = [.atLeast, .atMost, .between]
        return usual.contains(draft.comparison) ? usual : usual + [draft.comparison]
    }

    private var direction: Binding<Comparison> {
        Binding {
            draft.comparison
        } set: { item in
            draft.comparison = item
            if item == .between, draft.upper <= draft.value { draft.upper = draft.value + step * 4 }
        }
    }

    private func title(_ item: Comparison) -> String {
        var isClock = false
        if case .clock = draft.metric.info.format { isClock = true }
        switch item {
        case .atLeast: return isClock ? tr("From", "Ab") : tr("At least", "Mindestens")
        case .atMost: return isClock ? tr("By", "Bis") : tr("At most", "Höchstens")
        case .between: return tr("Between", "Zwischen")
        case .above: return tr("More than", "Mehr als")
        case .below: return tr("Less than", "Weniger als")
        case .equal: return tr("Exactly", "Genau")
        }
    }

    // MARK: Values

    private var step: Double { GoalHelp.step(for: draft.metric) }

    /// The two ends of a range push each other along instead of crossing.
    private var low: Binding<Double> {
        Binding {
            draft.value
        } set: { number in
            draft.value = number
            if draft.comparison == .between, draft.upper <= number { draft.upper = number + step }
        }
    }

    private var high: Binding<Double> {
        Binding {
            draft.upper
        } set: { number in
            draft.upper = number
            if draft.value >= number { draft.value = number - step }
        }
    }
}

/// A value with minus, plus and a slider. The slider jumps in the same steps as the buttons.
private struct GoalNumber: View {
    let title: String?
    let metric: MetricID
    @Binding var value: Double

    var body: some View {
        VStack(spacing: Space.small) {
            if let title { Text(title).font(.footnote.weight(.medium)).foregroundStyle(Palette.label) }
            HStack(spacing: Space.medium) {
                button("minus", tr("Less", "Weniger")) { change(-1) }
                Text(metric.text(value))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.text)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                button("plus", tr("More", "Mehr")) { change(1) }
            }
            Slider(value: slider, in: range) { Text(title ?? metric.title) }
                .labelsHidden()
                .tint(metric.tint)
                .accessibilityValue(metric.text(value))
        }
        .animation(.snappy, value: value)
        .sensoryFeedback(.selection, trigger: value)
    }

    private var step: Double { GoalHelp.step(for: metric) }

    /// A goal from a file may lie outside what is usual, so the slider grows to it.
    private var range: ClosedRange<Double> {
        let limits = GoalHelp.limits(for: metric)
        return min(limits.lowerBound, value)...max(limits.upperBound, value)
    }

    private var slider: Binding<Double> { Binding { value } set: { value = GoalHelp.rounded($0, to: step, in: range) } }

    private func change(_ direction: Double) { value = GoalHelp.rounded(value + step * direction, to: step, in: range) }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(Palette.text)
                .frame(width: 48, height: 48)
                .background(Palette.raised, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .accessibilityValue(metric.text(value))
    }
}

/// Every number a goal can be about, with its value today. Numbers without data are at the end of their group, not hidden.
struct GoalMetricPicker: View {
    let selection: MetricID
    let choose: (MetricID) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        let groups = found
        HeraPage(spacing: Space.large) {
            if groups.isEmpty {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"), message: tr("Try another word.", "Versuch ein anderes Wort."),
                          actionTitle: tr("Show all", "Alle anzeigen")) { text = "" }
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: Space.small) {
                    SectionTitle(group.group.title)
                    RowCard {
                        LazyVStack(spacing: 0) {
                            ForEach(group.metrics, id: \.self) { metric in
                                if metric != group.metrics.first { Hairline().padding(.leading, 44) }
                                row(metric)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(tr("Which number?", "Welche Zahl?"))
        .searchable(text: $text, prompt: tr("Steps, weight, sleep", "Schritte, Gewicht, Schlaf"))
    }

    private struct Found: Identifiable {
        var group: MetricGroup
        var metrics: [MetricID]
        var id: String { group.id }
    }

    private var found: [Found] {
        let word = text.trimmingCharacters(in: .whitespaces)
        return MetricGroup.allCases.compactMap { group in
            let all = MetricCatalog.metrics(in: group).filter { $0.canBeGoal && $0.isOffered(hasData: !app.health[$0].isEmpty) }
            // A hit on the group's name shows the whole group.
            let fits = word.isEmpty || group.title.localizedStandardContains(word) ? all : all.filter { $0.title.localizedStandardContains(word) }
            let known = fits.filter { !app.health[$0].isEmpty }, unknown = fits.filter { app.health[$0].isEmpty }
            return fits.isEmpty ? nil : Found(group: group, metrics: known + unknown)
        }
    }

    private func row(_ metric: MetricID) -> some View {
        let value = GoalHelp.current(metric, app.health[metric], today: DayKey(Date()))
        return Button {
            choose(metric)
            dismiss()
        } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: metric.symbol, tint: metric.tint)
                Text(metric.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Text(metric.text(value)).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
                if metric == selection { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent) }
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(metric == selection ? .isSelected : [])
    }
}
