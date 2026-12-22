import Foundation
import HeraBase

/// Whether there is a number, and if not, why.
public enum BioStatus: Codable, Equatable, Sendable {
    case ready
    /// Every curve needs the age.
    case needsBirthDay
    /// The curves start at 18.
    case tooYoung
    /// A pregnancy changes many values.
    case pregnancy
    /// Fewer than 14 days with watch data ever.
    case tooFewDays(have: Int, need: Int)
    /// Confidence below 40 %: `gaps` says what to add first.
    case tooLittleData
    /// The app's tables could not be read.
    case unavailable
}

/// Why a result was computed between two Mondays. Mark these points in the chart.
public enum BioUpdateReason: String, Codable, CaseIterable, Sendable {
    case blood, answers, measurement, person
}

/// Things worth saying next to the number. Texts: `BioNote.text`.
public enum BioNote: String, Codable, CaseIterable, Sendable {
    /// See `BioPressureReading.isVeryHigh`: show this alone, without years.
    case veryHighBloodPressure
    case possibleInfection, crpBelowLimit, markersFilled, glucoseNotFasting, creatineAndCreatinine, cortisoneAndBlood
    case contraceptionAndCRP, betaBlocker, otherConditions, bmiWithMuscles, nicotineAssumption, sexUnknown
}

/// Values that are shown next to the items but never counted.
public struct BioShownValue: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case hrv, diastolic }
    public var id: Kind
    public var value: Double

    public init(id: Kind, value: Double) {
        self.id = id
        self.value = value
    }
}

/// One line of the result.
public struct BioItem: Codable, Equatable, Identifiable, Sendable {
    public var id: BioItemID
    /// In `unit`. nil when there is no value.
    public var value: Double?
    public var unit: BioUnit
    /// The value of a typical adult of the same age and sex, in `unit`. It gives 0 years.
    public var typical: Double?
    /// Years this item adds (+) or takes away (−). nil when it doesn't count. All items together give `delta`.
    public var years: Double?
    /// 0…1: what is left after shared effects with other items were taken out.
    public var weight: Double
    /// 0…1: how much of the published effect Hera believes.
    public var credibility: Double
    /// 0…1: how fresh and complete the data are.
    public var quality: Double
    public var status: BioDataStatus
    public var basis: BioBasis?
    /// The day of the measurement, sample or answer; for daily values the last day with data.
    public var day: DayKey?
    /// Days, estimates or readings behind the value.
    public var count: Int?
    /// Only for `mvpa`.
    public var zones: BioZoneMinutes?
    /// Only for `smoking`.
    public var smoking: BioSmoking?
    /// Only for `alcohol`: 60 g or more at once at least monthly.
    public var binges: Bool?

    public init(id: BioItemID, value: Double? = nil, unit: BioUnit, typical: Double? = nil, years: Double? = nil,
                weight: Double = 1, credibility: Double = 1, quality: Double = 0, status: BioDataStatus = .missing,
                basis: BioBasis? = nil, day: DayKey? = nil, count: Int? = nil, zones: BioZoneMinutes? = nil,
                smoking: BioSmoking? = nil, binges: Bool? = nil) {
        self.id = id
        self.value = value
        self.unit = unit
        self.typical = typical
        self.years = years
        self.weight = weight
        self.credibility = credibility
        self.quality = quality
        self.status = status
        self.basis = basis
        self.day = day
        self.count = count
        self.zones = zones
        self.smoking = smoking
        self.binges = binges
    }

    public var group: BioGroup { id.group }
    public var isModifiable: Bool { id.isModifiable }
    public var isCounted: Bool { years != nil }
    /// Below this an item counts as typical and shows no years.
    static let typicalYears = 0.05
}

/// What the blood sample says in detail. PhenoAge is only shown here, never as a second headline.
public struct BioBloodSummary: Codable, Equatable, Sendable {
    public struct Marker: Codable, Equatable, Identifiable, Sendable {
        public var marker: PhenoMarker
        /// In the unit of `PhenoMarker` (CRP in mg/dL).
        public var value: Double
        /// Median of the same sex and age.
        public var typical: Double
        /// About how many years the distance from the median counts here.
        public var years: Double
        /// No measured value; the median stands in.
        public var isFilled: Bool
        public var id: String { marker.rawValue }
    }

    public var phenoAge: Double
    /// Uncertainty of the sample in years (one standard deviation).
    public var inputSD: Double
    public var filled: [PhenoMarker]
    public var newestDay: DayKey
    public var oldestDay: DayKey
    public var crpWasBelowLimit: Bool
    public var markers: [Marker]
}

/// Something that would raise the confidence.
public struct BioGap: Codable, Equatable, Identifiable, Sendable {
    public enum Action: String, Codable, CaseIterable, Sendable {
        case wearWatchAtNight, wearWatchByDay, moveOutdoors, measureWaist, measureBloodPressure
        case addBloodTest, completeBloodTest, repeatBloodTest, addLipids, answerQuestions, confirmAnswers, logFood
    }

