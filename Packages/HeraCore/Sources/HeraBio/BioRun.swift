import Foundation
import HeraBase

/// One calculation: readings, sum and details for a person, or the average of both sexes when the sex is not known.
struct BioRun {
    let reader: BioReader
    let combiner: BioCombiner
    let people: [BioPerson]
    let sum: BioSum
    /// One per person: the cap bends each sum by its own factor.
    let capScales: [Double]
    private let readings: [[BioItemID: BioReading]]
    private let entries: [[BioItemID: BioEntry]]
    private let samples: [BioBloodReader.Sample]

    /// `change` edits the values before they are added up, for "what if".
    init(_ inputs: BioInputs, week: DayKey, age: Double, combiner: BioCombiner,
         changing change: ((inout [BioItemID: BioEntry]) -> Void)? = nil) {
        let sex = inputs.sex ?? inputs.answers.sex
        let reader = BioReader(inputs, week: week)
        let people = (sex.map { [$0] } ?? BiologicalSex.allCases).map { BioPerson(age: age, sex: $0) }
        // Filled markers differ by sex; when they are too uncertain for one of them, there is no blood age for the average.
        let found = people.compactMap { reader.blood.phenoSample(for: $0) }
        let samples = found.count == people.count ? found : []
        let readings = people.indices.map { reader.readings(sample: samples.isEmpty ? nil : samples[$0]) }
        let entries = readings.map { readings in
            var result = readings.compactMapValues { reading -> BioEntry? in
                guard let value = reading.value, reading.rating.quality > 0 else { return nil }
                return BioEntry(value: value, quality: reading.rating.quality, noise: reading.noise, others: reading.others)
            }
            change?(&result)
            return result
        }
        self.reader = reader
        self.combiner = combiner
        self.people = people
        self.samples = samples
        self.readings = readings
        self.entries = entries
        let sums = zip(entries, people).map { combiner.sum($0, for: $1) }
        sum = Self.average(sums)
        capScales = sums.map(\.capScale)
    }

    /// Only what a watch measures by itself, at full quality, for the pace.
    static func watchEntries(_ inputs: BioInputs, week: DayKey) -> [BioItemID: BioEntry] {
        var watch = inputs
        watch.blood = []
        let readings = BioReader(watch, week: week).readings(sample: nil)
        return readings.compactMapValues { reading in
            guard reading.basis?.isWatch == true, let value = reading.value, reading.rating.quality > 0 else { return nil }
            return BioEntry(value: value, quality: 1)
        }
    }

    private static func average(_ sums: [BioSum]) -> BioSum {
        guard sums.count > 1 else { return sums.first ?? BioSum() }
        func mean(_ value: (BioSum) -> Double) -> Double { sums.reduce(0) { $0 + value($1) } / Double(sums.count) }
        var result = BioSum(raw: mean(\.raw), delta: mean(\.delta), sigma: mean(\.sigma) + BioAgeEngine.unknownSexSD,
                            zones23: mean(\.zones23), zones45: mean(\.zones45), capScale: mean(\.capScale))
        for id in BioItemID.allCases {
            let items = sums.compactMap { $0.items[id] }
            result.items[id] = BioSum.Item(weight: Stats.mean(items.map(\.weight)) ?? 1, years: Stats.mean(items.compactMap(\.years)))
        }
        return result
    }

    /// The same for both sexes: it only depends on what is there.
    var confidence: Double { entries.first.map(combiner.confidence) ?? 0 }

    /// Sources that count next to the value people see.
    func others(of id: BioItemID) -> [BioShare] { readings.first?[id]?.others ?? [] }

    // MARK: Items

    var items: [BioItem] {
        BioItemID.allCases.map { id in
            let known = readings.compactMap { $0[id] }
            let first = known.first ?? BioReading(unit: .score)
            let counted = sum.items[id]
            var item = BioItem(id: id, value: Stats.mean(known.compactMap(\.number)), unit: first.unit,
                               typical: Stats.mean(people.compactMap { typical(id, first, $0) }), years: counted?.years,
                               weight: counted?.weight ?? 1, credibility: combiner.item(id)?.credibility ?? 0,
                               quality: first.rating.quality, status: first.rating.status, basis: first.basis,
                               day: first.day, count: first.count)
            switch first.value {
            case .zones(let zones): item.zones = zones
            case .smoking(let smoking): item.smoking = smoking
            case .alcohol(_, let binges): item.binges = binges
            default: break
            }
            return item
        }
    }

