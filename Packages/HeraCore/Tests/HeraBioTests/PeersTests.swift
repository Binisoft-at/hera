import Foundation
import Testing
import HeraBase
@testable import HeraBio

/// The words about where a number comes from, checked against how the series are really summed up.
@Suite struct PeersTests {
    private let monday = Make.monday, end = Make.sunday

    private func row(_ id: String, _ result: BioAgeResult) throws -> BioRow { try #require(result.allRows.first { $0.id == id }) }
    private func window(_ id: String, _ result: BioAgeResult) throws -> String? { try result.window(of: row(id, result)) }

    /// The same number every day for 200 days.
    private func daily(_ value: Double) -> [DayKey: Double] { Dictionary(uniqueKeysWithValues: (0..<200).map { (end - $0, value) }) }

    private func filled(_ change: (inout BioDailySeries) -> Void) -> BioAgeResult {
        var series = BioDailySeries(wornDays: Set((0..<200).map { end - $0 }), asleepMinutes: daily(430), steps: daily(8_000), zone2Minutes: daily(10),
                                    zone3Minutes: daily(4), zone45Minutes: daily(1), strengthMinutes: daily(12), restingHeartRate: daily(58),
                                    alcoholGrams: daily(4))
        change(&series)
        var inputs = Make.fitMan()
        series.fill(&inputs, for: monday)
        return Make.result(inputs)
    }

    @Test func dailyValuesNameTheirWindow() throws {
        let result = filled { _ in }
        #expect(try window("sleepDuration", result) == "Average of 4 weeks up to 1 March")
        #expect(try window("steps", result) == "Average of 4 weeks up to 1 March")
        for id in ["zones23", "zones45", "strength"] { #expect(try window(id, result) == "Per week, average of 4 weeks up to 1 March") }
        #expect(try window("restingHR", result) == "Middle value of 4 weeks up to 1 March")
        #expect(try window("alcohol", result) == "Average of the days with an entry, 4 weeks up to 1 March")
        #expect(try window("smoking", result) == "From your answers of 10 February")
        #expect(try window("bodyComposition", result) == "Measured on 18 February")
        #expect(try window("phenoAge", result) == "Blood test of 20 February" && window("lipids", result) == "Blood test of 20 February")
    }

    /// VO₂max: the median of four weeks when there is an estimate in them, otherwise only the newest of three months.
    @Test func fitnessSaysWhichEstimatesCount() throws {
        let fresh = filled { $0.vo2Max = [end - 60: 40, end - 27: 44, end - 2: 48, end - 1: 46] }
        #expect(try row("vo2max", fresh).value == 46 && window("vo2max", fresh) == "Middle value of 4 weeks up to 1 March")
        let edge = filled { $0.vo2Max = [end - 60: 40, end - 27: 44] }
        #expect(try row("vo2max", edge).value == 44 && window("vo2max", edge) == "Middle value of 4 weeks up to 1 March")
        let old = filled { $0.vo2Max = [end - 60: 40, end - 28: 44] }
        #expect(try row("vo2max", old).value == 44 && window("vo2max", old) == "Latest estimate, 1 February")
    }

    @Test func pressureCoversThreeMonths() throws {
        func result(_ days: [Int]) -> BioAgeResult { filled { $0.bloodPressure = days.map { BioPressureReading(day: end - $0, systolic: 120) } } }
        #expect(try window("bloodPressure", result([1, 40, 89])) == "Middle value of 3 months up to 1 March")
        #expect(try window("bloodPressure", result([90, 100])) == "Middle value of 3 months up to 1 December 2025")
    }

    @Test func otherSourcesSaySo() throws {
        var asleep = Make.fitMan()
        asleep.restingHeartRate = nil
        asleep.sleepingHeartRate = Make.daily(50)
        #expect(try window("restingHR", Make.result(asleep))?.hasPrefix("Estimated from your pulse asleep") == true)
        var both = Make.fitMan()
        both.bodyFatPercent = BioMeasurement(20, on: monday - 5)
        #expect(try window("bodyComposition", Make.result(both)) == "Measured on 18 February. Your body fat counts too.")
        var scale = Make.fitMan()
        scale.waistCm = nil
        scale.strengthMinutesPerWeek = Make.daily(20)
        scale.weightKg = BioMeasurement(80, on: monday - 2)
        let result = Make.result(scale)
        #expect(try window("bodyComposition", result) == "From your weight on 28 February" && result.peers(of: row("bodyComposition", result)) == .adults)
        #expect(try window("bloodPressure", Make.result(Make.watchOnly())) == nil)
    }

    /// A row whose typical value moves with the age or the sex says so, and one that doesn't never claims it.
    @Test func theComparisonIsTheOneThatIsCalculated() throws {
        func person(_ years: Int, _ sex: BiologicalSex) -> BioAgeResult {
            var inputs = Make.fitMan()
            inputs.birthDay = DayKey(year: 2026 - years, month: 3, day: 2)
            inputs.sex = sex
            inputs.gripKg = BioMeasurement(40, on: monday - 3)
            inputs.blood += [BioBloodValue(marker: "hba1c", value: 5.3, day: monday - 10), BioBloodValue(marker: "lpa", value: 40, day: monday - 9)]
            return Make.result(inputs)
        }
        let young = person(40, .male), old = person(70, .male), woman = person(40, .female)
        for row in young.allRows where row.item.id != .smoking && row.item.id != .alcohol {
            guard let typical = row.typical, let peers = young.peers(of: row) else { continue }
            let later = try #require(self.row(row.id, old).typical), other = try #require(self.row(row.id, woman).typical)
            let byAge = abs(later - typical) > 1e-9, bySex = abs(other - typical) > 1e-9
            switch peers {
            case .people: #expect(byAge && bySex, "\(row.id)")
            case .sex: #expect(!byAge && bySex, "\(row.id)")
            case .adultsLike: #expect(byAge && !bySex, "\(row.id)")
            case .adults: #expect(!byAge && !bySex, "\(row.id)")
            case .neverSmoked, .noAlcohol: Issue.record("\(row.id)")
            }
        }
    }

    @Test func theSentenceNamesAgeAndSex() throws {
        var inputs = Make.fitMan()
        let man = Make.result(inputs)
        #expect(try man.peers(of: row("vo2max", man))?.sentence == "Compared with men aged 25 to 35.")
        #expect(try man.peers(of: row("restingHR", man))?.sentence == "Compared with men of any age.")
        #expect(try man.peers(of: row("steps", man))?.sentence == "Compared with adults under 55.")
        #expect(try man.peers(of: row("zones23", man))?.title == "Typical for adults" && man.peers(of: row("smoking", man)) == .neverSmoked)
        inputs.sex = nil
        inputs.birthDay = DayKey(year: 1936, month: 3, day: 2)
        let unknown = Make.result(inputs)
        #expect(try unknown.peers(of: row("vo2max", unknown))?.sentence == "Compared with women and men aged 70 to 80.")
        #expect(try unknown.peers(of: row("steps", unknown))?.sentence == "Compared with adults from 65 on.")
        let fitness = try row("vo2max", man), pulse = try row("restingHR", man), daily = filled { _ in }, steps = try row("steps", daily)
        HeraLanguage.$forced.withValue(true) {
            #expect(man.peers(of: fitness)?.sentence == "Verglichen mit Männern zwischen 25 und 35 Jahren.")
            #expect(man.peers(of: pulse)?.title == "Typisch für Männer")
            #expect(daily.window(of: steps) == "Schnitt aus 4 Wochen bis 1. März")
        }
    }

    @Test func aRowWithoutAValueIsStillThere() throws {
        let result = Make.result(Make.watchOnly())
        #expect(!result.rows(in: .fitness).contains { $0.id == "grip" })
        #expect(try row("grip", result).value == nil && row("grip", result).typical != nil)
        #expect(Set(result.allRows.map(\.id)).count == result.allRows.count && result.allRows.count == BioItemID.allCases.count + 1)
    }

    // MARK: Smoking

    private func smoker(age: Int) -> BioInputs {
        var inputs = Make.fitMan()
        inputs.birthDay = DayKey(year: 2026 - age, month: 3, day: 2)
        inputs.answers[.smoking] = .choice("daily", on: monday - 3)
        inputs.answers[.cigarettesPerDay] = .choice("to20", on: monday - 3)
        inputs.answers[.yearsSmoked] = .number(20, on: monday - 3)
        return inputs
    }

    @Test func stoppingPaysOffMoreEveryYear() throws {
        for age in [30, 45, 60] {
            let result = Make.result(smoker(age: age)), steps = BioAgeEngine.smokeFree(in: result)
            #expect(result.smokesNow && steps.map(\.after) == [1, 3, 5, 10])
            #expect(steps.allSatisfy { $0.years < -0.05 } && zip(steps, steps.dropFirst()).allSatisfy { $0.years > $1.years })
            // Never more than smoking adds today.
            let added = try #require(result.item(.smoking)?.years)
            #expect(try -(#require(steps.last?.years)) <= added + 1e-9)
            // The same first year as in the list of what helps.
            let lever = try #require(BioAgeEngine.improvements(for: result, limit: 9).first { $0.step == .smokeFree })
            #expect(close(lever.years, steps[0].years, 1e-9))
        }
        // Whoever stops later needs longer: the age at stopping counts, not the age ten years later.
        let early = BioAgeEngine.smokeFree(in: Make.result(smoker(age: 38))), late = BioAgeEngine.smokeFree(in: Make.result(smoker(age: 50)))
        let share = { (steps: [BioSmokeFree]) in steps[0].years / steps[3].years }
        #expect(share(early) > share(late) + 0.2)
    }

    @Test func onlyForPeopleWhoSmoke() {
        #expect(BioAgeEngine.smokeFree(in: Make.result(Make.fitMan())).isEmpty && !Make.result(Make.fitMan()).smokesNow)
        var former = smoker(age: 40)
        former.answers[.smoking] = .choice("former", on: monday - 3)
        former.answers[.quitMonth] = .date(monday - 800, on: monday - 3)
        #expect(BioAgeEngine.smokeFree(in: Make.result(former)).isEmpty && !Make.result(former).smokesNow)
        #expect(BioAgeEngine.smokeFree(in: Make.result(smoker(age: 40)), after: [0, -3]).isEmpty)
        // One cigarette in the journal counts, whatever the answers say.
        var journal = Make.fitMan()
        journal.cigarettesPerDay = Make.daily(6)
        #expect(BioAgeEngine.smokeFree(in: Make.result(journal)).count == 4)
    }
}
