import Foundation
import HeraBase

/// An item as the inputs give it, before any curve.
struct BioReading: Equatable {
    var value: BioValue?
    /// The number people see.
    var number: Double?
    var unit: BioUnit
    var basis: BioBasis?
    var rating = BioQuality.Rating.missing
    var day: DayKey?
    var count: Int?
    /// Known error of this input, when it is better known than the item's usual error.
    var noise: Double?
    /// Other sources that count next to `value`, see `blend`.
    var others: [BioShare] = []
}

/// Turns inputs into readings: picks the best source for each item, rates its quality, and drops impossible values.
struct BioReader {
    let inputs: BioInputs
    /// The Monday the result belongs to; ages of samples are counted from here.
    let week: DayKey
    let blood: BioBloodReader
    private(set) var notes: Set<BioNote> = []

    init(_ inputs: BioInputs, week: DayKey) {
        self.inputs = inputs
        self.week = week
        blood = BioBloodReader(inputs.blood, on: week, answers: inputs.answers)
        notes = Self.notes(for: inputs, blood: blood, week: week)
    }

    // MARK: Plausible ranges. They only catch typing errors and broken sensors, so they are wide.

    private static func plausible(_ value: Double?, _ range: ClosedRange<Double>) -> Double? {
        value.flatMap { range.contains($0) ? $0 : nil }
    }

    private static func plausible(_ sample: BioSample?, _ range: ClosedRange<Double>) -> BioSample? {
        sample.flatMap { range.contains($0.value) ? $0 : nil }
    }

    private static func plausible(_ measurement: BioMeasurement?, _ range: ClosedRange<Double>) -> BioMeasurement? {
        measurement.flatMap { range.contains($0.value) ? $0 : nil }
    }

    /// Days since a measurement; one from after the week's Monday counts as brand new.
    private func age(_ day: DayKey) -> Int { max(0, week - day) }

    private func newer(_ a: BioMeasurement?, _ b: BioMeasurement?) -> BioMeasurement? {
        guard let a else { return b }
        guard let b else { return a }
        return b.day > a.day ? b : a
    }

    /// How much each of several sources counts: the first one as far as its quality goes, every later one only for what it
    /// is better. A source that gets old gives way slowly, so nothing jumps on the day it is no longer the freshest.
    private static func gains(_ candidates: [BioReading]) -> [Double] {
        var best = 0.0
        return candidates.map { candidate in
            let gain = max(0, candidate.rating.quality - best)
            best += gain
            return gain
        }
    }

    /// Several sources as one reading. People see the one that counts most, the earlier one when equal, or `shown`.
    private static func blend(_ candidates: [BioReading], _ gains: [Double]? = nil, showing shown: Int? = nil) -> BioReading? {
        let gains = gains ?? Self.gains(candidates), sum = gains.reduce(0, +)
        guard sum > 0, let most = gains.max(), let index = shown ?? gains.firstIndex(of: most) else { return candidates.first }
        var result = candidates[index]
        for candidate in candidates where candidate.rating.quality > result.rating.quality { result.rating = candidate.rating }
        result.others = zip(candidates, gains).enumerated().compactMap { offset, source in
            guard offset != index, source.1 > 0 else { return nil }
            return source.0.value.map { BioShare(value: $0, share: source.1 / sum) }
        }
        return result
    }

    // MARK: All items

    func readings(sample: BioBloodReader.Sample?) -> [BioItemID: BioReading] {
        let strength = self.strength()
        var result: [BioItemID: BioReading] = [
            .sleepDuration: daily(inputs.sleepHours, 1...20, .hours),
            .sleepRegularity: daily(inputs.sleepRegularity, -100...100, .regularity),
            .steps: steps(), .mvpa: zones(), .strength: strength, .vo2max: vo2Max(), .restingHR: restingHeartRate(),
            .bodyComposition: bodyComposition(strengthMinutes: strength.number), .grip: grip(),
            .nutrition: nutrition(), .smoking: smoking(), .alcohol: alcohol(), .psychosocial: psychosocial(),
            .phenoAge: phenoAge(sample), .bloodPressure: bloodPressure(), .lipids: lipids(), .hba1c: hba1c(), .lpa: lipoprotein(),
            .history: history(), .family: family(),
        ]
        // Once PhenoAge and the others are known, HbA1c adds nothing. As the blood test gets old, HbA1c takes over slowly.
        let covered = result[.phenoAge]?.rating.quality ?? 0
        if let sugar = result[.hba1c], sugar.value != nil, covered > 0 {
            result[.hba1c]?.rating = covered < 1 ? sugar.rating.scaled(by: 1 - covered) : BioQuality.Rating(quality: 0, status: .notCounted)
        }
        return result
    }

    // MARK: Watch

