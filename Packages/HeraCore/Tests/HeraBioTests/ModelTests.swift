import Foundation
import Testing
import HeraBase
@testable import HeraBio

@Suite struct ModelTests {
    private let man30 = BioPerson(age: 30, sex: .male)

    @Test func tablesAreComplete() throws {
        let combiner = try Make.combiner()
        #expect(Set(combiner.items.map(\.id)) == Set(BioItemID.allCases) && combiner.items.count == BioItemID.allCases.count)
        #expect(close(combiner.items.reduce(0) { $0 + $1.points }, 100, 1e-9))
        #expect(combiner.curves.model.overlaps.pairs.count == 40)
        #expect(BioBlood.markers.isSuperset(of: PhenoMarker.allCases.map(\.labMarker)))
        for id in BioItemID.allCases { #expect(!id.sources.contains { $0.mark == .unchecked }) }
    }

    @Test func overlapsAreSymmetric() throws {
        let combiner = try Make.combiner()
        for a in BioItemID.allCases { for b in combiner.neighbours(of: a) { #expect(combiner.neighbours(of: b).contains(a)) } }
    }

    /// "Alone": years for a 30-year-old man after credibility, before the overlap weight.
    @Test(arguments: [
        (BioItemID.steps, 3_000.0, 4.03), (.steps, 5_000, 1.63), (.steps, 7_000, 0), (.steps, 9_000, -0.93), (.steps, 12_000, -1.62),
        (.strength, 0, 0.35), (.strength, 30, -0.58), (.strength, 60, -0.89), (.strength, 120, -0.62),
        (.vo2max, 35, 3.60), (.vo2max, 42, 1.13), (.vo2max, 55, -3.46), (.restingHR, 50, -1.30), (.restingHR, 62, 0), (.restingHR, 75, 1.41),
        (.sleepDuration, 5, 0.50), (.sleepDuration, 6, 0.13), (.sleepDuration, 7, -0.13), (.sleepDuration, 8.5, 0.19),
        (.sleepRegularity, 60, 2.47), (.sleepRegularity, 75, 0.63), (.sleepRegularity, 88, -0.46),
        (.bodyComposition, 0.45, -0.21), (.bodyComposition, 0.55, 0.86), (.bodyComposition, 0.62, 2.37),
        (.alcohol, 10, 0), (.alcohol, 40, 0.71), (.alcohol, 70, 2.21), (.bloodPressure, 110, -0.23), (.bloodPressure, 130, 1.16),
        (.bloodPressure, 145, 3.51), (.lipids, 1.8, -1.26), (.lipids, 4.2, 1.54),
    ] as [(BioItemID, Double, Double)])
    func singleCurves(_ item: BioItemID, _ x: Double, _ years: Double) throws {
        #expect(close(try alone(item, Make.value(item, x)), years, 0.0051))
    }

    private func alone(_ item: BioItemID, _ value: BioValue) throws -> Double {
        let combiner = try Make.combiner()
        let credibility = try #require(combiner.item(item)).credibility
        return combiner.curves.difference(item, value, man30) * credibility / combiner.curves.model.k
    }

    @Test func zonesAndSmokingAlone() throws {
        for (zones, years) in [((0.0, 0.0, 0.0), 2.67), ((75, 0, 0), 0.93), ((150, 0, 0), 0.20), ((150, 45, 30), -0.94), ((240, 90, 60), -1.49)] {
            #expect(close(try alone(.mvpa, .zones(BioZoneMinutes(zone2: zones.0, zone3: zones.1, zone45: zones.2))), years, 0.0051))
        }
        // Reference: 90 + 20 + 10 minutes are the 150-minute guideline.
        #expect(BioZoneMinutes.typical.metHours == 8.75)
        for (smoking, years) in [(BioSmoking(cigarettesPerDay: 20, yearsSmoked: 20), 10.6),
                                 (BioSmoking(cigarettesPerDay: 20, yearsSmoked: 20, yearsSinceQuitting: 1), 4.8),
                                 (BioSmoking(cigarettesPerDay: 20, yearsSmoked: 20, yearsSinceQuitting: 10), 0.8),
                                 (BioSmoking(cigarettesPerDay: 5, yearsSmoked: 5), 3.6)] {
            #expect(close(try alone(.smoking, .smoking(smoking)), years, 0.051))
        }
    }

    @Test func nicotineAssumptions() throws {
        let curves = try Make.combiner().curves
        func log(_ smoking: BioSmoking) -> Double { curves.difference(.smoking, .smoking(smoking), man30) }
        let vaping = BioSmoking(vaping: .daily)
        #expect(close(exp(log(vaping)), 1.12, 1e-9) && curves.restsOnAssumption(vaping, age: 30))
        #expect(close(exp(log(BioSmoking(usesPouches: true))), 1.10, 1e-9))
        // The larger one counts, never both.
        let both = BioSmoking(cigarettesPerDay: 15, yearsSmoked: 10, vaping: .heavily)
        #expect(log(both) == log(BioSmoking(cigarettesPerDay: 15, yearsSmoked: 10)) && !curves.restsOnAssumption(both, age: 30))
        // Someone who switched completely: vaping takes over once the cigarettes have faded.
        #expect(close(exp(log(BioSmoking(cigarettesPerDay: 15, yearsSmoked: 10, yearsSinceQuitting: 25, vaping: .daily))), 1.12, 1e-9))
        // Unknown years count in full, never milder.
        #expect(log(BioSmoking(cigarettesPerDay: 15)) == log(BioSmoking(cigarettesPerDay: 15, yearsSmoked: 40)))
    }

    @Test func otherCurvesMatchTheReference() throws {
        let curves = try Make.combiner().curves
        for example in try Fixture.load("bio-random", as: Fixture.Random.self).curves {
            let person = Fixture.Profile(age: example.age, sex: example.sex).person
            let log: Double = switch example.kind {
            case "bodyFat": curves.difference(.bodyComposition, .body(BioBodyMeasure(kind: .bodyFat, value: example.x)), person)
            case "bodyMassIndex": curves.difference(.bodyComposition, .body(BioBodyMeasure(kind: .bodyMassIndex, value: example.x)), person)
            default: curves.difference(.lpa, .lipoprotein(example.x, isMolar: example.kind == "lpaMolar"), person)
            }
            #expect(close(log, example.log, 1e-7), "\(example.kind) \(example.x)")
        }
    }

    // MARK: The whole sum

    @Test func workedExamples() throws {
        let combiner = try Make.combiner()
        for example in try Fixture.load("bio-spec", as: Fixture.Spec.self).heraAge {
            let person = example.profile.person, e = example.expected
            let sum = combiner.sum(example.entries, for: person)
            #expect(close(sum.raw, e.raw) && close(sum.delta, e.delta), "\(example.name)")
            #expect(close(max(18, person.age + sum.delta), e.heraAge, 0.0051), "\(example.name)")
            #expect(close(BioCombiner.rangeFactor * sum.sigma, e.range80, 0.0051), "\(example.name)")
            #expect(close(combiner.confidence(example.entries), e.confidence, 0.051), "\(example.name)")
            #expect(close(sum.zones23, e.zones23) && close(sum.zones45, e.zones45), "\(example.name)")
            for (name, years) in e.items {
                let id = try #require(BioItemID(rawValue: name))
                #expect(close(sum.items[id]?.years, years), "\(example.name) \(name)")
            }
            for (name, weight) in e.weights {
                let id = try #require(BioItemID(rawValue: name))
                #expect(close(sum.items[id]?.weight, weight), "\(example.name) \(name)")
            }
            for group in BioGroup.allCases {
                let years = BioItemID.allCases.filter { $0.group == group }.compactMap { sum.items[$0]?.years }.reduce(0, +)
                #expect(close(years, e.groups[group.rawValue.capitalized] ?? 0), "\(example.name) \(group)")
            }
        }
    }

    @Test func randomPeopleMatchTheReference() throws {
        let combiner = try Make.combiner()
        for (n, example) in try Fixture.load("bio-random", as: Fixture.Random.self).people.enumerated() {
            let entries = example.inputs.entries(quality: example.quality), person = example.profile.person
            let sum = combiner.sum(entries, for: person)
            #expect(close(sum.raw, example.raw, 1e-6) && close(sum.delta, example.delta, 1e-6), "case \(n)")
            #expect(close(max(18, person.age + sum.delta), example.heraAge, 1e-6), "case \(n)")
            #expect(close(BioCombiner.rangeFactor * sum.sigma, example.range80, 1e-6), "case \(n)")
            #expect(close(combiner.confidence(entries), example.confidence, 1e-6), "case \(n)")
            #expect(close(sum.zones23, example.zones[0], 1e-6) && close(sum.zones45, example.zones[1], 1e-6), "case \(n)")
            for (name, item) in example.items {
                let id = try #require(BioItemID(rawValue: name)), weight = try #require(item[0])
                #expect(close(sum.items[id]?.weight, weight, 1e-6), "case \(n) \(name)")
                if let years = item[1] { #expect(close(sum.items[id]?.years, years, 1e-6), "case \(n) \(name)") }
            }
        }
    }

    // MARK: Properties

    @Test func aTypicalPersonIsAsOldAsTheCalendar() throws {
        let combiner = try Make.combiner()
        for sex in BiologicalSex.allCases {
            for age in 20...84 {
                let person = BioPerson(age: Double(age), sex: sex)
                #expect(abs(combiner.sum(try Make.typicalEntries(person), for: person).delta) < 0.01, "\(sex) \(age)")
                #expect(abs(combiner.sum(try Make.typicalEntries(person, optional: true), for: person).delta) < 0.01, "\(sex) \(age)")
            }
        }
    }

    @Test func sumsWeightsAndLimits() throws {
        let combiner = try Make.combiner()
        for (n, example) in try Fixture.load("bio-random", as: Fixture.Random.self).people.enumerated() {
            let entries = example.inputs.entries(quality: example.quality), person = example.profile.person
            let sum = combiner.sum(entries, for: person)
            #expect(close(sum.items.values.compactMap(\.years).reduce(0, +), sum.delta, 1e-9), "case \(n)")
            if let zones = sum.items[.mvpa]?.years { #expect(close(sum.zones23 + sum.zones45, zones, 1e-9), "case \(n)") }
            #expect(sum.items.values.allSatisfy { $0.weight > 0 && $0.weight <= 1 }, "case \(n)")
            #expect(abs(sum.delta) <= 15 && sum.sigma.isFinite && sum.sigma >= BioCombiner.modelSD, "case \(n)")
        }
    }

    /// The spec's own population for these two limits: the core items in ordinary ranges, everything measured. They don't
    /// hold in general: an illness adds its own uncertainty.
    private func ordinaryPerson(_ random: inout Seeded) -> (BioPerson, [BioItemID: BioEntry]) {
        func pick(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &random) }
        let person = BioPerson(age: pick(20...84), sex: Bool.random(using: &random) ? .male : .female)
        let numbers: [(BioItemID, Double)] = [
            (.sleepDuration, pick(4...10)), (.sleepRegularity, pick(45...95)), (.steps, pick(1_000...16_000)), (.strength, pick(0...200)),
            (.vo2max, pick(18...62)), (.restingHR, pick(42...95)), (.bodyComposition, pick(0.38...0.75)), (.nutrition, pick(5...95)),
            (.alcohol, pick(0...80)), (.phenoAge, person.age - 5 + pick(-12...12)), (.bloodPressure, pick(95...175)), (.lipids, pick(1.2...5.5)),
        ]
        var entries = numbers.reduce(into: [BioItemID: BioEntry]()) { $0[$1.0] = BioEntry(value: Make.value($1.0, $1.1), quality: 1) }
        entries[.mvpa] = BioEntry(value: .zones(BioZoneMinutes(zone2: pick(0...300), zone3: pick(0...120), zone45: pick(0...80))), quality: 1)
        let habits = [BioSmoking(), BioSmoking(), BioSmoking(cigarettesPerDay: 10, yearsSmoked: 12), BioSmoking(vaping: .daily)]
        entries[.smoking] = BioEntry(value: .smoking(habits[Int.random(in: 0..<4, using: &random)]), quality: 1)
        return (person, entries)
    }

    @Test func losingDataNeverJumpsOrLooksMoreCertain() throws {
        let combiner = try Make.combiner()
        var random = Seeded(6)
        for n in 0..<300 {
            let (person, entries) = ordinaryPerson(&random)
            let sum = combiner.sum(entries, for: person)
            for id in entries.keys {
                var fewer = entries
                fewer[id] = nil
                let without = combiner.sum(fewer, for: person)
                #expect(BioCombiner.rangeFactor * (sum.sigma - without.sigma) <= 0.35, "case \(n) \(id)")
                var fading = entries
                fading[id]?.quality = 0.01
                #expect(abs(combiner.sum(fading, for: person).delta - without.delta) < 0.15, "case \(n) \(id)")
            }
        }
    }

    @Test func betterValuesNeverRaiseTheAge() throws {
        let combiner = try Make.combiner()
        for age in [22.0, 40, 58, 63, 80] {
            for sex in BiologicalSex.allCases {
                let person = BioPerson(age: age, sex: sex)
                func delta(_ id: BioItemID, _ x: Double) throws -> Double {
                    var entries = try Make.typicalEntries(person)
                    entries[id]?.value = Make.value(id, x)
                    return combiner.sum(entries, for: person).delta
                }
                for (id, values) in [(BioItemID.steps, stride(from: 0.0, to: 20_000, by: 500).map { $0 }),
                                     (.vo2max, stride(from: 10.0, to: 80, by: 2).map { $0 }),
                                     (.bloodPressure, stride(from: 200.0, to: 90, by: -5).map { $0 })] {
                    let deltas = try values.map { try delta(id, $0) }
                    #expect(zip(deltas, deltas.dropFirst()).allSatisfy { $1 <= $0 + 1e-9 }, "\(id) \(age) \(sex)")
                }
            }
        }
    }

    @Test func capKeepsTheOrderAndTheLimit() {
        #expect(BioCombiner.capped(8) == 8 && BioCombiner.capped(-3) == -3)
        #expect(close(BioCombiner.capped(27.306), 14.944))
        #expect(BioCombiner.capped(-27.306) == -BioCombiner.capped(27.306))
        #expect(BioCombiner.capped(1e9) <= 15 && BioCombiner.capped(9) > 8)
    }

    @Test func twoSourcesShareOneItem() throws {
        let curves = try Make.combiner().curves
        let waist = BioValue.body(BioBodyMeasure(kind: .waistToHeight, value: 0.62)), fat = BioValue.body(BioBodyMeasure(kind: .bodyFat, value: 30))
        let alone = (waist: curves.difference(.bodyComposition, waist, man30), fat: curves.difference(.bodyComposition, fat, man30))
        let mixed = curves.difference(.bodyComposition, waist, others: [BioShare(value: fat, share: 0.25)], man30)
        #expect(close(mixed, 0.75 * alone.waist + 0.25 * alone.fat, 1e-12))
        #expect(curves.difference(.bodyComposition, waist, others: [], man30) == alone.waist)
        // Independent errors: half and half is surer than either of them.
        let noise = curves.noiseSlope(.bodyComposition, waist, others: [BioShare(value: waist, share: 0.5)], noise: 0, man30)
        #expect(close(noise, curves.noiseSlope(.bodyComposition, waist, noise: 0, man30) / 2.0.squareRoot(), 1e-12))
    }

    @Test func assumptionsWidenTheRange() throws {
        let combiner = try Make.combiner()
        var entries = try Make.typicalEntries(man30)
        entries[.smoking]?.value = .smoking(BioSmoking(vaping: .heavily))
        let vaping = combiner.sum(entries, for: man30)
        let years = try #require(vaping.items[.smoking]?.years)
        let typical = combiner.sum(try Make.typicalEntries(man30), for: man30)
        #expect(close(vaping.sigma * vaping.sigma - typical.sigma * typical.sigma, 0.36 * years * years, 1e-3))
    }

    @Test func brokenNumbersNeverCrashOrSpread() throws {
        let combiner = try Make.combiner()
        for x in [Double.nan, .infinity, -.infinity, -1e300, 1e300, 0] {
            for id in BioItemID.allCases where id != .mvpa && id != .smoking {
                let entries = [id: BioEntry(value: Make.value(id, x), quality: 1)]
                let delta = combiner.sum(entries, for: man30).delta
                if x.isFinite { #expect(!delta.isNaN && abs(delta) <= 15, "\(id) \(x)") }
            }
        }
        let odd = [BioItemID.steps: BioEntry(value: .number(9_000), quality: .nan), .vo2max: BioEntry(value: .number(45), quality: 7)]
        #expect(combiner.qualities(odd).allSatisfy { (0...1).contains($0) })
        #expect(combiner.sum([:], for: man30).delta == 0)
    }
}
