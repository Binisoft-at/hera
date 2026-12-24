import HeraBase
import Testing
@testable import HeraCore

@Suite("A week of food")
struct FoodWeekTests {
    private let today = DayKey(number: 20_000)

    private func series(_ values: [MetricID: [Int: Double]]) -> [MetricID: MetricSeries] {
        values.mapValues { days in MetricSeries(Dictionary(uniqueKeysWithValues: days.map { (today - $0.key, $0.value) })) }
    }

    @Test("Days without food are gaps, not zero")
    func gaps() {
        let week = FoodWeek(through: today, today: today, series: series([
            .protein: [0: 20, 1: 100, 3: 100], .carbs: [0: 40, 1: 200, 3: 0], .fat: [0: 10, 1: 50], .calories: [0: 320, 1: 1_650, 3: 0],
            .totalEnergy: [0: 900, 1: 2_300, 2: 2_200], .netEnergy: [1: -650],
        ]))
        #expect(week.days.count == 7 && week.days.first?.day == today - 6 && week.days.last?.day == today)
        let empty = week.days[4], yesterday = week.days[5], now = week.days[6]
        #expect(!empty.hasSplit && empty.eaten == nil && empty.burned == 2_200)
        // Fat is unknown three days ago, so no split; zero calories mean nothing was logged.
        #expect(!week.days[3].hasSplit && week.days[3].eaten == nil)
        #expect(yesterday.isWhole && yesterday.eaten == 1_650)
        let shares: [Double] = [yesterday.protein, yesterday.carbs, yesterday.fat].compactMap { $0 }
        #expect(shares.count == 3 && abs(shares.reduce(0, +) - 100) < 0.01)
        #expect(now.hasSplit && !now.isWhole && week.hasPaleSplit && week.hasPaleEaten)
        #expect(week.hasSplit && week.hasEaten && week.netText == nil)
        #expect(week.spokenNet.contains("no data") && week.spokenSplit.contains("no data"))
    }

    @Test("Nothing eaten, nothing to show")
    func empty() {
        let week = FoodWeek(through: today, today: today, series: series([.totalEnergy: [1: 2_300]]))
        #expect(!week.hasSplit && !week.hasEaten && !week.hasPaleEaten)
        #expect(FoodWeek(through: today, today: today, series: [:]).days.count == 7)
    }

    @Test("The sentence speaks about complete days only")
    func sentence() {
        func text(_ net: Double) -> String? { FoodWeek(through: today, today: today, series: series([.netEnergy: [1: net, 2: net, 3: net]])).netText }
        #expect(text(-500)?.contains("500") == true && text(-500)?.contains("less") == true && text(400)?.contains("more") == true)
        #expect(text(-500)?.contains("+") == false && text(400)?.contains("+") == false)
        #expect(text(-120)?.contains("about as much") == true)
        HeraLanguage.$forced.withValue(true) { #expect(text(-500)?.contains("weniger gegessen als verbraucht") == true) }
    }
}
