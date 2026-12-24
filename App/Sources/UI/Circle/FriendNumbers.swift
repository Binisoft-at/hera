import SwiftUI
import HeraCore

/// The numbers of one person. Only what is there: that something is switched off is never said.
struct FriendNumbers: View {
    let card: CircleCard
    let showTrend: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var chosen: MetricID?

    var body: some View {
        if !card.rings.isEmpty { rings }
        if !values.isEmpty { details }
        if let night = card.night { FriendNight(night: night) }
        FriendTrend(card: card, chosen: $chosen)
        if !card.workouts.isEmpty { workouts }
        if age != nil || !card.goals.isEmpty { longTerm }
    }

    private var rings: some View {
        HeraCard {
            if typeSize.isAccessibilitySize {
                VStack(spacing: Space.medium) {
                    ForEach(card.rings) { score in Button { open(score.metric) } label: { ValueRow(title: score.metric.title, value: score.metric.text(score.value), note: day(score)) }.buttonStyle(.plain) }
                }
            } else {
                // One row shares the whole width, also when somebody shows a single score. Columns only for what doesn't fit beside each other.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.medium) { ForEach(card.rings) { ring($0) } }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.ringWidth), spacing: Space.medium)], spacing: Space.large) {
                        ForEach(card.rings) { ring($0) }
                    }
                }
            }
        }
    }

    private static let ringWidth: CGFloat = 88

    private func ring(_ score: CircleCard.Score) -> some View {
        Button { open(score.metric) } label: {
            VStack(spacing: Space.small) {
                CircleRing(score: score, size: 76)
                Text(score.metric.title).font(.footnote.weight(.medium)).foregroundStyle(Palette.body).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(minWidth: Self.ringWidth, maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.spoken)
        .accessibilityHint(tr("Shows the history", "Zeigt den Verlauf"))
        .accessibilityAddTraits(.isButton)
    }

    private func open(_ metric: MetricID) {
        chosen = metric
        showTrend()
    }

    /// What isn't a score.
    private var values: [CircleCard.Score] { card.newest([.steps, .restingHeartRate, .hrv]) }

    /// How many steps means little without the day.
    private func day(_ value: CircleCard.Score) -> String? { value.isFromBefore ? HeraFormat.relativeDay(value.day, today: DayKey(Date())) : nil }

    private var details: some View {
        RowCard {
            VStack(spacing: Space.small) {
                ForEach(values) { value in
                    ValueRow(title: value.metric.title, value: value.metric.text(value.value), symbol: value.metric.symbol, tint: value.metric.tint, note: day(value))
                }
            }
        }
    }

    private var workouts: some View {
        HomeSection(title: tr("Workouts", "Trainings")) {
            RowCard {
                VStack(spacing: Space.small) {
                    ForEach(Array(card.workouts.enumerated()), id: \.offset) { _, workout in
                        ValueRow(title: workout.kind.title, value: amount(workout), symbol: workout.kind.symbol, tint: ScoreKind.strain.ink,
                                 note: "\(HeraFormat.relativeDay(workout.day, today: DayKey(Date()))), \(workout.start.text)")
                    }
                }
            }
        }
    }

    private func amount(_ workout: CircleCard.Workout) -> String {
        [HeraFormat.duration(minutes: Double(workout.minutes)), workout.meters.map { HeraFormat.distance(meters: Double($0)) }].compactMap { $0 }.joined(separator: " · ")
    }

    private var age: Double? { card.day.flatMap { card[.biologicalAge].latest(on: $0)?.value } }

    private var longTerm: some View {
        HomeSection(title: CircleTopic.Group.longTerm.title) {
            RowCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    if let age { ValueRow(title: MetricID.biologicalAge.title, value: MetricID.biologicalAge.text(age), symbol: MetricID.biologicalAge.symbol, tint: MetricID.biologicalAge.tint) }
                    ForEach(Array(card.goals.enumerated()), id: \.offset) { index, goal in
                        if index > 0 || age != nil { Hairline() }
                        self.goal(goal)
                    }
                }
            }
        }
    }

    private func goal(_ goal: CircleCard.Goal) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            ValueRow(title: goal.title.isEmpty ? goal.metric.title : goal.title, value: "\(goal.percent)\u{00A0}%", symbol: goal.metric.symbol, tint: goal.metric.tint,
                     note: goal.by.map { tr("until \(HeraFormat.day($0))", "bis \(HeraFormat.day($0))") })
            FitnessGoalBar(share: Double(goal.percent) / 100, isReached: goal.percent >= 100, colors: goal.metric.gradient)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The night on the clock of the person who slept it.
