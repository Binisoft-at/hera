import Foundation
import HeraBase
import Testing
@testable import HeraLabs

@Suite struct StatusTests {
    @Test func everyCaseOfTheSpec() throws {
        let vectors = Fixture.list("status")
        #expect(vectors.count == 18)
        for vector in vectors {
            let input = try #require(vector["input"] as? [String: Any]), expected = try #require(vector["expected"] as? [String: Any])
            let id = input.text("id") ?? ""
            let value = result(id, input.number("value") ?? .nan, input.text("unit") ?? "", input.text("qualifier").flatMap(LabQualifier.init),
                               low: input.number("low"), high: input.number("high"), highInclusive: input.flag("hinc") ?? true)
            let status = try #require(engine(input.text("sex") == "female" ? .female : .male, age: input.number("age").map { Int($0) }).status(of: value, on: sampleDay))
            #expect(status.markerId == expected.text("markerId"), "\(id)")
            #expect(isClose(status.canonical, expected.number("canonical")), "\(id)")
            #expect(status.range.rawValue == expected.text("status"), "\(input)")
            #expect(status.source.rawValue == expected.text("rangeSource"), "\(input)")
            #expect(status.isOptimal == expected.flag("optimal"), "\(input)")
            #expect(status.flag.map { [$0.level.rawValue, $0.side.rawValue] } == expected["flag"] as? [String], "\(input)")
        }
    }

    private func judge(_ result: LabResult, sex: BiologicalSex? = .male, age: Int? = 35, settings: LabSettings = LabSettings(), isPregnant: Bool = false,
                       fasting: Bool? = nil) -> LabStatus? {
        engine(sex, age: age, settings, isPregnant: isPregnant).status(of: result, on: sampleDay, fasting: fasting)
    }

