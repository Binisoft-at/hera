import Foundation
import Testing
import HeraBase
@testable import HeraBio

@Suite struct DetailTests {
    private let monday = Make.monday

    /// Everything there is, optional items included.
    private func everything() -> BioInputs {
        var inputs = Make.fitMan()
        inputs.gripKg = BioMeasurement(50, on: monday - 3)
        inputs.blood += [BioBloodValue(marker: "lpa", value: 40, day: monday - 900), BioBloodValue(marker: "hba1c", value: 5.3, day: monday - 10)]
        inputs.answers[.stress] = .choice("some", on: monday - 3)
        inputs.answers[.conditions] = .choices(["none"], on: monday - 3)
        inputs.answers[.motherAlive] = .choice("yes", on: monday - 3)
        inputs.answers[.motherAge] = .number(82, on: monday - 3)
        return inputs
    }

    private func smoker() -> BioInputs {
        var inputs = Make.fitMan()
        inputs.stepsPerDay = Make.daily(4_000)
        inputs.zoneMinutesPerWeek = BioZoneMinutes(zone2: 20, zone3: 0, zone45: 0)
        inputs.strengthMinutesPerWeek = Make.daily(0)
        inputs.sleepRegularity = Make.daily(62)
        inputs.waistCm = BioMeasurement(108, on: monday - 3)
        inputs.bloodPressure?.systolic = 141
        inputs.alcoholGramsPerDay = Make.daily(45)
        inputs.answers[.smoking] = .choice("daily", on: monday - 3)
        inputs.answers[.cigarettesPerDay] = .choice("to20", on: monday - 3)
        inputs.answers[.yearsSmoked] = .number(10, on: monday - 3)
        return inputs
    }

    // MARK: Rows and curves

    @Test func rowsAddUpToTheNumber() {
        for inputs in [Make.fitMan(), everything(), smoker(), Make.watchOnly()] {
            let result = Make.result(inputs)
            let rows = result.groups.flatMap(result.rows(in:))
            #expect(close(rows.compactMap(\.years).reduce(0, +), result.delta, 1e-9))
            #expect(Set(rows.map(\.id)).count == rows.count)
        }
        #expect(Make.result(Make.fitMan()).groups == [.sleep, .activity, .fitness, .lifestyle, .blood])
        #expect(Make.result(everything()).groups == BioGroup.allCases)
        // A missing core item stays visible, a missing optional one doesn't.
        let watch = Make.result(Make.watchOnly())
        #expect(watch.rows(in: .blood).map(\.item.id) == [.phenoAge, .bloodPressure, .lipids])
        #expect(watch.rows(in: .activity).map(\.id) == ["steps", "zones23", "zones45", "strength"])
    }

    @Test func theMarkerSitsOnTheCurve() throws {
        var unstated = everything()
        unstated.sex = nil
        unstated.bodyFatPercent = BioMeasurement(27, on: monday - 5)
        for inputs in [Make.fitMan(), everything(), smoker(), unstated] {
            let result = Make.result(inputs)
            for row in result.groups.flatMap(result.rows(in:)) {
                let detail = BioAgeEngine.detail(of: row, in: result)
                #expect(detail.countedShare >= 0 && detail.countedShare <= 1, "\(row.id)")
                guard ![.psychosocial, .history, .family].contains(row.item.id) else {
                    #expect(detail.curve.isEmpty && detail.marker == nil, "\(row.id)")
                    continue
                }
                #expect(detail.curve.count > 50 && zip(detail.curve, detail.curve.dropFirst()).allSatisfy { $0.x <= $1.x && $1.years.isFinite }, "\(row.id)")
                guard let years = row.years else { continue }
                let marker = try #require(detail.marker, "\(row.id)")
                #expect(marker.x == row.value && close(marker.years, years, 1e-9) && detail.curve.contains(marker), "\(row.id)")
            }
        }
    }

    @Test func theCurveIsZeroAtTheTypicalValue() throws {
        let result = Make.result(Make.fitMan())
        for row in result.groups.flatMap(result.rows(in:)) {
            guard let typical = row.typical, row.part == .whole else { continue }
            var same = row
            same.item.value = typical
            let years = try #require(BioAgeEngine.detail(of: same, in: result).marker).years
            #expect(abs(years) < 0.01, "\(row.id)")
        }
    }

    @Test func aMissingValueStillShowsItsCurve() throws {
        let result = Make.result(Make.watchOnly())
        let row = try #require(result.rows(in: .blood).first { $0.item.id == .bloodPressure })
        let detail = BioAgeEngine.detail(of: row, in: result)
        #expect(detail.marker == nil && detail.countedShare == 0 && isMore(detail.curve.last?.years, than: 2))
        #expect(BioTexts.weightReasons(detail).isEmpty && row.valueText == "–")
    }