    private func daily(_ sample: BioSample?, _ range: ClosedRange<Double>, _ unit: BioUnit, basis: BioBasis = .watch) -> BioReading {
        guard let sample = Self.plausible(sample, range) else { return BioReading(unit: unit) }
        return BioReading(value: .number(sample.value), number: sample.value, unit: unit, basis: basis,
                          rating: BioQuality.daily(days: sample.count), day: sample.lastDay, count: sample.count)
    }

    private func steps() -> BioReading {
        var reading = daily(inputs.stepsPerDay, 0...100_000, .stepsPerDay)
        if inputs.usesWheelchair { reading.rating = BioQuality.Rating(quality: 0, status: .notCounted) }
        return reading
    }

    private func zones() -> BioReading {
        let wholeWeek = 0...Double(7 * 1_440)
        guard let zones = inputs.zoneMinutesPerWeek, [zones.zone2, zones.zone3, zones.zone45].allSatisfy(wholeWeek.contains) else {
            return BioReading(unit: .metHoursPerWeek)
        }
        // A beta blocker holds the heart rate down, so the zones tell only half the story.
        let factor = inputs.answers.takes(.betaBlocker) ? 0.5 : 1
        return BioReading(value: .zones(zones), number: zones.metHours, unit: .metHoursPerWeek, basis: .watch,
                          rating: BioQuality.daily(days: inputs.zoneDays).scaled(by: factor), count: inputs.zoneDays)
    }

    private func strength() -> BioReading {
        let watch = daily(inputs.strengthMinutesPerWeek, 0...5_000, .minutesPerWeek)
        // "No training" is only real when the watch was worn on enough days.
        if watch.rating.quality == 1 { return watch }
        if let answer = inputs.answers.strengthMinutesPerWeek() {
            return BioReading(value: .number(answer.value), number: answer.value, unit: .minutesPerWeek, basis: .questionnaire,
                              rating: BioQuality.answer(age: age(answer.day)), day: answer.day)
        }
        return watch.number == 0 ? BioReading(unit: .minutesPerWeek) : watch
    }

    private func vo2Max() -> BioReading {
        guard let sample = Self.plausible(inputs.vo2Max, 5...100) else { return BioReading(unit: .vo2) }
        let factor = inputs.answers.takes(.betaBlocker) ? 0.5 : 1
        let rating = BioQuality.fitness(estimates: sample.count, age: sample.lastDay.map(age)).scaled(by: factor)
        return BioReading(value: .number(sample.value), number: sample.value, unit: .vo2, basis: .watch, rating: rating,
                          day: sample.lastDay, count: sample.count)
    }

    /// The heart beats about 5 times a minute less asleep than sitting still.
    private static let awakeOffset = 5.0

    private func restingHeartRate() -> BioReading {
        var reading = daily(inputs.restingHeartRate, 25...150, .beatsPerMinute)
        if reading.rating.quality == 0, let asleep = inputs.sleepingHeartRate {
            let awake = BioSample(asleep.value + Self.awakeOffset, count: asleep.count, lastDay: asleep.lastDay)
            let night = daily(awake, 25...150, .beatsPerMinute, basis: .sleepingHeartRate)
            if night.rating.quality > 0 { reading = night }
        }
        if reading.value != nil, inputs.answers.takes(.betaBlocker) {
            reading.rating = BioQuality.Rating(quality: 0, status: .notCounted)
        }
        return reading
    }

    // MARK: Body

    /// A good share of muscle looks like fat in the BMI, so it is not used from this much strength training on.
    static let muscularMinutes = 60.0

    /// One statement about the body: waist and height, then body fat, then BMI, each as far as the ones before it are old.
    /// Waist and body fat are averaged as far as both are fresh.
    private func bodyComposition(strengthMinutes: Double?) -> BioReading {
        let height = Self.plausible(inputs.heightCm ?? inputs.answers.number(.height), 100...250)
        var candidates: [BioReading] = []
        func add(_ kind: BioBodyMeasure.Kind, _ value: Double, _ unit: BioUnit, _ basis: BioBasis, _ day: DayKey) {
            candidates.append(BioReading(value: .body(BioBodyMeasure(kind: kind, value: value)), number: value, unit: unit,
                                         basis: basis, rating: BioQuality.measured(age: age(day)), day: day))
        }
        if let height, let waist = Self.plausible(newer(inputs.waistCm, inputs.answers.measurement(.waist)), 40...250) {
            add(.waistToHeight, waist.value / height, .waistToHeight, .waist, waist.day)
        }
        if let fat = Self.plausible(inputs.bodyFatPercent, 2...70) {
            add(.bodyFat, fat.value, .percent, .bodyFat, fat.day)
        }
        if (strengthMinutes ?? 0) < Self.muscularMinutes, let height,
           let weight = Self.plausible(newer(inputs.weightKg, inputs.answers.measurement(.weight)), 25...400) {
            add(.bodyMassIndex, weight.value / (height / 100 * height / 100), .bodyMassIndex, .bodyMassIndex, weight.day)
        }
        var gains = Self.gains(candidates)
        if candidates.count > 1, candidates[0].basis == .waist, candidates[1].basis == .bodyFat {
            let half = min(candidates[0].rating.quality, candidates[1].rating.quality) / 2
            gains[0] -= half
            gains[1] += half
            if half > 0 { candidates[0].basis = .waistAndBodyFat }
        }
        return Self.blend(candidates, gains) ?? BioReading(unit: .waistToHeight)
    }

