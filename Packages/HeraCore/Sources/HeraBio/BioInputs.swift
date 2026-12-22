import Foundation
import HeraBase

/// An average or median over a window, with what is needed to judge it.
public struct BioSample: Codable, Equatable, Sendable {
    public var value: Double
    /// Days (or, for VO₂max, estimates) with data: in the window of 28 days for daily values, in 90 days for VO₂max.
    public var count: Int
    public var lastDay: DayKey?

    public init(_ value: Double, count: Int, lastDay: DayKey? = nil) {
        self.value = value
        self.count = count
        self.lastDay = lastDay
    }
}

/// A value measured once, by hand or by a scale.
public struct BioMeasurement: Codable, Equatable, Sendable {
    public var value: Double
    public var day: DayKey

    public init(_ value: Double, on day: DayKey) {
        self.value = value
        self.day = day
    }
}

/// Median of the readings of 90 days.
public struct BioBloodPressure: Codable, Equatable, Sendable {
    public var systolic: Double
    /// Shown, not counted.
    public var diastolic: Double?
    public var readings: Int
    /// Different days among the readings.
    public var days: Int
    public var lastDay: DayKey

    public init(systolic: Double, diastolic: Double? = nil, readings: Int, days: Int, lastDay: DayKey) {
        self.systolic = systolic
        self.diastolic = diastolic
        self.readings = readings
        self.days = days
        self.lastDay = lastDay
    }
}

public extension BioPressureReading {
    /// From here on the text says to measure again and call a doctor.
    var isVeryHigh: Bool { Self.isVeryHigh(systolic, diastolic) }
    /// Rounded as it is printed, so an average of 179.5 never stands there as 180 without the text.
    static func isVeryHigh(_ upper: Double, _ lower: Double?) -> Bool {
        upper.rounded(.toNearestOrEven) >= 180 || (lower ?? 0).rounded(.toNearestOrEven) >= 110
    }
    /// Very high and still news: until the end of the week after the reading. Biology and the page of the blood pressure both ask here.
    func isUrgent(on day: DayKey) -> Bool { isVeryHigh && BioWeek.update(for: day) - self.day <= 7 }
}

/// One lab value: marker id of the lab module, canonical unit of that marker, day the blood was taken.
public struct BioBloodValue: Codable, Hashable, Sendable {
    public var marker: String
    public var value: Double
    public var day: DayKey
    /// Printed as "< value".
    public var isBelowLimit: Bool
    /// Only matters for glucose. nil = not stated; then it counts as fasting.
    public var isFasting: Bool?

    public init(marker: String, value: Double, day: DayKey, isBelowLimit: Bool = false, isFasting: Bool? = nil) {
        self.marker = marker
        self.value = value
        self.day = day
        self.isBelowLimit = isBelowLimit
        self.isFasting = isFasting
    }
}

/// Everything Biological Age can use. All of it is optional: what is missing lowers the confidence and widens the
/// range, but never counts as healthy. Build the daily averages with `BioDailySeries`.
public struct BioInputs: Codable, Equatable, Sendable {
    // MARK: Person
    public var birthDay: DayKey?
    /// nil = not stated; then both sexes are averaged and the range gets wider.
    public var sex: BiologicalSex?
    public var heightCm: Double?
    /// Steps mean nothing in a wheelchair, so they are left out.
    public var usesWheelchair: Bool
    /// Known illnesses count unless the person switches this off.
    public var countsHistory: Bool
    /// Days with watch data the person ever had. nil = taken from the counts below.
    public var daysWithData: Int?

