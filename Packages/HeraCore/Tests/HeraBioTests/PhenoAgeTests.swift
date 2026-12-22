import Foundation
import Testing
import HeraBase
@testable import HeraBio

@Suite struct PhenoAgeTests {
    private let caseA: [PhenoMarker: Double] = [.albumin: 46, .creatinine: 80, .glucose: 4.9, .crp: 0.05, .lymphocytes: 33, .mcv: 89,
                                                .rdw: 12.6, .alp: 65, .leukocytes: 6]

    /// The formula's 10-year risk. The app never shows it.
    private func risk(_ sum: Double, _ model: BioModel) -> Double {
        1 - exp(-model.phenoAge.gompertzNumerator * exp(sum) / model.phenoAge.gompertzGamma)
    }

    /// The published chain risk → age, as printed. The app uses the solved form.
    private func longForm(_ sum: Double, _ model: BioModel) -> Double {
        model.phenoAge.ageModelOffset + log(-model.phenoAge.ageModelFactor * log(1 - risk(sum, model))) / model.k
    }

    @Test func workedExamples() throws {
        let model = try #require(BioModel.bundled)
        for example in try Fixture.load("bio-spec", as: Fixture.Spec.self).phenoAge {
            let values = try PhenoMarker.values(example.in)
            let sum = try #require(PhenoAge.linearSum(values, age: example.age, model: model.phenoAge))
            #expect(close(sum, example.xb, 1e-6), "\(example.name)")
            #expect(close(risk(sum, model), example.mortality10y, 1e-8), "\(example.name)")
            let years = try #require(PhenoAge.years(values, age: example.age))
            #expect(close(years, example.phenoAge, 1e-4), "\(example.name)")
            #expect(close(longForm(sum, model), years, 1e-9), "\(example.name)")
            #expect(close(142.465306 + sum / 0.090165, years, 1e-5), "\(example.name)")
        }
    }

    @Test func survivesARiskOfOne() throws {
        var values = caseA
        values[.glucose] = 25
        values[.leukocytes] = 25
        values[.rdw] = 25
        let model = try #require(BioModel.bundled), sum = try #require(PhenoAge.linearSum(values, age: 84, model: model.phenoAge))
        #expect(risk(sum, model) == 1 && !longForm(sum, model).isFinite)
        #expect(try #require(PhenoAge.years(values, age: 84)).isFinite)
    }

    @Test func partialExamples() throws {
        var noCRP = caseA
        noCRP[.crp] = nil
        let below = try #require(PhenoAge.estimate(noCRP, crpBelow: 0.5, age: 30, sex: .male))
        #expect(close(below.years, 21.5147, 1e-4) && close(below.inputSD, 1.876) && below.filled.isEmpty)
        let filled = try #require(PhenoAge.estimate(noCRP, age: 30, sex: .male))
        #expect(close(filled.years, 21.3516, 1e-4) && close(filled.inputSD, 2.024) && filled.filled == [.crp])
        var three = noCRP
        three[.glucose] = nil
        three[.leukocytes] = nil
        #expect(PhenoAge.estimate(three, age: 30, sex: .male) == nil)
        var noRDW = caseA
        noRDW[.rdw] = nil
        #expect(PhenoAge.estimate(noRDW, age: 30, sex: .male) == nil)
        // A limit above 10 mg/L says too little and counts as missing.
        #expect(PhenoAge.estimate(noCRP, crpBelow: 1.5, age: 30, sex: .male) == filled)
    }

    @Test func randomPartialSamplesMatchTheReference() throws {
        for (n, sample) in try Fixture.load("bio-random", as: Fixture.Random.self).partial.enumerated() {
            let result = PhenoAge.estimate(try PhenoMarker.values(sample.values), crpBelow: sample.crpBelow, age: sample.age,
                                           sex: sample.sex == "m" ? .male : .female)
            guard let years = sample.years, let sd = sample.sd else {
                #expect(result == nil, "case \(n)")
                continue
            }
            #expect(close(result?.years, years, 1e-6) && close(result?.inputSD, sd, 1e-6), "case \(n)")
            #expect(Set(result?.filled ?? []) == Set(sample.filled.compactMap(PhenoMarker.init(reference:))), "case \(n)")
        }
    }

    @Test func agesAndBrokenNumbers() {
        #expect(PhenoAge.estimate(caseA, age: 19.9, sex: .male) == nil)
        #expect(PhenoAge.estimate(caseA, age: 84.1, sex: .male) == nil)
        #expect(PhenoAge.years([:], age: 30) == nil)
        #expect(PhenoAge.years(caseA, age: .nan) == nil)
        var broken = caseA
        broken[.mcv] = .nan
        #expect(PhenoAge.years(broken, age: 30) == nil)
        broken[.mcv] = .infinity
        #expect(PhenoAge.estimate(broken, age: 30, sex: .male) == nil)
    }

    // MARK: Mistakes found in public code

    @Test func trapsOfOtherImplementations() throws {
        let model = try #require(BioModel.bundled)
        let right = try #require(PhenoAge.years(caseA, age: 30))
        // ln(1 + CRP) instead of ln(CRP).
        var wrong = caseA
        wrong[.crp] = 1.05
        #expect(close(try #require(PhenoAge.years(wrong, age: 30)) - right, 3.2, 0.05))
        // mg/L taken as mg/dL.
        wrong[.crp] = 0.5
        #expect(close(try #require(PhenoAge.years(wrong, age: 30)) - right, 2.44, 0.01))
        // The RDW coefficient 0.3356 of one package.
        let rdw = try #require(model.phenoAge.coefficients["rdw"])
        #expect(close((0.3356 - rdw) * 12.6 / 0.090165, 0.70, 0.01))
        // RDW-SD taken as RDW-CV.
        wrong = caseA
        wrong[.rdw] = 40
        #expect(try #require(PhenoAge.years(wrong, age: 30)) - right > 90)
        // Lymphocytes as a count instead of a share.
        wrong = caseA
        wrong[.lymphocytes] = 33 * 6 / 100
        #expect(close(try #require(PhenoAge.years(wrong, age: 30)) - right, 4, 0.2))
        // The other printed divisor.
        let sum = try #require(PhenoAge.linearSum(caseA, age: 30, model: model.phenoAge))
        #expect(close(141.50225 + log(0.0055305 * 1.51714 / 0.007692696) / 0.09165 + sum / 0.09165, 22.38, 0.01))
    }
}