    private func grip() -> BioReading {
        guard let grip = Self.plausible(inputs.gripKg, 1...120) else { return BioReading(unit: .kilograms) }
        return BioReading(value: .number(grip.value), number: grip.value, unit: .kilograms, basis: .manual,
                          rating: BioQuality.measured(age: age(grip.day)), day: grip.day)
    }

    private func bloodPressure() -> BioReading {
        guard let pressure = inputs.bloodPressure, let systolic = Self.plausible(pressure.systolic, 60...280) else {
            return BioReading(unit: .mmHg)
        }
        let rating = BioQuality.bloodPressure(readings: pressure.readings, days: pressure.days, age: age(pressure.lastDay))
        return BioReading(value: .number(systolic), number: systolic, unit: .mmHg, basis: .manual, rating: rating,
                          day: pressure.lastDay, count: pressure.readings)
    }

    // MARK: Lifestyle

    /// The Nutrition score needs as many finished days for its own average; fewer say less than the questionnaire.
    static let minimumLoggedDays = 14
    /// The questionnaire's food score is a rough start.
    static let questionnaireFoodQuality = 0.6

    private func nutrition() -> BioReading {
        if let logged = inputs.nutritionScore, logged.count >= Self.minimumLoggedDays {
            let reading = daily(logged, 0...100, .score, basis: .foodLog)
            if reading.value != nil { return reading }
        }
        guard let answer = inputs.answers.nutritionScore() else { return BioReading(unit: .score) }
        return BioReading(value: .number(answer.value), number: answer.value, unit: .score, basis: .questionnaire,
                          rating: BioQuality.answer(age: age(answer.day)).scaled(by: Self.questionnaireFoodQuality), day: answer.day)
    }

    private func smoking() -> BioReading {
        let answer = inputs.answers.smoking(on: week)
        var candidates: [BioReading] = []
        // Cigarettes in the journal mean the person smokes now, whatever the questionnaire said. The more days are written
        // down, the more the journal counts instead of the answer.
        if let logged = Self.plausible(inputs.cigarettesPerDay, 0...200), logged.value > 0, case let rating = BioQuality.daily(days: logged.count),
           rating.quality > 0 {
            var current = answer?.value ?? BioSmoking()
            current.cigarettesPerDay = logged.value
            current.yearsSinceQuitting = nil
            candidates.append(BioReading(value: .smoking(current), number: logged.value, unit: .cigarettesPerDay, basis: .journal, rating: rating,
                                         day: logged.lastDay, count: logged.count))
        }
        if let answer {
            let years = answer.value.yearsSinceQuitting
            candidates.append(BioReading(value: .smoking(answer.value), number: years ?? answer.value.cigarettesPerDay,
                                         unit: years == nil ? .cigarettesPerDay : .yearsSinceQuitting, basis: .questionnaire,
                                         rating: BioQuality.answer(age: age(answer.day)), day: answer.day))
        }
        // "Never smoked" next to added years would be a riddle, so the journal is what people see.
        return Self.blend(candidates, showing: 0) ?? BioReading(unit: .cigarettesPerDay)
    }

    /// The journal as far as it is known, the questionnaire for the rest.
    private func alcohol() -> BioReading {
        var candidates: [BioReading] = []
        if let logged = Self.plausible(inputs.alcoholGramsPerDay, 0...500), case let rating = BioQuality.daily(days: logged.count), rating.quality > 0 {
            let binges = inputs.heavyDrinkingDays.map { $0 > 0 } ?? inputs.answers.bingesMonthly
            candidates.append(BioReading(value: .alcohol(logged.value, binges: binges), number: logged.value, unit: .gramsPerDay,
                                         basis: .journal, rating: rating, day: logged.lastDay, count: logged.count))
        }
        if let answer = inputs.answers.alcoholGramsPerDay() {
            candidates.append(BioReading(value: .alcohol(answer.value, binges: inputs.answers.bingesMonthly), number: answer.value, unit: .gramsPerDay,
                                         basis: .questionnaire, rating: BioQuality.answer(age: age(answer.day)), day: answer.day))
        }
        return Self.blend(candidates) ?? BioReading(unit: .gramsPerDay)
    }