    // MARK: Daily values (28 days, see `BioWeek.window`)
    /// Hours asleep per day, naps included.
    public var sleepHours: BioSample?
    /// Sleep regularity index, −100…100, from the sleep engine; `count` = valid pairs of days.
    public var sleepRegularity: BioSample?
    public var stepsPerDay: BioSample?
    public var zoneMinutesPerWeek: BioZoneMinutes?
    /// Days the watch was worn, for `zoneMinutesPerWeek`.
    public var zoneDays: Int
    public var strengthMinutesPerWeek: BioSample?
    /// Median, awake (Apple's resting heart rate).
    public var restingHeartRate: BioSample?
    /// Median, asleep. Used (+ 5 bpm) only without `restingHeartRate`.
    public var sleepingHeartRate: BioSample?
    /// ms. Shown, not counted.
    public var hrv: BioSample?
    /// ml/kg/min. `count` = estimates in the last 90 days.
    public var vo2Max: BioSample?
    /// Hera's Nutrition score, 0…100; `count` = days with food logged.
    public var nutritionScore: BioSample?
    /// Grams of pure alcohol per day from the journal; `count` = days with an entry, zero included.
    public var alcoholGramsPerDay: BioSample?
    /// Days with 60 g or more in the window, from the journal.
    public var heavyDrinkingDays: Int?
    /// Cigarettes per day from the journal.
    public var cigarettesPerDay: BioSample?

    // MARK: Measured now and then
    public var waistCm: BioMeasurement?
    public var bodyFatPercent: BioMeasurement?
    public var weightKg: BioMeasurement?
    /// Best of three tries with the stronger hand, kg.
    public var gripKg: BioMeasurement?
    public var bloodPressure: BioBloodPressure?
    /// The newest reading, up to the day of the result. The median hides a sudden rise, so the warning looks at this one.
    public var latestBloodPressure: BioPressureReading?
    /// All lab values, any marker, any day; the engine picks what it can use.
    public var blood: [BioBloodValue]

    // MARK: Questionnaire
    public var answers: BioAnswers

    public init(birthDay: DayKey? = nil, sex: BiologicalSex? = nil, heightCm: Double? = nil, usesWheelchair: Bool = false,
                countsHistory: Bool = true, daysWithData: Int? = nil, sleepHours: BioSample? = nil,
                sleepRegularity: BioSample? = nil, stepsPerDay: BioSample? = nil, zoneMinutesPerWeek: BioZoneMinutes? = nil,
                zoneDays: Int = 0, strengthMinutesPerWeek: BioSample? = nil, restingHeartRate: BioSample? = nil,
                sleepingHeartRate: BioSample? = nil, hrv: BioSample? = nil, vo2Max: BioSample? = nil,
                nutritionScore: BioSample? = nil, alcoholGramsPerDay: BioSample? = nil, heavyDrinkingDays: Int? = nil,
                cigarettesPerDay: BioSample? = nil, waistCm: BioMeasurement? = nil, bodyFatPercent: BioMeasurement? = nil,
                weightKg: BioMeasurement? = nil, gripKg: BioMeasurement? = nil, bloodPressure: BioBloodPressure? = nil,
                latestBloodPressure: BioPressureReading? = nil, blood: [BioBloodValue] = [], answers: BioAnswers = BioAnswers()) {
        self.birthDay = birthDay
        self.sex = sex
        self.heightCm = heightCm
        self.usesWheelchair = usesWheelchair
        self.countsHistory = countsHistory
        self.daysWithData = daysWithData
        self.sleepHours = sleepHours
        self.sleepRegularity = sleepRegularity
        self.stepsPerDay = stepsPerDay
        self.zoneMinutesPerWeek = zoneMinutesPerWeek
        self.zoneDays = zoneDays
        self.strengthMinutesPerWeek = strengthMinutesPerWeek
        self.restingHeartRate = restingHeartRate
        self.sleepingHeartRate = sleepingHeartRate
        self.hrv = hrv
        self.vo2Max = vo2Max
        self.nutritionScore = nutritionScore
        self.alcoholGramsPerDay = alcoholGramsPerDay
        self.heavyDrinkingDays = heavyDrinkingDays
        self.cigarettesPerDay = cigarettesPerDay
        self.waistCm = waistCm
        self.bodyFatPercent = bodyFatPercent
        self.weightKg = weightKg
        self.gripKg = gripKg
        self.bloodPressure = bloodPressure
        self.latestBloodPressure = latestBloodPressure
        self.blood = blood
        self.answers = answers
    }

    /// The person and their answers. What the profile doesn't know is taken from the answers; measured values are
    /// compared with the answers by date, so the newer one always counts.
    public init(profile: Profile, answers: BioAnswers = BioAnswers()) {
        self.init(birthDay: profile.birthDay, sex: profile.sex, heightCm: profile.heightCm,
                  usesWheelchair: profile.usesWheelchair, answers: answers)
    }
}
