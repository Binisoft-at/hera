import Charts
import SwiftUI
import HeraCore

extension MetricID {
    /// Protein, carbs and fat in every bar about them. Three hues that can also be told apart without seeing red and green.
    var foodColor: Color {
        switch self {
        case .protein: Palette.zones[1]
        case .carbs: Palette.zones[3]
        default: ScoreKind.nutrition.ink
        }
    }
}

/// Seven days of protein, carbs and fat as shares of the energy, next to the plan. On the page of the split.
struct FoodSplitCard: View {
    @Environment(AppModel.self) private var app

    private struct Part: Identifiable {
        let column: String
        let metric: MetricID
        let share: Double
        let opacity: Double
        var id: String { column + metric.rawValue }
    }

    private static let kinds: [MetricID] = [.protein, .carbs, .fat]

    var body: some View {
        let week = FoodWeek(through: app.day, today: DayKey(Date()), series: app.health.series)
        if week.hasSplit {
            let plan = app.health.record(app.day)?.nutrition.macros.targetShares
            let columns: [String] = week.days.map(\.name) + (plan == nil ? [] : [planName])
            MetricPanel(tr("The last 7 days", "Die letzten 7 Tage"), detail: tr("Share of the energy", "Anteil an der Energie")) {
                chart(parts(week, plan), columns: columns)
                    .accessibilityElement()
                    .accessibilityLabel(tr("Protein, carbs and fat of the last 7 days", "Eiweiß, Kohlenhydrate und Fett der letzten 7 Tage"))
                    .accessibilityValue(week.spokenSplit)
                FoodLegend(items: [
                    .init(title: MetricID.fat.title, place: tr("top", "oben"), color: MetricID.fat.foodColor),
                    .init(title: MetricID.carbs.title, place: tr("middle", "Mitte"), color: MetricID.carbs.foodColor),
                    .init(title: MetricID.protein.title, place: tr("bottom", "unten"), color: MetricID.protein.foodColor),
                ])
                if week.hasPaleSplit { MetricNote(FoodWeek.paleText) }
            }
        }
    }

    private var planName: String { tr("Plan", "Plan") }

    private func parts(_ week: FoodWeek, _ plan: (protein: Double, carbs: Double, fat: Double)?) -> [Part] {
        var parts: [Part] = []
        for day in week.days {
            guard let protein = day.protein, let carbs = day.carbs, let fat = day.fat else { continue }
            parts += column(day.name, [protein, carbs, fat], opacity: day.isWhole ? 1 : 0.6)
        }
        if let plan { parts += column(planName, [plan.protein, plan.carbs, plan.fat], opacity: 0.8) }
        return parts
    }

    private func column(_ name: String, _ shares: [Double], opacity: Double) -> [Part] {
        zip(Self.kinds, shares).map { Part(column: name, metric: $0, share: $1, opacity: opacity) }
    }

    private func chart(_ parts: [Part], columns: [String]) -> some View {
        Chart(parts) { part in
            BarMark(x: .value("Day", part.column), y: .value("Share", part.share), width: .ratio(0.62))
                .foregroundStyle(part.metric.foodColor.opacity(part.opacity))
        }
        .chartXScale(domain: columns)
        .chartYScale(domain: 0...100)
        .chartXAxis { foodDayAxis }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(Palette.hairline)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(HeraFormat.number(number) + "\u{00A0}%").font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .frame(height: 160)
        // Eight names have to fit below the bars.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// What was eaten next to what was burned, for seven days. On the page of net energy.
struct EatenBurnedCard: View {
    @Environment(AppModel.self) private var app

    private struct Bar: Identifiable {
        let day: FoodWeek.Day
        let isEaten: Bool
        let amount: Double
        var id: String { day.name + (isEaten ? "+" : "-") }
        /// What was burned is measured all day, so only today's bar is unfinished.
        var opacity: Double { (isEaten ? day.isWhole : day.isOver) ? 1 : 0.6 }
    }

    var body: some View {
        let week = FoodWeek(through: app.day, today: DayKey(Date()), series: app.health.series)
        if week.hasEaten {
            MetricPanel(tr("The last 7 days", "Die letzten 7 Tage"), detail: "kcal") {
                chart(bars(week), columns: week.days.map(\.name))
                    .accessibilityElement()
                    .accessibilityLabel(tr("Eaten and burned in the last 7 days", "Gegessen und verbraucht in den letzten 7 Tagen"))
                    .accessibilityValue(week.spokenNet)
                FoodLegend(items: [
                    .init(title: tr("Eaten", "Gegessen"), place: tr("left", "links"), color: ScoreKind.nutrition.ink),
                    .init(title: tr("Burned", "Verbraucht"), place: tr("right", "rechts"), color: ScoreKind.strain.ink),
                ])
                if let text = week.netText { MetricNote(text) }
                if week.hasPaleEaten { MetricNote(FoodWeek.paleText) }
            }
        }
    }

    private func bars(_ week: FoodWeek) -> [Bar] {
        // The chart puts the kind that comes first on the left, also when the first day has no food.
        let eaten = week.days.compactMap { day in day.eaten.map { Bar(day: day, isEaten: true, amount: $0) } }
        let burned = week.days.compactMap { day in day.burned.map { Bar(day: day, isEaten: false, amount: $0) } }
        return eaten + burned
    }

    private func chart(_ bars: [Bar], columns: [String]) -> some View {
        Chart(bars) { bar in
            BarMark(x: .value("Day", bar.day.name), y: .value("Energy", bar.amount), width: .ratio(0.8))
                .position(by: .value("Kind", bar.isEaten ? "eaten" : "burned"))
                .foregroundStyle((bar.isEaten ? ScoreKind.nutrition.ink : ScoreKind.strain.ink).opacity(bar.opacity))
                .cornerRadius(3)
        }
        .chartXScale(domain: columns)
        .chartXAxis { foodDayAxis }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Palette.hairline)
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text(HeraFormat.number(number)).font(.caption2).foregroundStyle(Palette.axis) }
                }
            }
        }
        .frame(height: 160)
        // Eight names have to fit below the bars.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Short weekdays below the bars.
@MainActor @AxisContentBuilder private var foodDayAxis: some AxisContent {
    AxisMarks { value in
        AxisValueLabel {
            if let text = value.as(String.self) { Text(text).font(.caption2).foregroundStyle(Palette.axis) }
        }
    }
}

/// Names the bars by colour and by place, so nobody needs to tell the colours apart.
private struct FoodLegend: View {
    struct Item: Identifiable {
        let title: String
        let place: String
        let color: Color
        var id: String { title }
    }

    let items: [Item]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.large) { rows }
            VStack(alignment: .leading, spacing: 4) { rows }
        }
        .accessibilityHidden(true)
    }

    private var rows: some View {
        ForEach(items) { item in
            HStack(spacing: Space.small) {
                Circle().fill(item.color).frame(width: 9, height: 9)
                Text(item.title + " (" + item.place + ")").font(.caption).foregroundStyle(Palette.label)
            }
        }
    }
}