private struct FriendNight: View {
    let night: CircleCard.Night

    var body: some View {
        HomeSection(title: title) {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.medium) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) {
                            duration
                            if !hasChart {
                                Spacer(minLength: Space.small)
                                clock
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            duration
                            if !hasChart { clock }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    // The times stand above the chart as on the own page. That line is also where the finger's reading appears.
                    if hasChart { HypnogramChart(parts: parts, timeZone: .gmt, amounts: amounts, facts: facts) }
                }
            }
        }
    }

    private var title: String {
        let today = DayKey(Date())
        guard night.day != today else { return CircleTopic.night.title }
        let day = (0...6).contains(today - night.day) ? HeraFormat.weekday(night.day.weekday) : HeraFormat.day(night.day)
        return tr("Night to \(day)", "Nacht auf \(day)")
    }

    private var hasChart: Bool { night.parts.count > 1 }
    private var wokeUp: ClockTime? { night.parts.map(\.to).max().map { ClockTime(minutes: night.fellAsleep.minutes + $0) } }

    private var facts: [Stat] { [Stat(.fellAsleep, night.fellAsleep.text)] + (wokeUp.map { [Stat(.wokeUp, $0.text)] } ?? []) }

    private var duration: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(HeraFormat.duration(minutes: Double(night.asleep))).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.text)
            if night.need > 0 {
                let need = HeraFormat.duration(minutes: Double(night.need))
                ShortText("/ " + need, spoken: tr("of \(need) needed", "von \(need) Bedarf")).font(.footnote).foregroundStyle(Palette.label)
            }
        }
    }

    @ViewBuilder private var clock: some View {
        if let wokeUp {
            Text(verbatim: "\(night.fellAsleep.text) – \(wokeUp.text)").font(.subheadline).monospacedDigit().foregroundStyle(Palette.body)
        }
    }

    private var parts: [HypnogramChart.Part] {
        let start = night.day.start(in: .gmt) + Double(night.fellAsleep.aroundMidnight) * 60
        return night.parts.map { .init(start: start + Double($0.from) * 60, end: start + Double($0.to) * 60, stage: $0.stage) }
    }

    private var amounts: [SleepStageKind: Double] {
        night.parts.reduce(into: [:]) { amounts, part in
            if part.to > part.from { amounts[part.stage, default: 0] += Double(part.to - part.from) }
        }
    }
}

/// How one number went, as far back as this person lets me look.
struct FriendTrend: View {
    static let place = "friend.trend"

    let card: CircleCard
    @Binding var chosen: MetricID?
    @State private var range: ChartRange?

    var body: some View {
        if let day = card.day, let metric = metrics.first(where: { $0 == chosen }) ?? metrics.first {
            let ranges = ranges(until: day), shown = ranges.first { $0 == range } ?? ranges[ranges.count - 1]
            HomeSection(title: tr("History", "Verlauf")) {
                HeraCard {
                    VStack(alignment: .leading, spacing: Space.medium) {
                        if metrics.count > 1 {
                            ChipRow(items: metrics, selection: Binding { metric } set: { chosen = $0 }, title: { $0.title }, symbol: { $0.symbol })
                                .padding(.horizontal, -Space.large)
                        } else {
                            Text(metric.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.body)
                        }
                        TrendChart(metric: metric, data: ChartData.make(card[metric], metric: metric, range: shown, end: day, openDay: day))
                        if ranges.count > 1 {
                            Picker(tr("Period", "Zeitraum"), selection: Binding { shown } set: { range = $0 }) {
                                ForEach(ranges) { Text($0.title).tag($0).accessibilityLabel($0.spokenTitle) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }
                }
            }
            .id(Self.place)
        }
    }

    /// Only what has at least two days: one alone is no history.
    private var metrics: [MetricID] {
        let order = CircleTopic.allCases.flatMap(\.metrics)
        return order.filter { $0 != .biologicalAge && card[$0].count > 1 }
    }

    private func ranges(until day: DayKey) -> [ChartRange] {
        let length = metrics.compactMap { card[$0].first }.min().map { day - $0 + 1 } ?? 0
        return [.week] + (length > 7 ? [.month] : []) + (length > 31 ? [.quarter] : [])
    }
}