    private func psychosocial() -> BioReading {
        guard let answer = inputs.answers.psychosocial() else { return BioReading(unit: .logHazard) }
        return BioReading(value: .number(answer.value), number: min(answer.value, BioCurves.psychosocialLimit), unit: .logHazard,
                          basis: .questionnaire, rating: BioQuality.answer(age: age(answer.day)), day: answer.day)
    }

    // MARK: Blood

    private func phenoAge(_ sample: BioBloodReader.Sample?) -> BioReading {
        guard let sample else { return BioReading(unit: .years) }
        // Every filled marker costs a tenth of the quality; a likely infection costs half, because CRP and the white
        // cells then describe the infection and not the person.
        let factor = (1 - 0.1 * Double(sample.estimate.filled.count)) * (sample.hasInfectionSign ? 0.5 : 1)
        return BioReading(value: .number(sample.estimate.years), number: sample.estimate.years, unit: .years, basis: .bloodTest,
                          rating: BioQuality.lab(age: blood.age(sample.oldest)).scaled(by: factor), day: sample.newest,
                          noise: sample.estimate.inputSD)
    }

    private func lab(_ marker: String, unit: BioUnit, basis: BioBasis, convert: (Double) -> Double = { $0 }) -> BioReading? {
        guard let found = blood.newest(marker) else { return nil }
        let value = convert(found.value)
        return BioReading(value: .number(value), number: value, unit: unit, basis: basis,
                          rating: BioQuality.lab(age: blood.age(found.day)), day: found.day)
    }

    /// ApoB counts the harmful particles themselves, non-HDL and LDL come close: in this order, each as far as the ones before
    /// it are old.
    private func lipids() -> BioReading {
        let candidates = [
            lab("apob", unit: .mmolPerLiter, basis: .apoB) { BioBlood.ldlEquivalent(apoB: $0) },
            lab("non_hdl", unit: .mmolPerLiter, basis: .nonHDL) { BioBlood.ldlEquivalent(nonHDL: $0) },
            lab("ldl", unit: .mmolPerLiter, basis: .ldl),
        ].compactMap { $0 }
        return Self.blend(candidates) ?? BioReading(unit: .mmolPerLiter)
    }

    private func hba1c() -> BioReading { lab("hba1c", unit: .percent, basis: .bloodTest) ?? BioReading(unit: .percent) }

    /// Inherited, so one value counts for life. The two units are never converted into each other.
    private func lipoprotein() -> BioReading {
        for (marker, unit, basis) in [("lpa", BioUnit.nmolPerLiter, BioBasis.lipoproteinMolar), ("lpa_mass", .mgPerDeciliter, .lipoproteinMass)] {
            // "< 10" is as good as 10 here: the curve starts higher.
            guard let found = blood.values.first(where: { $0.marker == marker }) else { continue }
            return BioReading(value: .lipoprotein(found.value, isMolar: marker == "lpa"), number: found.value, unit: unit, basis: basis,
                              rating: BioQuality.permanent, day: found.day)
        }
        return BioReading(unit: .nmolPerLiter)
    }

    // MARK: Background

    private func history() -> BioReading {
        guard let value = inputs.answers.history() else { return BioReading(unit: .logHazard) }
        let rating = inputs.countsHistory ? BioQuality.permanent : BioQuality.Rating(quality: 0, status: .notCounted)
        return BioReading(value: .number(value), number: value, unit: .logHazard, basis: .questionnaire, rating: rating,
                          day: inputs.answers[.conditions]?.answeredOn)
    }

    private func family() -> BioReading {
        guard let value = inputs.answers.family(on: week) else { return BioReading(unit: .logHazard) }
        return BioReading(value: .number(value), number: value, unit: .logHazard, basis: .questionnaire, rating: BioQuality.permanent)
    }

    // MARK: Notes

    private static func notes(for inputs: BioInputs, blood: BioBloodReader, week: DayKey) -> Set<BioNote> {
        var result: Set<BioNote> = []
        if inputs.hasVeryHighBloodPressure(on: week) { result.insert(.veryHighBloodPressure) }
        let answers = inputs.answers
        let recent = blood.values.filter { blood.age($0.day) < BioQuality.lastDay }
        func has(_ markers: String...) -> Bool { recent.contains { markers.contains($0.marker) } }
        if recent.first(where: { $0.marker == "glucose" })?.isFasting == false { result.insert(.glucoseNotFasting) }
        if answers.takesCreatine, has("creatinine") { result.insert(.creatineAndCreatinine) }
        if answers.takes(.cortisone), has("glucose", "leukocytes") { result.insert(.cortisoneAndBlood) }
        if answers.takes(.contraception), has("crp", "hs_crp") { result.insert(.contraceptionAndCRP) }
        if answers.takes(.betaBlocker) { result.insert(.betaBlocker) }
        if answers.hasOtherConditions { result.insert(.otherConditions) }
        return result
    }
}
