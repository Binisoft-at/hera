import Foundation
import Testing
@testable import HeraCore

/// Glucose is kept in mg/dl. Everything people read and type follows their unit.
@Suite("Glucose in the unit of the person")
struct GlucoseUnitTests {
    private let day = DayKey("2026-12-22")!
    private func inMillimoles(_ body: () throws -> Void) rethrows { try GlucoseUnit.$forced.withValue(.millimoles, operation: body) }

    @Test("Difference to usual, goals and typed values")
    func texts() throws {
        var values = Dictionary(uniqueKeysWithValues: (1...20).map { (day - $0, 90.0) })
        values[day] = 108
        let glance = MetricGlance(.glucoseFasting, series: MetricSeries(values), on: day)
        #expect(MetricDelta(glance)?.text == "+18\u{00A0}mg/dl")
        let goal = ValueGoal(.atMost, 90)
        #expect(GoalHelp.distanceText(goal, metric: .glucoseFasting, current: 108).contains("18\u{00A0}mg/dl"))
        try inMillimoles {
            #expect(MetricDelta(glance)?.text == "+1.0\u{00A0}mmol/l")
            #expect(GoalHelp.distanceText(goal, metric: .glucoseFasting, current: 108).contains("1.0\u{00A0}mmol/l"))
            let step = GoalHelp.step(for: .glucoseFasting)
            #expect(MetricID.glucoseFasting.text(90 + step, withUnit: false) == "5.1" && MetricID.glucoseFasting.text(90, withUnit: false) == "5.0")
            let typed = try #require(SessionDisplay.value("5,5", for: .glucoseFasting))
            #expect(abs(typed - 99.09) < 0.01 && SessionDisplay.typed(typed, for: .glucoseFasting) == "5.5")
            #expect(SessionDisplay.unit(for: .glucoseFasting) == "mmol/l" && SessionDisplay.value("5,5", for: .weight) == 5.5)
        }
    }

    @Test("A measurement comes back as it was typed")
    func measurement() throws {
        let kind = try #require(MeasurementKind.kind(for: .glucoseFasting)), field = kind.fields[0]
        #expect(kind.id == MetricID.glucoseFasting.rawValue && field.kept(95) == 95 && kind.problem([5.5])?.contains("mg/dl") == true)
        inMillimoles {
            #expect(field.scale.decimals == 1 && field.scale.accepts(5.5) && !field.scale.accepts(95))
            #expect(field.text(field.kept(5.6)) == "5.6\u{00A0}mmol/l")
            #expect(kind.problem([95])?.contains("mmol/l") == true && kind.canSave([5.5]))
        }
    }

    @Test("The lines of a chart are round in the shown unit")
    func axis() {
        inMillimoles {
            let lines = ChartData.axis(low: 80, high: 120, metric: .glucoseAverage).map { $0 * GlucoseUnit.factor }
            #expect(lines.count > 1 && lines.allSatisfy { abs($0 * 2 - ($0 * 2).rounded()) < 1e-6 })
        }
    }

    @Test("The table names the unit it uses")
    func export() {
        let series: [MetricID: MetricSeries] = [.glucoseFasting: MetricSeries([day: 100])]
        #expect(DataExport.daily(series).contains("mg/dl"))
        inMillimoles {
            let table = DataExport.daily(series)
            #expect(table.contains("mmol/l") && !table.contains("mg/dl") && table.contains("5.551"))
        }
    }

    @Test("The buddy may say the number the person sees")
    func guarded() {
        inMillimoles {
            let fact = BuddyFact(id: "x", label: LocalText("Fasting glucose", "Glukose nüchtern"), number: 220, format: .metric(.glucoseFasting))
            #expect(NumberGuard.unknownNumbers(in: "It is 12.2 mmol/l.", allowed: AllowedNumbers(facts: [fact])).isEmpty)
            #expect(!NumberGuard.unknownNumbers(in: "It is 220 mg/dl.", allowed: AllowedNumbers(facts: [fact])).isEmpty)
        }
    }
}