    /// 100 values against every kind of range: "<x" is only decided when every number it can mean gives the same answer.
    @Test func limitsNeverPretendToBeNumbers() {
        for limit in stride(from: 0.5, through: 12, by: 0.5) {
            for (low, high) in [(3.0, 10.0), (nil, 10.0), (3.0, nil)] as [(Double?, Double?)] {
                let less = LabStatusEngine.compare(limit, .less, low: low, high: high, lowInclusive: true, highInclusive: true)
                let more = LabStatusEngine.compare(limit, .greater, low: low, high: high, lowInclusive: true, highInclusive: true)
                let below = Set([limit * 0.001, limit * 0.5, limit * 0.999].map { LabStatusEngine.compare($0, nil, low: low, high: high, lowInclusive: true, highInclusive: true) })
                let above = Set([limit * 1.001, limit * 2, limit * 1000].map { LabStatusEngine.compare($0, nil, low: low, high: high, lowInclusive: true, highInclusive: true) })
                if less != .undetermined { #expect(below == [less], "<\(limit) \(String(describing: low)) \(String(describing: high))") }
                if more != .undetermined { #expect(above == [more], ">\(limit) \(String(describing: low)) \(String(describing: high))") }
            }
        }
        #expect(judge(result("ldl", 100, "mg/dl", .less))?.isOptimal == nil)
        #expect(judge(result("ldl", 100, "mg/dl", .about))?.isOptimal != nil)
    }

    @Test func convertedValuesMayMissByRounding() {
        #expect(judge(result("vitamin_d", 20, "ng/ml"))?.range == .inRange)
        #expect(judge(result("ldl", 116, "mg/dl"))?.range == .inRange)
        #expect(judge(result("glucose", 126, "mg/dl"))?.flag != nil)
        // Printed in the canonical unit: exact.
        #expect(judge(result("potassium", 5.1, "mmol/l"))?.range == .inRange)
        #expect(judge(result("vitamin_d", 49.95, "nmol/l"))?.range == .low)
    }

    /// Values of the direct test are about ten times lower than the general range.
    @Test func freeTestosteroneNeedsThePrintedRange() {
        #expect(judge(result("testosterone_free", 9.1, "pg/ml"))?.range == .noRange)
        #expect(judge(result("testosterone_free", 9.1, "pg/ml", low: 8.7, high: 54.7))?.range == .inRange)
    }

    @Test func thePrintedRangeWins() throws {
        let value = try #require(judge(result("ldl", 128, "mg/dl", high: 130)))
        #expect(value.range == .inRange && value.source == .report && value.tone == .good && value.isOptimal == false)
        #expect(isClose(value.high, 130 * 0.0258632, 1e-4))
        #expect(value.word == "In range")
        let general = try #require(judge(result("ldl", 128, "mg/dl")))
        #expect(general.source == .general && general.tone == .neutral)
        #expect(general.word == "No range in this report")
        #expect(general.sentence(LabLibrary.shared["ldl"]).hasPrefix("No range in this report. General orientation:"))
    }

    @Test func whoGetsNoGeneralRange() {
        let hemoglobin = result("hemoglobin", 140, "g/l")
        #expect(judge(hemoglobin)?.source == .general)
        #expect(judge(hemoglobin, sex: nil)?.source == LabStatus.RangeSource.none)
        #expect(judge(hemoglobin, age: 15)?.source == LabStatus.RangeSource.none)
        #expect(judge(hemoglobin, sex: .female, isPregnant: true)?.source == LabStatus.RangeSource.none)
        #expect(judge(result("hemoglobin", 140, "g/l", low: 120, high: 160), sex: .female, isPregnant: true)?.range == .inRange)
        // Several age bands and no birth date: nothing is guessed.
        #expect(judge(result("d_dimer", 0.55, "mg/l"), age: nil)?.source == LabStatus.RangeSource.none)
        #expect(judge(result("d_dimer", 0.55, "mg/l"), age: 65)?.range == .inRange)
        #expect(judge(result("d_dimer", 0.55, "mg/l"), age: 35)?.range == .high)
        #expect(judge(result("potassium", 4.2, "mmol/l"), sex: nil, age: nil)?.source == .general)
        // A meal before the sample.
        #expect(judge(result("glucose", 7.5, "mmol/l"), fasting: false)?.source == LabStatus.RangeSource.none)
        #expect(judge(result("glucose", 7.5, "mmol/l"), fasting: false)?.isOptimal == nil)
        #expect(judge(result("glucose", 5.0, "mmol/l"), fasting: true)?.range == .inRange)
    }

    /// The limit of 7.0 is made for a fasting sample. After a meal 11.1 mmol/L (200 mg/dL) counts, and urgent limits always.
    @Test func glucoseAfterAMeal() {
        func level(_ value: Double, _ fasting: Bool?, _ unit: String = "mmol/l") -> RedFlagLevel? { judge(result("glucose", value, unit), fasting: fasting)?.flag?.level }
        #expect(level(7.5, true) == .contact && level(7.5, nil) == .contact && level(7.5, false) == nil)
        #expect(level(11.0, false) == nil && level(11.1, false) == .contact && level(200, false, "mg/dl") == .contact)
        #expect(level(3.2, false) == .contact && level(2.5, false) == .urgent && level(22.5, false) == .urgent)
    }

    @Test func lipidGoals() throws {
        let ldl = result("ldl", 1.7, "mmol/l")
        #expect(judge(ldl)?.isOptimal == true)
        #expect(judge(ldl, settings: LabSettings(lipidGoal: .highRisk))?.isOptimal == true)
        #expect(judge(ldl, settings: LabSettings(lipidGoal: .veryHighRisk))?.isOptimal == false)
        for goal in LipidGoal.allCases {
            for id in ["ldl", "non_hdl", "apob"] {
                let marker = try #require(LabLibrary.shared[id]), high = try #require(engine(.male, age: 35, LabSettings(lipidGoal: goal)).optimalBounds(of: marker, on: sampleDay)?.high)
                #expect(goal == .standard || high == goal.upperLimit(id))
                // The usual goal needs no sentence: the note of the best zone names it.
                #expect((goal.sentence(for: id) == nil) == (goal == .standard))
            }
            #expect(goal.sentence(for: "hdl") == nil)
        }
        #expect(engine(.female, age: 40, isPregnant: true).optimalBounds(of: try #require(LabLibrary.shared["ldl"]), on: sampleDay) == nil)
    }

    @Test func anInfectionSaysNothingAboutTheHeart() {
        #expect(judge(result("hs_crp", 0.4, "mg/l"))?.isOptimal == true)
        #expect(judge(result("hs_crp", 12, "mg/l"))?.isOptimal == nil)
    }

    /// The table of urgent values in the spec: the limit itself counts, just inside it doesn't.
    @Test(arguments: [
        ("potassium", "mmol/L", 2.5, 6.0), ("sodium", "mmol/L", 120, 160), ("calcium", "mmol/L", 1.62, 3.24), ("ionized_calcium", "mmol/L", 0.75, 1.62),
        ("glucose", "mmol/L", 2.8, 22.2), ("hemoglobin", "g/L", 70, 200), ("platelets", "G/L", 40, 1000), ("neutrophils", "G/L", 0.5, nil),
        ("inr", "ratio", nil, 5), ("troponin_t", "ng/L", nil, 15), ("nt_probnp", "ng/L", nil, 300), ("egfr", "mL/min/1.73m²", 15, nil),
        ("crp", "mg/L", nil, 100), ("alt", "U/L", nil, 500), ("ast", "U/L", nil, 500), ("lipase", "U/L", nil, 180), ("amylase", "U/L", nil, 300),
        ("ck", "U/L", nil, 5000), ("creatinine", "µmol/L", nil, 354), ("urea", "mmol/L", nil, 35), ("triglycerides", "mmol/L", nil, 11.3),
        ("bilirubin_total", "µmol/L", nil, 85), ("albumin", "g/L", 20, nil), ("leukocytes", "G/L", 1.0, 50), ("hematocrit", "%", 20, 60),
        ("magnesium", "mmol/L", 0.4, 2.0), ("phosphate", "mmol/L", 0.32, 3.0), ("bicarbonate", "mmol/L", 10, 40), ("vitamin_d", "nmol/L", nil, 375),
        ("fibrinogen", "g/L", 1.0, nil), ("lead", "µg/L", nil, 450), ("urine_acr", "mg/g", nil, 2200), ("blood_pressure_systolic", "mmHg", 80, 180),
        ("blood_pressure_diastolic", "mmHg", nil, 110),
    ] as [(String, String, Double?, Double?)])
    func urgentValues(id: String, unit: String, low: Double?, high: Double?) throws {
        let marker = try #require(LabLibrary.shared[id])
        #expect(marker.unit(unit)?.isCanonical == true, "\(id)")
        func level(_ value: Double) -> RedFlagLevel? { judge(result(id, value, unit))?.flag?.level }
        if let low {
            #expect(level(low) == .urgent && level(low * 0.9) == .urgent, "\(id)")
            #expect(level(low * 1.01) != .urgent, "\(id)")
        }
        if let high {
            #expect(level(high) == .urgent && level(high * 1.5) == .urgent, "\(id)")
            #expect(level(high * 0.99) != .urgent, "\(id)")
        }
    }

    @Test func signsAndFlags() {
        #expect(judge(result("glucose", 2.8, "mmol/l", .less))?.flag?.level == .urgent)
        #expect(judge(result("glucose", 30, "mmol/l", .less))?.flag == nil)
        #expect(judge(result("glucose", 1, "mmol/l", .greater))?.flag == nil)
        #expect(judge(result("glucose", 22.2, "mmol/l", .greater))?.flag?.side == .high)
        // An own target range with blood thinners; far outside stays urgent.
        let thinners = LabSettings(takesBloodThinners: true)
        #expect(judge(result("inr", 2.5, "ratio"))?.flag?.level == .contact)
        #expect(judge(result("inr", 2.5, "ratio"), settings: thinners)?.flag == nil)
        #expect(judge(result("inr", 5.2, "ratio"), settings: thinners)?.flag?.level == .urgent)
        // 35 to 39 beats at rest is ordinary for endurance athletes.
        #expect(engine().status(of: "resting_heart_rate", canonical: 38, on: sampleDay)?.flag == nil)
        #expect(engine().status(of: "resting_heart_rate", canonical: 34, on: sampleDay)?.flag != nil)
    }

    @Test func oddInput() {
        #expect(judge(LabResult(markerId: "crp", printedName: "CRP", printedValue: "negativ", textResult: "negativ")) == nil)
        #expect(judge(result("crp", .nan, "mg/l")) == nil)
        #expect(judge(result("crp", .infinity, "mg/l")) == nil)
        #expect(judge(result("crp", 0, "mg/l"))?.range == .inRange)
        #expect(judge(result("potassium", 1e300, "mmol/l"))?.flag?.level == .urgent)
        #expect(judge(LabResult(markerId: nil, printedName: "X", value: 3, unit: "U/l", low: 1, high: 2))?.range == .high)
        #expect(judge(LabResult(markerId: nil, printedName: "X", value: 3, unit: "U/l"))?.word == "No range in this report")
        // Unknown unit: the printed range still counts, nothing else does.
        let odd = LabResult(markerId: "potassium", printedName: "K", value: 9, unit: "xx", low: 3, high: 5)
        #expect(judge(odd)?.range == .high)
        #expect(judge(odd)?.flag == nil)
        #expect(engine().status(of: "unknown", canonical: 1, on: sampleDay) == nil)
    }

    @Test func storedStatusHoldsCodesOnly() throws {
        let status = try #require(judge(result("potassium", 6.1, "mmol/l", low: 3.5, high: 5.1)))
        let data = try JSONEncoder().encode(status)
        #expect(try JSONDecoder().decode(LabStatus.self, from: data) == status)
        #expect(!String(decoding: data, as: UTF8.self).contains(status.word))
    }
}

@Suite struct BannerTests {
    private func banner(_ value: LabResult, daysAgo: Int = 3, training: Bool = false, settings: LabSettings = LabSettings()) -> RedFlagBanner? {
        let day = today - daysAgo
        return engine(.male, age: 35, settings).status(of: value, on: day)
            .flatMap { RedFlagBanner($0, result: value, day: day, today: today, hardTrainingBefore: training) }
    }

    @Test func ageOfTheSampleDecidesTheText() {
        let high = result("potassium", 6.3, "mmol/l", low: 3.5, high: 5.1)
        #expect(banner(high, daysAgo: 0)?.timing == .now)
        #expect(banner(high, daysAgo: 14)?.timing == .now)
        #expect(banner(high, daysAgo: 15)?.timing == .past)
        #expect(banner(high, daysAgo: 365)?.timing == .past)
        #expect(banner(high, daysAgo: 366) == nil)
        #expect(banner(result("potassium", 4.3, "mmol/l")) == nil)
        #expect(banner(high)?.text(.austria) == LabWording.urgent(.austria))
        #expect(banner(high, daysAgo: 20)?.text().contains("Ask your doctor whether it was checked again.") == true)
        #expect(banner(high, daysAgo: 20)?.text().contains("today") == false)
    }

    @Test func notes() {
        #expect(banner(result("potassium", 6.3, "mmol/l", issues: [.hemolysis]))?.notes == [.damagedSample])
        #expect(banner(result("sodium", 165, "mmol/l", issues: [.hemolysis]))?.notes == [])
        #expect(banner(result("ck", 6000, "U/l"), training: true)?.notes == [.hardTraining])
        #expect(banner(result("ck", 6000, "U/l"), training: true)?.level == .urgent)
        #expect(banner(result("ferritin", 14, "ng/ml", low: 13, high: 150))?.notes == [.insideLabRange])
        #expect(banner(result("inr", 5.5, "INR"), settings: LabSettings(takesBloodThinners: true))?.notes == [.personalTarget])
        #expect(banner(result("nt_probnp", 420, "ng/l"))?.text().contains("short of breath") == true)
    }

    @Test func aNewerGoodValueSettlesIt() {
        let old = report([result("potassium", 6.3, "mmol/l")], day: today - 40), new = report([result("potassium", 4.3, "mmol/l")], day: today - 3)
        #expect(LabHistory(reports: [old], engine: engine()).banners(today: today).map(\.markerId) == ["potassium"])
        #expect(LabHistory(reports: [new, old], engine: engine()).banners(today: today).isEmpty)
        // A result in words doesn't settle a number.
        let words = report([LabResult(markerId: "potassium", printedName: "Kalium", textResult: "folgt")], day: today - 1)
        #expect(LabHistory(reports: [old, words], engine: engine()).banners(today: today).count == 1)
    }

    /// Corrected calcium has no card of its own. Its flag counts on the card of calcium.
    @Test func theWorstValueOfACardCounts() {
        func banners(_ calcium: Double, _ albumin: Double, daysAgo: Int = 1) -> [RedFlagBanner] {
            LabHistory(reports: [report([result("calcium", calcium, "mmol/l"), result("albumin", albumin, "g/l")], day: today - daysAgo)], engine: engine())
                .banners(today: today).filter { $0.markerId != "albumin" }
        }
        #expect(banners(3.0, 25).map(\.level) == [.urgent] && banners(3.0, 25).map(\.markerId) == ["corrected_calcium"])
        #expect(banners(2.62, 31).map(\.level) == [.contact])
        #expect(banners(3.0, 42).map(\.markerId) == ["calcium"] && banners(2.4, 42).isEmpty)
        let history = LabHistory(reports: [report([result("calcium", 3.0, "mmol/l"), result("albumin", 25, "g/l")], day: today - 1)], engine: engine())
        #expect(history.banner(for: "calcium", today: today)?.level == .urgent)
        // A newer sample settles it.
        let newer = LabHistory(reports: history.reports + [report([result("calcium", 2.4, "mmol/l")], day: today)], engine: engine())
        #expect(newer.banner(for: "calcium", today: today) == nil)
    }

    /// Two values for one test need two reports. Which one is newer isn't known then, so the order of their ids must not hide one.
    @Test func twoReportsOfOneDay() {
        for ids in [[1, 2], [2, 1]] {
            let reports = zip(ids, [6.3, 4.3]).map { number, value in
                LabReport(id: UUID(uuidString: "00000000-0000-4000-8000-00000000000\(number)") ?? UUID(), day: today - 1, results: [result("potassium", value, "mmol/l")])
            }
            #expect(LabHistory(reports: reports, engine: engine()).banners(today: today).map(\.level) == [.urgent])
        }
        let morning = report([result("potassium", 6.3, "mmol/l")], day: today, time: ClockTime(minutes: 420)), noon = report([result("potassium", 4.3, "mmol/l")], day: today, time: ClockTime(minutes: 720))
        #expect(LabHistory(reports: [noon, morning], engine: engine()).banners(today: today).isEmpty)
    }

    @Test func urgentOnesComeFirst() {
        let history = LabHistory(reports: [report([result("ferritin", 14, "ng/ml"), result("potassium", 6.3, "mmol/l")], day: today - 1)], engine: engine())
        #expect(history.banners(today: today).map(\.level) == [.urgent, .contact])
        #expect(history.banner(for: "potassium", today: today)?.level == .urgent)
        #expect(history.banner(for: "sodium", today: today) == nil)
    }

    @Test func phoneNumbers() {
        #expect(LabRegion(regionCode: "AT") == .austria && LabRegion(regionCode: "at") == .austria)
        #expect(LabRegion(regionCode: "DE") == .elsewhere && LabRegion(regionCode: nil) == .elsewhere)
        #expect(LabRegion.austria.emergencyNumbers == ["144", "112"] && LabRegion.austria.healthLine == "1450")
        #expect(LabRegion.elsewhere.emergencyNumbers == ["112"] && LabRegion.elsewhere.healthLine == nil)
        #expect(!LabWording.urgent(.elsewhere).contains("144"))
        HeraLanguage.$forced.withValue(true) {
            #expect(LabWording.urgent().contains("ruf jetzt 144 (Österreich) oder 112."))
            #expect(!LabWording.urgent(.elsewhere).contains("144"))
        }
    }
}

@Suite struct WordingTests {
    /// The list of words Hera never uses (spec 08, section 10.4).
    private static let banned = [
        #"\bdiagnos(e|es|ed|is|tic)\b"#, #"\bcures?\b"#, #"\btreats?\b"#, #"\bclinically (proven|validated)\b"#, #"\bmedical[- ]grade\b"#,
        #"\bdoctor[- ]approved\b"#, #"\byou (have|suffer from) (a |an )?(infection|arrhythmia|apn(o)?ea|hypertension|diabetes|depression|disease)\b"#,
        #"\bprevents? (disease|illness|heart attacks?|cancer|diabetes)\b"#, #"\bguarantee[sd]?\b"#, #"\b(will|adds?) .{0,20}years? (to your life|longer)\b"#,
        #"\byou are (healthy|sick|ill)\b"#, #"\bdiagnostizier"#, #"\bheilt?\b"#, #"\bmedizinisch geprüft\b"#, #"\bklinisch (bewiesen|validiert)\b"#,
        #"\bdu (hast|leidest an) (eine[n]? )?(infektion|bluthochdruck|diabetes|depression|krankheit)\b"#, #"caused by"#, #"verursacht durch"#, #"\bJanuar\b"#,
    ].map { Pattern($0, ignoringCase: true) }
    private static let denial = Pattern(#"\b(not|never|cannot|can't|doesn't|does not|kein|keine|nicht)\b"#, ignoringCase: true)
    private static let emoji = Pattern(#"[\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}]"#)

    private func problems(_ text: String) -> [String] {
        text.split(whereSeparator: { ".!?\n".contains($0) }).map(String.init).filter { sentence in
            !Self.denial.matches(sentence) && Self.banned.contains { $0.matches(sentence) }
        } + (Self.emoji.matches(text) ? [text] : [])
    }

    @Test func libraryTexts() {
        for marker in LabLibrary.shared.markers {
            var texts = [marker.names, marker.about, marker.importance] + marker.tips.flatMap { [$0.title, $0.text] }
            if let zone = marker.optimal { texts.append(zone.note) }
            for text in texts {
                #expect(problems(text.en).isEmpty, "\(marker.id): \(text.en)")
                #expect(problems(text.de).isEmpty, "\(marker.id): \(text.de)")
                #expect(!text.de.contains(" Sie ") || !text.de.contains(" Ihre "), "\(marker.id)")
            }
        }
    }

    @Test func fixedTexts() {
        func all() -> [String] {
            let marker = LabLibrary.shared["ldl"]
            let states = [LabStatus.RangeResult.inRange, .low, .high, .noRange, .undetermined].flatMap { range in
                [LabStatus.RangeSource.report, .general, .none].flatMap { source -> [String] in
                    let state = LabStatus(markerId: "ldl", canonical: 3, range: range, source: source, low: nil, high: 3, isOptimal: true)
                    return [state.word, state.sentence(marker), state.optimalWord ?? ""]
                }
            }
            return LabIssue.allCases.map(\.text) + LabDraftIssue.allCases.map(\.text) + LabCategory.allCases.map(\.title) + LipidGoal.allCases.map(\.title)
                + LabRegionTexts.all + states + [LabWording.noRange, LabWording.outsideRange, LabWording.insideButFlagged, LabWording.farOutside, LabWording.contact, LabWording.footer,
                                                 LabWording.tipsNote, LabWording.computed, LabWording.hba1cUnreliable, LabWording.assumesFasting,
                                                 LabWording.ferritinWithInflammation]
        }
        let english = all(), german = HeraLanguage.$forced.withValue(true) { all() }
        #expect(english.count == german.count)
        for (en, de) in zip(english, german) {
            #expect(!en.isEmpty && !de.isEmpty)
            #expect(problems(en).isEmpty, "\(en)")
            #expect(problems(de).isEmpty, "\(de)")
        }
    }

    private enum LabRegionTexts {
        static var all: [String] { [LabWording.urgent(.austria), LabWording.urgent(.elsewhere)] }
    }

    @Test func insideTheRangeNeverSoundsLikeAnAllClear() {
        let flagged = LabStatus(markerId: "ferritin", canonical: 14, range: .inRange, source: .report, flag: .init(level: .contact, side: .low))
        #expect(flagged.sentence(nil) == LabWording.insideButFlagged)
    }

    /// "At your next appointment" beside "contact a doctor today" would explain an urgent value away.
    @Test func anUrgentValueIsNeverMadeSmaller() throws {
        for value in [result("troponin_t", 22, "ng/l", high: 50), result("potassium", 6.2, "mmol/l", low: 3.5, high: 6.5), result("glucose", 2.4, "mmol/l", low: 2.2, high: 5.5),
                      result("nt_probnp", 800, "ng/l", high: 900), result("potassium", 6.2, "mmol/l", low: 3.5, high: 5.1), result("potassium", 6.2, "mmol/l")] {
            let status = try #require(engine().status(of: value, on: today))
            #expect(status.flag?.level == .urgent)
            #expect(status.sentence(LabLibrary.shared[value.markerId ?? ""]) == LabWording.farOutside, "\(value.printedName)")
            #expect(RedFlagBanner(status, result: value, day: today, today: today)?.notes.contains(.insideLabRange) == false)
        }
    }
}