    @Test func reasonsForTheWeight() throws {
        let result = Make.result(Make.fitMan())
        let row = try #require(result.rows(in: .activity).first)
        let detail = BioAgeEngine.detail(of: row, in: result)
        #expect(close(detail.countedShare, 0.466 * 0.6, 0.001) && detail.overlapsWith.prefix(2) == [.vo2max, .mvpa] && !detail.sources.isEmpty)
        #expect(BioTexts.weightReasons(detail) == [
            "28% of what studies show counts here.",
            "Only observed (60%): healthy people often live like this anyway.",
            "Overlap with “VO₂max” and “Heart zones”: 47% are left.",
        ])
        var few = Make.fitMan()
        few.stepsPerDay = Make.daily(9_000, days: 10)
        let calibrating = Make.result(few)
        let reasons = BioTexts.weightReasons(BioAgeEngine.detail(of: try #require(calibrating.rows(in: .activity).first), in: calibrating))
        #expect(reasons.last == "Your data count 50% (Calibrating).")
    }

    // MARK: What would help most

    @Test func theThreeBiggestSteps() throws {
        let result = Make.result(smoker())
        let steps = BioAgeEngine.improvements(for: result)
        #expect(steps.count == 3 && steps.first?.step == .smokeFree && steps.map(\.years) == steps.map(\.years).sorted())
        let all = BioAgeEngine.improvements(for: result, limit: 100)
        #expect(Set(all.map(\.step)) == Set(BioImprovement.Step.allCases) && all.allSatisfy { $0.years <= -0.05 })
        // The same step through the whole model, by hand.
        var walked = smoker()
        walked.stepsPerDay = Make.daily(6_000)
        let more = try #require(all.first { $0.step == .moreSteps })
        #expect(more.from == 4_000 && more.to == 6_000 && close(more.years, Make.result(walked).delta.map { $0 - (result.delta ?? 0) }, 1e-9))
        let waist = try #require(all.first { $0.step == .smallerWaist })
        #expect(close(waist.from, 108, 1e-9) && close(waist.to, 105, 1e-9))
    }

    @Test func noStepsWhereNothingIsToGain() {
        let fit = BioAgeEngine.improvements(for: Make.result(Make.fitMan()), limit: 100).map(\.step)
        #expect(!fit.contains(.smokeFree) && !fit.contains(.lowerBloodPressure) && !fit.contains(.lessAlcohol) && !fit.contains(.moreStrength))
        #expect(BioAgeEngine.improvements(for: Make.result(BioInputs())).isEmpty)
        #expect(BioAgeEngine.improvements(for: Make.result(smoker()), limit: -1).isEmpty)
        // Nothing is suggested that isn't measured.
        #expect(!BioAgeEngine.improvements(for: Make.result(Make.watchOnly()), limit: 100).map(\.item).contains(.bloodPressure))
    }
}

@Suite struct TextTests {
    private let monday = Make.monday

    /// Every text a result can show.
    private func allTexts() -> [String] {
        var texts = BioGroup.allCases.map(\.title) + BioItemID.allCases.flatMap { [$0.title, $0.about] } + BioDataStatus.allCases.map(\.title)
        texts += BioConfidenceLevel.allCases.map(\.title) + BioUpdateReason.allCases.map(\.title) + BioNote.allCases.map(\.text)
        texts += PhenoMarker.allCases.map(\.title) + BioGap.Action.allCases.map { BioGap(item: .phenoAge, gain: 5, action: $0, markers: [.crp]).text }
        texts += BioShownValue.Kind.allCases.flatMap { [$0.title, $0.reason] } + BioUnit.allCases.map { $0.text(12.34) }
        texts += BioImprovement.Step.allCases.flatMap { step in
            let improvement = BioImprovement(step: step, item: step.item, years: -0.6, from: 30, to: 20)
            return [BioTexts.step(improvement), BioTexts.effect(improvement)]
        }
        texts += [BioStatus.needsBirthDay, .tooYoung, .pregnancy, .tooFewDays(have: 3, need: 14), .tooLittleData, .unavailable].flatMap { [BioTexts.missingTitle($0), BioTexts.missing($0)] }.compactMap { $0 }
        texts += [BioTexts.meaning, BioTexts.limits, BioTexts.paceInfo, BioTexts.labVariation, BioTexts.differsFromOtherApps, BioTexts.supportTitle, BioTexts.support]
        texts += [BioRejectedValue.Reason.otherUnit, .isRDWSD, .outOfRange].map {
            BioTexts.rejected(BioRejectedValue(marker: "x", value: 0.9, day: monday, reason: $0, likelyUnit: "mg/dL"), name: "Test")
        }
        return texts
    }