    private func typical(_ id: BioItemID, _ reading: BioReading, _ person: BioPerson) -> Double? {
        let curves = combiner.curves, t = curves.model.typical
        switch id {
        case .sleepDuration: return BioCurves.typicalSleepHours
        case .sleepRegularity: return BioCurves.typicalRegularity
        case .steps: return curves.typicalSteps(person.age)
        case .mvpa: return BioZoneMinutes.typical.metHours
        case .strength: return BioCurves.typicalStrengthMinutes
        case .vo2max: return t.vo2Max(person)
        case .restingHR: return t.restingHeartRate(person)
        case .bodyComposition:
            switch reading.basis {
            case .bodyFat: return t.bodyFat(person)
            case .bodyMassIndex: return BioCurves.typicalBodyMassIndex
            default: return t.waistToHeight(person)
            }
        case .grip: return t.grip(person)
        case .nutrition: return BioCurves.typicalNutrition
        // The typical person never smoked, so only cigarettes per day have a typical value.
        case .smoking: return reading.unit == .cigarettesPerDay ? 0 : nil
        case .alcohol: return 0
        case .phenoAge: return person.age + t.phenoGap(person)
        case .bloodPressure: return t.systolic(person)
        case .lipids: return t.ldl(person)
        case .hba1c: return t.hba1c(person)
        // Where the two curves reach the typical adult's +1 %.
        case .lpa: return reading.unit == .mgPerDeciliter ? 20 : 47
        case .psychosocial, .history, .family: return nil
        }
    }

    // MARK: Blood in detail

    var blood: BioBloodSummary? {
        guard let first = samples.first, let years = Stats.mean(samples.map(\.estimate.years)),
              let inputSD = Stats.mean(samples.map(\.estimate.inputSD)) else { return nil }
        let quality = entries.first?[.phenoAge]?.quality ?? 0
        let share = quality * (sum.items[.phenoAge]?.weight ?? 1) * sum.capScale
        let markers = PhenoMarker.allCases.compactMap { marker -> BioBloodSummary.Marker? in
            let lines = zip(people, samples).compactMap { line(marker, $0, $1, share: share) }
            guard var result = lines.first, let value = Stats.mean(lines.map(\.value)), let typical = Stats.mean(lines.map(\.typical)),
                  let years = Stats.mean(lines.map(\.years)) else { return nil }
            (result.value, result.typical, result.years) = (value, typical, years)
            return result
        }
        return BioBloodSummary(phenoAge: years, inputSD: inputSD, filled: first.estimate.filled, newestDay: first.newest,
                               oldestDay: first.oldest, crpWasBelowLimit: first.crpWasBelowLimit, markers: markers)
    }

    /// Distance from the median × coefficient, in years as this item counts. The rest of the item's years comes from the
    /// age inside the formula.
    private func line(_ marker: PhenoMarker, _ person: BioPerson, _ sample: BioBloodReader.Sample, share: Double) -> BioBloodSummary.Marker? {
        let model = combiner.curves.model
        guard let factor = model.phenoAge.coefficients[marker.rawValue],
              let median = PhenoAge.medians(age: person.age, sex: person.sex, model: model)?[marker.rawValue]?.median else { return nil }
        let value = sample.values[marker] ?? median
        let distance = marker == .crp ? log(max(value, PhenoAge.crpFloor)) - log(median) : value - median
        let years = factor * distance / model.k * model.phenoAge.worth.points(person.age) * share
        return BioBloodSummary.Marker(marker: marker, value: value, typical: median, years: years,
                                      isFilled: sample.estimate.filled.contains(marker))
    }

    // MARK: Notes and gaps