    public var item: BioItemID
    /// Points of confidence (of 100) it would add.
    public var gain: Double
    public var action: Action
    /// For blood: the values that are still missing.
    public var markers: [PhenoMarker]

    public var id: String { item.rawValue }

    public init(item: BioItemID, gain: Double, action: Action, markers: [PhenoMarker] = []) {
        self.item = item
        self.gain = gain
        self.action = action
        self.markers = markers
    }
}

/// How sure the number is, in words.
public enum BioConfidenceLevel: String, Codable, CaseIterable, Sendable {
    case strong, good, fair, tooLow

    public init(_ confidence: Double) {
        switch confidence {
        case 80...: self = .strong
        case 60..<80: self = .good
        case BioAgeEngine.minimumConfidence..<60: self = .fair
        default: self = .tooLow
        }
    }
}

/// One weekly result: codes and numbers only. Store it as it is; it never changes afterwards, and its inputs let Hera
/// compute the whole history again when the method changes.
public struct BioAgeResult: Codable, Equatable, Identifiable, Sendable {
    /// For example "bioage.v1".
    public var algorithm: String
    /// The Monday this result belongs to. One result per week.
    public var week: DayKey
    /// The day it was computed.
    public var computedOn: DayKey
    /// Empty for a normal Monday.
    public var updates: [BioUpdateReason]
    public var status: BioStatus
    /// Age with decimals on `week`.
    public var calendarAge: Double?
    /// The one number: at which age an average person of the same sex has this risk. nil unless `status` is `.ready`.
    public var heraAge: Double?
    /// `heraAge` − calendar age, before the lower limit of 18. The items add up to it exactly.
    public var delta: Double?
    /// The plain sum before the cap.
    public var rawDelta: Double?
    /// Half of the range in which the number lies with 80 % probability, in years.
    public var halfWidth80: Double?
    /// 0…100.
    public var confidence: Double
    /// Every item, missing ones included, in the order of `BioItemID`. Empty when nothing was calculated.
    public var items: [BioItem]
    /// The two parts of the item `mvpa`.
    public var zones23Years: Double?
    public var zones45Years: Double?
    public var blood: BioBloodSummary?
    public var pace: BioPace?
    /// What to add first, the largest gain in confidence at the top.
    public var gaps: [BioGap]
    public var notes: [BioNote]
    /// Lab values that look wrong and should be checked.
    public var rejected: [BioRejectedValue]
    public var shown: [BioShownValue]
    /// What the result was computed from.
    public var inputs: BioInputs

    public var id: String { week.text }
    public var hasNumber: Bool { heraAge != nil }
    public var confidenceLevel: BioConfidenceLevel { BioConfidenceLevel(confidence) }
    public var phenoAge: Double? { blood?.phenoAge }
    public var phenoFilled: [PhenoMarker] { blood?.filled ?? [] }

    /// The whole number people see. The range is ± 2.7 years at best, so decimals would lie. `MetricID.biologicalAge` has none for the
    /// same reason and rounds the same way.
    public var rounded: Int? { heraAge.map { Int($0.rounded(.toNearestOrEven)) } }

    /// Likely range, ends rounded to half years.
    public var likelyRange: ClosedRange<Double>? {
        guard let heraAge, let halfWidth80 else { return nil }
        let low = max(BioAgeEngine.minimumAge, ((heraAge - halfWidth80) * 2).rounded() / 2)
        return low...max(low, ((heraAge + halfWidth80) * 2).rounded() / 2)
    }

    /// The range in whole years as every page shows it, rounded outwards because it is an estimate itself.
    public var shownRange: ClosedRange<Double>? {
        likelyRange.map { $0.lowerBound.rounded(.down)...$0.upperBound.rounded(.up) }
    }

    public func item(_ id: BioItemID) -> BioItem? { items.first { $0.id == id } }

    public func items(in group: BioGroup) -> [BioItem] { items.filter { $0.group == group } }

    /// Sum of the group's items; nil when none of them counts.
    public func years(of group: BioGroup) -> Double? {
        let known = items(in: group).compactMap(\.years)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    /// Change of the number since an earlier result, for "− 0.4 from last week".
    public func change(since earlier: BioAgeResult) -> Double? {
        guard let heraAge, let before = earlier.heraAge else { return nil }
        return heraAge - before
    }

    /// The same information in the form all scores use.
    public var state: ScoreState {
        switch status {
        case .ready:
            let missing = items.filter { $0.status == .missing && BioAgeEngine.points(of: $0.id) > 0 }.map(\.id.rawValue)
            return missing.isEmpty ? .ready : .partial(missing: missing)
        case .tooFewDays(let have, let need): return .tooEarly(have: have, need: need)
        case .needsBirthDay, .tooYoung, .pregnancy, .tooLittleData, .unavailable: return .noData(.notEnoughHistory)
        }
    }
}

public extension [BioAgeResult] {
    /// Puts a result into the history, replacing the one of the same week. Sorted by week.
    func storing(_ result: BioAgeResult) -> [BioAgeResult] {
        (filter { $0.week != result.week } + [result]).sorted { $0.week < $1.week }
    }
}
