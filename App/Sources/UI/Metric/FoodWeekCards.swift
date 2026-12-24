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

    private typealias Shares = (protein: Double, carbs: Double, fat: Double)

    var body: some View {
        let week = FoodWeek(through: app.day, today: DayKey(Date()), series: app.health.series)
        if week.hasSplit {
            let plan = app.health.record(app.day)?.nutrition.macros.targetShares, columns = columns(week, plan)
            MetricPanel(tr("The last 7 days", "Die letzten 7 Tage"), detail: tr("Share of the energy", "Anteil an der Energie")) {
                ColumnChart(columns: week.days.map(\.name) + (plan == nil ? [] : [planName]),
                            pieces: columns.flatMap { ColumnChart<ColumnLegend>.stack($0.name, parts($0.shares), opacity: $0.opacity, top: 100) },
                            lines: [0, 50, 100], text: percent, bubble: { name in columns.first { $0.name == name }.map(bubble) }) {
                    ColumnLegend(items: [
                        .init(title: MetricID.fat.title, place: tr("top", "oben"), color: MetricID.fat.foodColor),
                        .init(title: MetricID.carbs.title, place: tr("middle", "Mitte"), color: MetricID.carbs.foodColor),
                        .init(title: MetricID.protein.title, place: tr("bottom", "unten"), color: MetricID.protein.foodColor),
                    ])
                }
                .accessibilityElement()
                .accessibilityLabel(tr("Protein, carbs and fat of the last 7 days", "Eiweiß, Kohlenhydrate und Fett der letzten 7 Tage"))
                .accessibilityValue(week.spokenSplit)
                if week.hasPaleSplit { MetricNote(FoodWeek.paleText) }
            }
        }
    }

    private var planName: String { tr("Plan", "Plan") }

    private struct Column {
        let name: String
        let shares: Shares
        let opacity: Double
    }

    private func columns(_ week: FoodWeek, _ plan: Shares?) -> [Column] {
        let days = week.days.compactMap { day -> Column? in
            guard let protein = day.protein, let carbs = day.carbs, let fat = day.fat else { return nil }
            return Column(name: day.name, shares: (protein, carbs, fat), opacity: day.isWhole ? 1 : 0.6)
        }
        return days + (plan.map { [Column(name: planName, shares: $0, opacity: 0.8)] } ?? [])
    }

    private func parts(_ shares: Shares) -> [(amount: Double, color: Color)] {
        [(shares.protein, MetricID.protein.foodColor), (shares.carbs, MetricID.carbs.foodColor), (shares.fat, MetricID.fat.foodColor)]
    }

    /// In the order of the column, from top to bottom.
    private func bubble(_ column: Column) -> ChartBubble {
        ChartBubble(value: [column.shares.fat, column.shares.carbs, column.shares.protein].map { HeraFormat.number($0) }.joined(separator: " · ") + "\u{00A0}%",
                    moment: column.name, note: [MetricID.fat, .carbs, .protein].map(\.shortTitle).joined(separator: " · "))
    }

    private func percent(_ value: Double) -> String { HeraFormat.number(value) + "\u{00A0}%" }
}

/// What was eaten next to what was burned, for seven days. On the page of net energy.
struct EatenBurnedCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let week = FoodWeek(through: app.day, today: DayKey(Date()), series: app.health.series)
        if week.hasEaten {
            let most = week.days.flatMap { [$0.eaten, $0.burned] }.compactMap { $0 }.max() ?? 0
            MetricPanel(tr("The last 7 days", "Die letzten 7 Tage"), detail: "kcal") {
                ColumnChart(columns: week.days.map(\.name), pieces: bars(week), lines: lines(most),
                            bubble: { name in week.days.first { $0.name == name }.flatMap(bubble) }) {
                    ColumnLegend(items: [
                        .init(title: tr("Eaten", "Gegessen"), place: tr("left", "links"), color: ScoreKind.nutrition.ink),
                        .init(title: tr("Burned", "Verbraucht"), place: tr("right", "rechts"), color: ScoreKind.strain.ink),
                    ])
                }
                .accessibilityElement()
                .accessibilityLabel(tr("Eaten and burned in the last 7 days", "Gegessen und verbraucht in den letzten 7 Tagen"))
                .accessibilityValue(week.spokenNet)
                if let text = week.netText { MetricNote(text) }
                if week.hasPaleEaten { MetricNote(FoodWeek.paleText) }
            }
        }
    }

    private func lines(_ most: Double) -> [Double] {
        ChartData.withoutEmptyTop(ChartData.axis(low: 0, high: most, minimumSpan: 1_000, isWhole: true), high: most, minimumSpan: 1_000)
    }

    private func bars(_ week: FoodWeek) -> [ColumnChart<ColumnLegend>.Piece] {
        // The chart puts the kind that comes first on the left, also when the first day has no food.
        let eaten = week.days.compactMap { day in day.eaten.map { bar(day.name, "eaten", $0, ScoreKind.nutrition.ink.opacity(day.isWhole ? 1 : 0.6)) } }
        // What was burned is measured all day, so only today's bar is unfinished.
        let burned = week.days.compactMap { day in day.burned.map { bar(day.name, "burned", $0, ScoreKind.strain.ink.opacity(day.isOver ? 1 : 0.6)) } }
        return eaten + burned
    }

    private func bar(_ column: String, _ kind: String, _ amount: Double, _ color: Color) -> ColumnChart<ColumnLegend>.Piece {
        .init(column: column, kind: kind, low: 0, high: amount, color: color, isTop: true)
    }

    private func bubble(_ day: FoodWeek.Day) -> ChartBubble? {
        guard day.eaten != nil || day.burned != nil else { return nil }
        func text(_ value: Double?) -> String { value.map { HeraFormat.number($0) } ?? "–" }
        return ChartBubble(value: text(day.eaten) + " · " + text(day.burned), moment: day.name, note: tr("eaten · burned", "gegessen · verbraucht"))
    }
}
