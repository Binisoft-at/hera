import Foundation
import HeraBase

/// One realistic step and what it is linked with. A comparison between groups of people, never a promise.
public struct BioImprovement: Codable, Equatable, Identifiable, Sendable {
    public enum Step: String, Codable, CaseIterable, Sendable {
        case moreSteps, moreEasyCardio, moreIntensity, moreStrength, regularSleep, smallerWaist, lowerBloodPressure
        case lessAlcohol, smokeFree
    }

    public var step: Step
    public var item: BioItemID
    /// Change of Biological Age in years, below 0.
    public var years: Double
    /// Today's value and the one after the step, in the unit of the step (steps, minutes, regularity, cm, mmHg, g, cigarettes).
    public var from: Double
    public var to: Double

    public var id: String { step.rawValue }

    public init(step: Step, item: BioItemID, years: Double, from: Double, to: Double) {
        self.step = step
        self.item = item
        self.years = years
        self.from = from
        self.to = to
    }
}

public extension BioAgeEngine {
    /// "What would help most": every step is calculated through the whole model, because the same step is worth less when
    /// other items already cover part of it. The largest effects first; empty without a number.
    static func improvements(for result: BioAgeResult, limit: Int = 3) -> [BioImprovement] {
        guard result.status == .ready, let age = result.calendarAge, let delta = result.delta, let combiner = BioCombiner.bundled else { return [] }
        let height = result.inputs.heightCm ?? result.inputs.answers.number(.height)
        let steps = BioImprovement.Step.allCases.compactMap { step -> BioImprovement? in
            let item = step.item
            guard let current = result.item(item), current.isCounted else { return nil }
            var range: (from: Double, to: Double)?
            let run = BioRun(result.inputs, week: result.week, age: age, combiner: combiner) { entries in
                guard let value = entries[item]?.value, let changed = step.apply(to: value, heightCm: height, age: age) else { return }
                entries[item]?.value = changed.value
                // The step changes the person, so every source of the item would show it.
                for index in entries[item]?.others.indices ?? 0..<0 {
                    guard let other = entries[item]?.others[index].value, let after = step.apply(to: other, heightCm: height, age: age) else { continue }
                    entries[item]?.others[index].value = after.value
                }
                range = (changed.from, changed.to)
            }
            guard let range else { return nil }
            return BioImprovement(step: step, item: item, years: run.sum.delta - delta, from: range.from, to: range.to)
        }
        return Array(steps.filter { $0.years <= -BioItem.typicalYears }.sorted { $0.years < $1.years }.prefix(max(0, limit)))
    }
}

extension BioImprovement.Step {
    public var item: BioItemID {
        switch self {
        case .moreSteps: .steps
        case .moreEasyCardio, .moreIntensity: .mvpa
        case .moreStrength: .strength
        case .regularSleep: .sleepRegularity
        case .smallerWaist: .bodyComposition
        case .lowerBloodPressure: .bloodPressure
        case .lessAlcohol: .alcohol
        case .smokeFree: .smoking
        }
    }

    /// Sizes most people can reach within a few months. nil when the step makes no sense for this person.
    func apply(to value: BioValue, heightCm: Double?, age: Double) -> (value: BioValue, from: Double, to: Double)? {
        switch (self, value) {
        case (.moreSteps, .number(let x)): return (.number(x + 2_000), x, x + 2_000)
        case (.moreEasyCardio, .zones(var z)):
            let from = z.zone2
            z.zone2 += 60
            return (.zones(z), from, z.zone2)
        case (.moreIntensity, .zones(var z)):
            let from = z.zone45
            z.zone45 += 15
            return (.zones(z), from, z.zone45)
        // 40 minutes a week is where the curve is almost at its best.
        case (.moreStrength, .number(let x)) where x < 40: return (.number(40), x, 40)
        case (.regularSleep, .number(let x)) where x < 100: return (.number(min(100, x + 5)), x, min(100, x + 5))
        case (.smallerWaist, .body(var measure)):
            guard let heightCm, measure.kind == .waistToHeight else { return nil }
            let waist = measure.value * heightCm
            measure.value = (waist - 3) / heightCm
            return (.body(measure), waist, waist - 3)
        // Nobody needs to lower a blood pressure that is already below 120.
        case (.lowerBloodPressure, .number(let x)) where x >= 120: return (.number(x - 5), x, x - 5)
        case (.lessAlcohol, .alcohol(let grams, let binges)) where grams > 0:
            return (.alcohol(max(0, grams - 10), binges: binges), grams, max(0, grams - 10))
        case (.smokeFree, .smoking(let s)) where s.smokesNow:
            return (.smoking(s.stopped(at: age, for: 1)), s.cigarettesPerDay, 0)
        default: return nil
        }
    }
}