    @Test func bothLanguagesAreComplete() {
        let english = allTexts()
        let german = HeraLanguage.$forced.withValue(true) { allTexts() }
        #expect(english.count == german.count && !english.contains("") && !german.contains(""))
        let same = zip(english, german).filter { $0 == $1 }.map(\.0)
        // Names and units that are the same in both languages.
        let shared: Set = ["Fitness", "VO₂max", "Lipoprotein(a)", "Albumin", "CRP", "MCV", "RDW-CV", "–", "12h 20m", "12/100"]
        let units: Set = ["bpm", "kg", "mmHg", "mg/dl", "nmol/l"]
        #expect(Set(same).subtracting(shared).isSubset(of: units.map { "12\u{00A0}" + $0 }), "\(same)")
        // du, not Sie; linked with, not caused by; no scares.
        for text in german { #expect(!text.contains(" Sie ") && !text.contains(" Ihr") && !text.contains("verursacht") && !text.contains("Tod"), "\(text)") }
        for text in english { #expect(!text.contains("cause of") && !text.contains("caused") && !text.lowercased().contains("death") && !text.contains("will give"), "\(text)") }
    }

    @Test func headline() throws {
        let result = Make.result(Make.fitMan())
        #expect(BioTexts.headline(result) == "≈ 23" && BioTexts.range(result) == "Likely between 20 and 26")
        #expect(BioTexts.comparison(result) == "About 7 years younger than your age" && BioTexts.confidence(result) == "Confidence 100%: high")
        HeraLanguage.$forced.withValue(true) {
            #expect(BioTexts.range(result) == "Wahrscheinlich zwischen 20 und 26" && BioTexts.comparison(result) == "Ungefähr 7 Jahre jünger als dein Alter")
            #expect(BioTexts.confidence(result) == "Sicherheit 100\u{00A0}%: hoch")
        }
        #expect(BioTexts.shortComparison(result) == "7 years younger" && BioTexts.shortComparison(Make.result(BioInputs())) == nil)
        #expect(BioTexts.shortRange(result) == "20–26" && BioTexts.shortRange(Make.result(BioInputs())) == nil)
        HeraLanguage.$forced.withValue(true) { #expect(BioTexts.shortComparison(result) == "7 Jahre jünger") }
        // The picture for others says "my".
        #expect(BioTexts.ownComparison(result) == "About 7 years younger than my age")
        HeraLanguage.$forced.withValue(true) { #expect(BioTexts.ownComparison(result) == "Ungefähr 7 Jahre jünger als mein Alter") }
        let none = Make.result(BioInputs())
        #expect(BioTexts.ownComparison(none) == nil)
        #expect(BioTexts.headline(none) == nil && BioTexts.range(none) == nil && BioTexts.comparison(none) == nil)
    }

    /// Every reason for no number has a heading and a sentence, and a number has neither.
    @Test func missing() {
        let all: [BioStatus] = [.needsBirthDay, .tooYoung, .pregnancy, .tooFewDays(have: 9, need: 14), .tooLittleData, .unavailable]
        for status in all { #expect(BioTexts.missingTitle(status)?.isEmpty == false && BioTexts.missing(status)?.isEmpty == false, "\(status)") }
        #expect(BioTexts.missingTitle(.ready) == nil && BioTexts.missing(.ready) == nil)
        HeraLanguage.$forced.withValue(true) {
            #expect(BioTexts.missing(.tooFewDays(have: 9, need: 14)) == "Trag deine Uhr noch 5 Tage, auch in der Nacht.")
            #expect(BioTexts.missing(.tooFewDays(have: 13, need: 14)) == "Trag deine Uhr noch einen Tag, auch in der Nacht.")
        }
    }

    @Test func years() {
        #expect(BioTexts.years(-0.71) == "−0.7 years" && BioTexts.years(1.26) == "+1.3 years" && BioTexts.years(0.04) == "typical")
        #expect(BioTexts.years(nil) == "–" && BioTexts.years(.nan) == "–")
        HeraLanguage.$forced.withValue(true) {
            #expect(BioTexts.years(-0.71) == "−0,7 Jahre" && BioTexts.years(0) == "typisch")
            #expect(BioTexts.shortYears(-0.31) == "−0,3\u{00A0}J." && BioTexts.shortYears(0.02) == "typisch" && BioTexts.shortYears(nil) == "–")
        }
    }

    @Test func values() throws {
        let result = Make.result(Make.fitMan())
        func row(_ id: String) throws -> BioRow { try #require(result.groups.flatMap(result.rows(in:)).first { $0.id == id }) }
        #expect(try row("steps").valueText == "10,500\u{00A0}steps a day" && row("steps").typicalText == "7,000\u{00A0}steps a day")
        #expect(try row("sleepDuration").valueText == "7h 24m" && row("sleepRegularity").valueText == "88%")
        #expect(try row("zones23").title == "Heart zones 2 and 3" && row("zones23").valueText == "220\u{00A0}min a week" && row("zones45").typicalText == "10\u{00A0}min a week")
        #expect(try row("bodyComposition").title == "Waist and height" && row("bodyComposition").valueText == "46% of your height")
        #expect(try row("smoking").valueText == "Never smoked" && row("smoking").typicalText == "never smoked")
        HeraLanguage.$forced.withValue(true) {
            #expect((try? row("steps").valueText) == "10.500\u{00A0}Schritte am Tag")
        }
        #expect(BioSmoking(cigarettesPerDay: 15).text == "15 cigarettes a day" && BioSmoking(cigarettesPerDay: 0.5).text == "Less than 1 cigarette a day")
        #expect(BioSmoking(cigarettesPerDay: 15, yearsSinceQuitting: 5.4).text == "Smoke-free for 5 years")
        #expect(BioSmoking(cigarettesPerDay: 15, yearsSinceQuitting: 0.2).text == "Smoke-free for less than a year")
        #expect(BioSmoking(vaping: .daily).text == "Vaping: daily" && BioSmoking(usesPouches: true).text == "Pouches or snus")
        #expect(BioUnit.hours.text(.nan) == "–" && BioUnit.kilograms.text(nil) == "–")
    }

    @Test func pace() {
        let steady = BioPace(value: 0.93, isSteady: true, slope: -0.07, standardError: 0.2, weeks: 26)
        #expect(BioTexts.pace(steady) == "1.0×" && BioTexts.paceMeaning(steady).hasPrefix("Steady"))
        let better = BioPace(value: -0.04, isSteady: false, slope: -1.04, standardError: 0.1, weeks: 26)
        #expect(BioTexts.paceWord(steady) == "steady" && BioTexts.paceWord(better) == "slower")
        // Never "1.0×, faster".
        #expect(BioTexts.paceWord(BioPace(value: 1.04, isSteady: false, slope: 0.04, standardError: 0.01, weeks: 26)) == "steady")
        #expect(BioTexts.paceWord(BioPace(value: 1.06, isSteady: false, slope: 0.06, standardError: 0.01, weeks: 26)) == "faster")
        #expect(BioTexts.pace(better) == "0.0×" && BioTexts.paceMeaning(better) == "Your habits are moving towards younger.")
        HeraLanguage.$forced.withValue(true) { #expect(BioTexts.pace(BioPace(value: 2.56, isSteady: false, slope: 1.56, standardError: 0.2, weeks: 26)) == "2,6×") }
    }

    /// Only numbers that are certain for the country; without one the sentence still says what to do.
    @Test func helpInTheRightCountry() {
        HeraRegion.$forced.withValue("AT") {
            #expect(BioTexts.support.hasSuffix("In Austria, 142 listens day and night, free of charge. In an emergency call 144."))
            #expect(BioNote.veryHighBloodPressure.text.contains("call your doctor or 1450 today") && BioNote.veryHighBloodPressure.text.hasSuffix("call 144."))
            HeraLanguage.$forced.withValue(true) {
                #expect(BioTexts.support.hasSuffix("In Österreich hört dir unter 142 rund um die Uhr kostenlos jemand zu. Im Notfall ruf 144."))
                #expect(BioNote.veryHighBloodPressure.text.contains("ruf heute deine Ärztin, deinen Arzt oder 1450 an."))
            }
        }
        HeraRegion.$forced.withValue("ZZ") {
            for isGerman in [false, true] {
                HeraLanguage.$forced.withValue(isGerman) {
                    #expect(!BioTexts.support.contains { $0.isNumber } && !BioNote.veryHighBloodPressure.text.contains("14"))
                }
            }
            HeraLanguage.$forced.withValue(true) { #expect(BioNote.veryHighBloodPressure.text.contains("ruf heute deine Ärztin oder deinen Arzt an.")) }
        }
    }

    @Test func gaps() {
        #expect(BioGap(item: .phenoAge, gain: 26, action: .completeBloodTest, markers: [.rdw, .crp]).text == "Your blood test is missing: RDW-CV, CRP.")
        #expect(BioGap(item: .phenoAge, gain: 26, action: .addBloodTest).gainText == "+26% confidence")
    }
}
