import Foundation
import HeraBase
import HeraBio
import HeraSleep

/// One week of a value that counts for the Biological Age: the number of that week and the years it stood for then.
public struct BioWeekPoint: Equatable, Identifiable, Sendable {
    /// The Monday of the result.
    public var week: DayKey
    /// In the unit of the row.
    public var value: Double
    /// nil when it didn't count in that week, or when there was no Biological Age yet.
    public var years: Double?
    /// Weeks in a row have the same number. After a gap the line starts again.
    public var segment: Int

    public var id: DayKey { week }
    /// Younger, typical or older. nil when it didn't count.
    public var tone: MetricScale.Tone? { years.map(BioScale.tone) }
}

/// The weeks of one value for the chart on its page. Only stored results are read, nothing is calculated again.
public struct BioWeekLine: Equatable, Sendable {
    public var amount: BioAmount
    public var points: [BioWeekPoint]
    public var from: DayKey
    public var to: DayKey
    /// Lines of the grid, in the unit of the row.
    public var axis: [Double]
    /// What 0 years stand for.
    public var typical: Double?

    public static let ranges: [ChartRange] = [.quarter, .half, .year]

    /// - Parameters:
    ///   - result: the one the page shows. Later weeks stay out.
    ///   - history: every stored week, the oldest first.
    public init(_ row: BioRow, of result: BioAgeResult, in history: [BioAgeResult], range: ChartRange,
                gramsPerDrink: Double = Alcohol.defaultGramsPerDrink) {
        amount = BioAmount(row, gramsPerDrink: gramsPerDrink)
        to = result.week + 6
        from = to - ((range.days ?? 364) - 1)
        typical = row.typical
        points = []
        for week in history where week.week >= from && week.week <= result.week {
            // A waist and a BMI are different numbers, so the line starts where today's measure starts.
            guard let known = week.allRows.first(where: { $0.id == row.id }), known.unit == row.unit, let value = known.value, value.isFinite else { continue }
            let isNext = points.last.map { week.week - $0.week == 7 } ?? true
            points.append(BioWeekPoint(week: week.week, value: value, years: week.hasNumber ? known.years : nil,
                                       segment: (points.last?.segment ?? 0) + (isNext ? 0 : 1)))
        }
        let factor = amount.factor, seen = (points.map(\.value) + [typical].compactMap { $0 }).map { $0 * factor }
        axis = ChartData.axis(low: seen.min() ?? 0, high: seen.max() ?? 1, minimumSpan: amount.minimumSpan).map { $0 / factor }
    }

    /// The weeks that carry a sign for younger or older: the last one, and the last one before the side changes. On every week the signs
    /// would make a saw of the line.
    public var signs: Set<DayKey> {
        let turns = zip(points, points.dropFirst()).filter { $0.tone != $1.tone }.map { $0.0.week }
        return Set(turns + points.suffix(1).map(\.week))
    }

    /// The number next to a line of the grid, with as many decimals as the steps need.
    public func axisText(_ value: Double) -> String {
        if amount.unit == .hours { return HeraFormat.duration(minutes: value * 60) }
        let step = axis.count > 1 ? (axis[1] - axis[0]) * amount.factor : 1
        let decimals = (0...2).first { decimals in
            let scaled = step * pow(10, Double(decimals))
            return abs(scaled - scaled.rounded()) < 1e-6
        }
        return HeraFormat.number(value * amount.factor, decimals: decimals ?? 2)
    }

    /// "7h 10m, −0.4 years".
    public func text(_ point: BioWeekPoint) -> String {
        amount.text(point.value) + ", " + (point.years == nil ? BioDataStatus.notCounted.title : BioTexts.years(point.years))
    }

    /// For VoiceOver: where the line starts and ends, instead of a picture.
    public var summary: String {
        guard let first = points.first, let last = points.last else { return tr("No data", "Keine Daten") }
        guard first != last else { return text(last) }
        return tr("From \(text(first)) on \(HeraFormat.day(first.week)) to \(text(last)) on \(HeraFormat.day(last.week))",
                  "Von \(text(first)) am \(HeraFormat.day(first.week)) bis \(text(last)) am \(HeraFormat.day(last.week))")
    }
}