    var notes: [BioNote] {
        var result = reader.notes
        if let sample = samples.first {
            if sample.hasInfectionSign { result.insert(.possibleInfection) }
            if sample.crpWasBelowLimit { result.insert(.crpBelowLimit) }
            // "Missing" is only right for a value that no other note explains.
            var missing = Set(sample.estimate.filled)
            if result.contains(.creatineAndCreatinine) { missing.remove(.creatinine) }
            if result.contains(.cortisoneAndBlood) { missing.subtract([.glucose, .leukocytes]) }
            if result.contains(.glucoseNotFasting) { missing.remove(.glucose) }
            if !missing.isEmpty { result.insert(.markersFilled) }
        }
        if people.count > 1 { result.insert(.sexUnknown) }
        guard let readings = readings.first else { return BioNote.allCases.filter(result.contains) }
        if readings[.bodyComposition]?.value == nil, (readings[.strength]?.number ?? 0) >= BioReader.muscularMinutes,
           reader.inputs.weightKg != nil || reader.inputs.answers.number(.weight) != nil {
            result.insert(.bmiWithMuscles)
        }
        if case .smoking(let smoking)? = readings[.smoking]?.value, let person = people.first,
           combiner.curves.restsOnAssumption(smoking, age: person.age) {
            result.insert(.nicotineAssumption)
        }
        return BioNote.allCases.filter(result.contains)
    }

    /// Less than this many points is not worth a line.
    private static let minimumGain = 0.5

    var gaps: [BioGap] {
        guard let readings = readings.first, let person = people.first else { return [] }
        var result: [BioGap] = []
        for item in combiner.items where item.points > 0 {
            guard let reading = readings[item.id], reading.rating.status != .notCounted else { continue }
            // Nobody can give these: a blood age outside the formula's ages, or full quality while on a beta blocker.
            if item.id == .phenoAge, !PhenoAge.ages.contains(person.age) { continue }
            let isHalved = reader.inputs.answers.takes(.betaBlocker) && (item.id == .vo2max || item.id == .mvpa)
            let gain = item.points * ((isHalved ? 0.5 : 1) - reading.rating.quality)
            guard gain >= Self.minimumGain else { continue }
            let (action, markers) = self.action(for: item.id, reading)
            // The blood test is complete except for values that can't count for this person. The notes say why.
            if action == .completeBloodTest, markers.isEmpty { continue }
            result.append(BioGap(item: item.id, gain: gain, action: action, markers: markers))
        }
        // Equal gains keep the order of the items, so the list never flickers.
        return result.enumerated().sorted { ($1.element.gain, $0.offset) < ($0.element.gain, $1.offset) }.map(\.element)
    }

    /// Without the values that don't count because of a supplement or a medicine. Asking for creatinine again wouldn't help somebody who takes creatine.
    private func useful(_ missing: [PhenoMarker]) -> [PhenoMarker] {
        let answers = reader.inputs.answers
        return missing.filter { marker in
            switch marker {
            case .creatinine: !answers.takesCreatine
            case .glucose, .leukocytes: !answers.takes(.cortisone)
            default: true
            }
        }
    }

    private func action(for id: BioItemID, _ reading: BioReading) -> (BioGap.Action, [PhenoMarker]) {
        switch id {
        case .sleepDuration, .sleepRegularity: return (.wearWatchAtNight, [])
        case .steps, .mvpa, .restingHR: return (.wearWatchByDay, [])
        case .strength: return (reading.value == nil && reader.inputs.answers.isEmpty ? .answerQuestions : .wearWatchByDay, [])
        case .vo2max: return (.moveOutdoors, [])
        case .bodyComposition: return (.measureWaist, [])
        case .nutrition: return (reading.value == nil ? .answerQuestions : .logFood, [])
        case .bloodPressure: return (.measureBloodPressure, [])
        case .lipids: return (.addLipids, [])
        case .phenoAge:
            if reading.value != nil {
                let isIncomplete = samples.first?.estimate.filled.isEmpty == false && reading.rating.status == .upToDate
                return isIncomplete ? (.completeBloodTest, useful(samples.first?.estimate.filled ?? [])) : (.repeatBloodTest, [])
            }
            let missing = reader.blood.missingMarkers()
            return missing.count == PhenoMarker.allCases.count ? (.addBloodTest, missing) : (.completeBloodTest, useful(missing))
        case .smoking, .alcohol, .grip, .psychosocial, .hba1c, .lpa, .history, .family:
            return (reading.value == nil ? .answerQuestions : .confirmAnswers, [])
        }
    }
}
