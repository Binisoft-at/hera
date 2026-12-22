import HeraBase
import HeraBio
import HeraGuide

/// The level of blood pressure readings taken at home, from the guideline of the European Society of Cardiology (2024). Limits
/// for home are lower than in a practice. A level, never a diagnosis.
public enum BloodPressureLevel: Int, CaseIterable, Comparable, Sendable {
    case notElevated, elevated, high

    /// mmHg from which "elevated" and "high" begin.
    static let upperLimits: [Double] = [120, 135]
    static let lowerLimits: [Double] = [70, 85]

    /// The number that lies higher on its own scale decides.
    public init(upper: Double, lower: Double?) {
        func step(_ value: Double, _ limits: [Double]) -> Int { limits.count { Self.shown(value) >= $0 } }
        self = BloodPressureLevel(rawValue: max(step(upper, Self.upperLimits), lower.map { step($0, Self.lowerLimits) } ?? 0)) ?? .notElevated
    }

    /// As it is printed, so 134 never carries the word that begins at 135.
    static func shown(_ value: Double) -> Double { value.rounded(.toNearestOrEven) }

    public static func < (a: BloodPressureLevel, b: BloodPressureLevel) -> Bool { a.rawValue < b.rawValue }

    private var word: StatusWord { StatusTopic.bloodPressure.words[rawValue] }
    public var title: String { word.word.text }
    public var meaning: String { word.meaning.text }
}

/// Both numbers together: the newest day, and the level over several days.
public struct BloodPressureSummary: Equatable, Sendable {
    /// The guideline asks for readings on at least three days. One reading on its own never gets a level.
    public static let minimumDays = 3
    /// Days a reading is shown for, on every page. Its level needs newer ones.
    static let reach = 365

    /// The newest day with a reading; several readings of a day count as their average.
    public let latest: BioPressureReading
    /// The same median Biological Age works with.
    public let median: BioBloodPressure
    /// nil with too few or too old readings.
    public let level: BloodPressureLevel?
    /// The newest reading is so high that the text says to measure again and call a doctor. As long as Biology says it.
    public let isVeryHigh: Bool
    private let isOld: Bool

    /// nil without a reading in the year before `day`.
    public init?(upper: MetricSeries, lower: MetricSeries, on day: DayKey) {
        guard let newest = upper.latest(on: day, within: Self.reach) else { return nil }
        let readings = upper.dictionary(from: newest.day - 90, to: newest.day).map { BioPressureReading(day: $0.key, systolic: $0.value, diastolic: lower[$0.key]) }
        guard let median = BioDailySeries.bloodPressure(readings, endingOn: day) else { return nil }
        latest = BioPressureReading(day: newest.day, systolic: newest.value, diastolic: lower[newest.day])
        self.median = median
        isOld = day - newest.day >= 90
        isVeryHigh = latest.isUrgent(on: day)
        level = isOld || median.days < Self.minimumDays ? nil : BloodPressureLevel(upper: median.systolic, lower: median.diastolic)
    }

    public static var title: String { tr("Blood pressure", "Blutdruck") }

    /// "122/78", or one number when only the upper one is known.
    public static func text(_ upper: Double, _ lower: Double?) -> String {
        [upper, lower].compactMap { $0 }.map { HeraFormat.number($0) }.joined(separator: "/")
    }

    public var latestText: String { Self.text(latest.systolic, latest.diastolic) }
    public var medianText: String { Self.text(median.systolic, median.diastolic) }
    /// The middle values as they are printed.
    public var upper: Double { BloodPressureLevel.shown(median.systolic) }
    public var lower: Double? { median.diastolic.map(BloodPressureLevel.shown) }

    /// "Elevated, over 5 days". nil without a level.
    public var levelText: String? { level.map { tr("\($0.title), over \(median.days) days", "\($0.title), aus \(median.days) Tagen") } }

    /// How many readings are behind the level, or what is missing for one.
    public var basis: String {
        if isOld {
            return tr("Your last reading is more than 3 months old. Measure again on \(Self.minimumDays) days for a level.",
                      "Deine letzte Messung ist mehr als 3 Monate her. Miss wieder an \(Self.minimumDays) Tagen, dann siehst du eine Stufe.")
        }
        guard level != nil else {
            return tr("One reading says little. With readings on \(Self.minimumDays) days Hera shows a level. So far: \(median.days).",
                      "Eine Messung allein sagt wenig. Ab \(Self.minimumDays) Tagen mit Messungen zeigt Hera eine Stufe. Bisher: \(median.days).")
        }
        return tr("The middle value of \(median.days) days with readings in the last 3 months.",
                  "Der mittlere Wert aus \(median.days) Tagen mit Messungen in den letzten 3 Monaten.")
    }

    public static var about: String {
        tr("The levels are for readings at home. They come from the guideline of the European Society of Cardiology of 2024. At the doctor, high starts at 140/90. Best measured sitting, twice in the morning and twice in the evening, on 3 to 7 days. A level is not a diagnosis.",
           "Die Stufen gelten für Messungen daheim. Sie kommen aus der Leitlinie der Europäischen Gesellschaft für Kardiologie von 2024. In der Ordination gilt erst 140/90 als hoch. Miss am besten im Sitzen, zweimal in der Früh und zweimal am Abend, an 3 bis 7 Tagen. Eine Stufe ist keine Diagnose.")
    }
}

public extension MetricScale {
    /// The three levels on the scale of one of the two numbers. Only for the middle value of several days, so `of` doesn't offer it for a single one.
    static func bloodPressure(_ metric: MetricID) -> MetricScale? {
        let limits: [Double]
        switch metric {
        case .systolic: limits = BloodPressureLevel.upperLimits
        case .diastolic: limits = BloodPressureLevel.lowerLimits
        default: return nil
        }
        let range = metric.info.gauge, ends = [range.lowerBound] + limits + [range.upperBound]
        let tones: [Tone] = [.good, .middle, .low]
        let zones = BloodPressureLevel.allCases.map { level in
            Zone(low: ends[level.rawValue], high: ends[level.rawValue + 1], title: level.title, tone: tones[level.rawValue], step: level.rawValue)
        }
        return MetricScale(range: range, zones: zones, step: 1, rounds: true)
    }
}
