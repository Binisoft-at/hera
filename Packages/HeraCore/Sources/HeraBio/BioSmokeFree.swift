import Foundation
import HeraBase

/// What stopping today is linked with some years later. A comparison between groups of people, never a promise.
public struct BioSmokeFree: Equatable, Identifiable, Sendable {
    /// Whole years after the last cigarette.
    public var after: Int
    /// Change of Biological Age in years against going on like today, below 0.
    public var years: Double
    public var id: Int { after }
}

public extension BioAgeEngine {
    /// How fast stopping pays off when everything else stays the same. Worked out through the whole model like
    /// `improvements`, so the first year is the same number there and here. Empty for people who don't smoke.
    static func smokeFree(in result: BioAgeResult, after years: [Int] = [1, 3, 5, 10]) -> [BioSmokeFree] {
        guard result.status == .ready, let age = result.calendarAge, let delta = result.delta, let combiner = BioCombiner.bundled,
              result.item(.smoking)?.isCounted == true, result.smokesNow else { return [] }
        return years.filter { $0 > 0 }.map { after in
            let run = BioRun(result.inputs, week: result.week, age: age, combiner: combiner) { entries in
                func stop(_ value: BioValue) -> BioValue {
                    guard case .smoking(let smoking) = value, smoking.smokesNow else { return value }
                    return .smoking(smoking.stopped(at: age, for: Double(after)))
                }
                guard var entry = entries[.smoking] else { return }
                entry.value = stop(entry.value)
                // Stopping changes the person, so the journal and the answers would both show it.
                for index in entry.others.indices { entry.others[index].value = stop(entry.others[index].value) }
                entries[.smoking] = entry
            }
            return BioSmokeFree(after: after, years: run.sum.delta - delta)
        }
    }
}

public extension BioAgeResult {
    /// Smokes cigarettes or heated tobacco, from the journal or the answers.
    var smokesNow: Bool { item(.smoking)?.smoking?.smokesNow == true }
}

extension BioSmoking {
    /// The same person some years after stopping today.
    func stopped(at age: Double, for years: Double) -> BioSmoking {
        var copy = self
        copy.yearsSinceQuitting = years
        copy.ageAtQuitting = age
        return copy
    }
}
