import Foundation
import HeraBase
import Testing
@testable import HeraLabs

@Suite struct FormulaTests {
    private func canonical(_ id: String, _ value: Double, _ unit: String) -> Double { LabLibrary.shared.canonical(value, unit: unit, of: id)?.value ?? .nan }

    /// Every worked example of the spec, by its name.
    @Test func workedExamples() throws {
        let c = canonical
        let tc = c("total_cholesterol", 200, "mg/dl"), hdl = c("hdl", 50, "mg/dl"), tg = c("triglycerides", 150, "mg/dl")
        let mgdl = 0.0258632
        let ldl = try #require(LabFormulas.ldlSampson(total: tc, hdl: hdl, triglycerides: tg))
        let a1c = try #require(LabLibrary.shared["hba1c"]?.unit("mmol/mol"))
        func cr(_ value: Double) -> Double { c("creatinine", value, "mg/dl") }
        let computed: [String: Double?] = [
            "eGFR creatinine, male 35, 0.95 mg/dL": LabFormulas.egfr(creatinine: cr(0.95), age: 35, sex: .male),
            "eGFR creatinine, female 60, 1.10 mg/dL": LabFormulas.egfr(creatinine: cr(1.10), age: 60, sex: .female),
            "eGFR creatinine, male 70, 1.60 mg/dL": LabFormulas.egfr(creatinine: cr(1.60), age: 70, sex: .male),
            "eGFR cystatin C, male 35, 0.85 mg/L": LabFormulas.egfr(cystatinC: 0.85, age: 35, sex: .male),
            "eGFR creatinine + cystatin C, male 35, 1.30 mg/dL and 0.85 mg/L": LabFormulas.egfr(creatinine: cr(1.30), cystatinC: 0.85, age: 35, sex: .male),
            "eGFR creatinine only, same person, 1.30 mg/dL": LabFormulas.egfr(creatinine: cr(1.30), age: 35, sex: .male),
            "non-HDL mmol/L, TC 200 HDL 50 mg/dL": LabFormulas.nonHDL(total: tc, hdl: hdl),
            "LDL Sampson mmol/L, TC 200 HDL 50 TG 150 mg/dL": ldl,
            "LDL Sampson mg/dL, same": ldl / mgdl,
            "LDL Friedewald mg/dL, same": LabFormulas.ldlFriedewald(total: tc, hdl: hdl, triglycerides: tg).map { $0 / mgdl },
            "LDL Sampson mg/dL, TC 240 HDL 40 TG 500 mg/dL":
                LabFormulas.ldlSampson(total: 240 * mgdl, hdl: 40 * mgdl, triglycerides: c("triglycerides", 500, "mg/dl")).map { $0 / mgdl },
            "LDL Friedewald, TG 500 mg/dL": LabFormulas.ldlFriedewald(total: tc, hdl: hdl, triglycerides: c("triglycerides", 500, "mg/dl")),
            "LDL Sampson, TG 900 mg/dL": LabFormulas.ldlSampson(total: tc, hdl: hdl, triglycerides: c("triglycerides", 900, "mg/dl")),
            "VLDL mg/dL = TC - HDL - LDL, first example": LabFormulas.vldl(total: tc, hdl: hdl, ldl: ldl) / mgdl,
            "TG/HDL (mg/dL basis), TG 150 HDL 50 mg/dL": LabFormulas.triglycerideHDLRatio(triglycerides: tg, hdl: hdl),
            "ApoB/ApoA1, 0.90 and 1.50 g/L": LabFormulas.ratio(0.9, 1.5),
            "HOMA-IR, glucose 5.0 mmol/L insulin 9 mIU/L": LabFormulas.homaIR(glucose: 5, insulin: 9),
            "HOMA-IR, glucose 100 mg/dL insulin 90 pmol/L": LabFormulas.homaIR(glucose: c("glucose", 100, "mg/dl"), insulin: c("insulin", 90, "pmol/l")),
            "eAG mmol/L, HbA1c 5.4 %": LabFormulas.averageGlucose(hba1c: 5.4),
            "eAG mg/dL, HbA1c 7.0 %": LabFormulas.averageGlucoseMgDl(hba1c: 7),
            "HbA1c % from 48 mmol/mol": a1c.toCanonical(48),
            "HbA1c mmol/mol from 5.3 %": a1c.fromCanonical(5.3),
            "corrected calcium mmol/L, Ca 2.20 albumin 30 g/L": LabFormulas.correctedCalcium(calcium: 2.2, albumin: 30),
            "globulin g/L, TP 72 albumin 45": LabFormulas.globulin(totalProtein: 72, albumin: 45),
            "A/G, TP 72 albumin 45": LabFormulas.albuminGlobulinRatio(totalProtein: 72, albumin: 45),
            "De Ritis, AST 30 ALT 40": LabFormulas.ratio(30, 40),
            "NLR, 3.6 and 1.9 G/L": LabFormulas.ratio(3.6, 1.9),
            "FIB-4, age 50 AST 40 ALT 45 platelets 220": LabFormulas.fib4(age: 50, ast: 40, alt: 45, platelets: 220),
            "TIBC µmol/L, transferrin 2.5 g/L": LabFormulas.bindingCapacity(transferrin: 2.5),
            "TSAT %, iron 17.5 µmol/L transferrin 2.5 g/L": LabFormulas.transferrinSaturation(iron: 17.5, bindingCapacity: 62.75),
            "TSAT %, iron 100 µg/dL TIBC 320 µg/dL":
                LabFormulas.transferrinSaturation(iron: c("iron", 100, "µg/dl"), bindingCapacity: c("tibc", 320, "µg/dl")),
            "BUN/creatinine, urea 34 mg/dL creatinine 1.02 mg/dL": LabFormulas.bunCreatinineRatio(urea: c("urea", 34, "mg/dl"), creatinine: cr(1.02)),
            "anion gap, Na 140 Cl 102 HCO3 25": LabFormulas.anionGap(sodium: 140, chloride: 102, bicarbonate: 25),
            "ACR mg/g, albumin 12 mg/L creatinine 9 mmol/L in urine": LabFormulas.urineACR(albumin: 12, creatinine: 9),
            "free testosterone pmol/L, T 18 SHBG 35 albumin 45": LabFormulas.freeTestosterone(testosterone: 18, shbg: 35, albumin: 45),
            "lymphocytes %, 1.9 of 6.2 G/L": LabFormulas.ratio(1.9, 6.2).map { $0 * 100 },
        ]
        let vectors = Fixture.list("derived").filter { !($0.text("name") ?? "").hasPrefix("PhenoAge") }
        #expect(vectors.count == computed.count)
        for vector in vectors {
            let name = vector.text("name") ?? ""
            let value = try #require(computed[name], "\(name)")
            #expect(isClose(value, vector.number("expected"), 1e-4), "\(name): \(String(describing: value))")
        }
    }

    @Test func nothingIsCalculatedFromNonsense() {
        for bad in [0, -5, Double.nan] {
            #expect(LabFormulas.egfr(creatinine: bad, age: 40, sex: .male) == nil)
            #expect(LabFormulas.egfr(cystatinC: bad, age: 40, sex: .male) == nil)
            #expect(LabFormulas.homaIR(glucose: bad, insulin: 5) == nil)
            #expect(LabFormulas.fib4(age: 50, ast: 30, alt: bad, platelets: 200) == nil)
            #expect(LabFormulas.ldlSampson(total: bad, hdl: 1, triglycerides: 1) == nil)
            #expect(LabFormulas.freeTestosterone(testosterone: bad, shbg: 1, albumin: 1) == nil)
            #expect(LabFormulas.bmi(weightKg: 80, heightCm: bad) == nil)
        }
        #expect(LabFormulas.ratio(1, 0) == nil && LabFormulas.ratio(.infinity, 1) == nil && LabFormulas.ratio(0, 5) == 0)
        #expect(LabFormulas.egfr(creatinine: 80, age: 17, sex: .female) == nil)
        #expect(LabFormulas.fib4(age: 34, ast: 30, alt: 30, platelets: 200) == nil)
        #expect(LabFormulas.nonHDL(total: 1, hdl: 2) == nil)
        #expect(LabFormulas.globulin(totalProtein: 40, albumin: 45) == nil)
        #expect(LabFormulas.ldlSampson(total: 1.2, hdl: 1.1, triglycerides: 0.1) == 0)
        #expect(isClose(LabFormulas.bmi(weightKg: 81, heightCm: 180), 25))
    }
}

@Suite struct CalculatorTests {
    private func values(_ results: [LabResult], sex: BiologicalSex? = .male, age: Int? = 35, settings: LabSettings = LabSettings(), fasting: Bool? = nil) -> [String: LabResult] {
        let calculated = LabCalculator(engine: engine(sex, age: age, settings)).calculate(report(results, fasting: fasting))
        return Dictionary(calculated.map { ($0.markerId ?? "", $0) }, uniquingKeysWith: { first, _ in first })
    }

    @Test func aWholeReport() {
        let found = values([
            result("total_cholesterol", 200, "mg/dl"), result("hdl", 50, "mg/dl"), result("triglycerides", 150, "mg/dl"), result("apob", 0.9, "g/l"),
            result("apoa1", 1.5, "g/l"), result("glucose", 5, "mmol/l"), result("hba1c", 5.4, "%"), result("creatinine", 0.95, "mg/dl"), result("urea", 34, "mg/dl"),
            result("sodium", 140, "mmol/l"), result("chloride", 102, "mmol/l"), result("bicarbonate", 25, "mmol/l"), result("total_protein", 72, "g/l"),
            result("albumin", 45, "g/l"), result("iron", 17.5, "µmol/l"), result("transferrin", 2.5, "g/l"), result("leukocytes", 6.2, "G/l"),
            result("neutrophils", 3.6, "G/l"), result("lymphocytes", 1.9, "G/l"), result("urine_albumin", 12, "mg/l"), result("urine_creatinine", 9, "mmol/l"),
        ])
        for (id, value) in ["non_hdl": 3.8795, "ldl": 3.1914, "tc_hdl_ratio": 4, "tg_hdl_ratio": 3, "apob_apoa1_ratio": 0.6, "eag": 6.0154, "egfr": 107.0473,
                            "bun_creatinine_ratio": 16.695, "anion_gap": 13, "globulin": 27, "ag_ratio": 1.6667, "tibc": 62.75, "tsat": 27.8884, "nlr": 1.8947,
                            "lymphocytes_pct": 30.6452, "urine_acr": 11.7869] {
            #expect(isClose(found[id]?.canonical, value, 2e-3), "\(id): \(String(describing: found[id]?.canonical))")
            #expect(found[id]?.origin.isComputed == true)
        }
        // Albumin is in range, both liver enzymes are missing, insulin wasn't measured.
        for id in ["corrected_calcium", "de_ritis", "fib4", "homa_ir", "egfr_cys", "testosterone_free"] { #expect(found[id] == nil, "\(id)") }
        let rest = (found["vldl"]?.canonical ?? 0) + (found["ldl"]?.canonical ?? 0)
        #expect(isClose(rest, 150 * 0.0258632))
    }

    @Test func conditions() {
        let calcium = result("calcium", 2.2, "mmol/l")
        #expect(values([calcium, result("albumin", 45, "g/l")])["corrected_calcium"] == nil)
        #expect(isClose(values([calcium, result("albumin", 30, "g/l")])["corrected_calcium"]?.canonical, 2.4))
        #expect(values([calcium, result("albumin", 30, "g/l"), result("ionized_calcium", 1.2, "mmol/l")])["corrected_calcium"] == nil)
        // The ratio of two normal liver enzymes says nothing.
        let ast = result("ast", 30, "U/l", high: 50)
        #expect(values([ast, result("alt", 40, "U/l", high: 45)])["de_ritis"] == nil)
        #expect(values([ast, result("alt", 60, "U/l", high: 45)])["de_ritis"]?.canonical == 0.5)
        // HbA1c isn't reliable with low haemoglobin.
        #expect(values([result("hba1c", 5.4, "%"), result("hemoglobin", 110, "g/l")])["eag"] == nil)
        #expect(values([result("hba1c", 5.4, "%"), result("hemoglobin", 150, "g/l")])["eag"] != nil)
        let sugar = [result("glucose", 5, "mmol/l"), result("insulin", 9, "mIU/l")]
        #expect(isClose(values(sugar)["homa_ir"]?.canonical, 2))
        #expect(values(sugar, fasting: false)["homa_ir"] == nil)
        #expect(values(sugar, settings: LabSettings(usesInsulin: true))["homa_ir"] == nil)
        // One number for insulin resistance is enough.
        let fats = [result("triglycerides", 150, "mg/dl"), result("hdl", 50, "mg/dl")]
        #expect(values(fats)["tg_hdl_ratio"] != nil)
        #expect(values(fats + sugar)["tg_hdl_ratio"] == nil)
        let liver = [ast, result("alt", 40, "U/l", high: 45), result("platelets", 220, "G/l")]
        #expect(values(liver, age: 34)["fib4"] == nil && values(liver, age: 50)["fib4"] != nil && values(liver, age: nil)["fib4"] == nil)
    }

    @Test func onlyExactNumbersFromOneSampleCount() {
        let hdl = result("hdl", 50, "mg/dl")
        #expect(values([result("total_cholesterol", 200, "mg/dl", .greater), hdl])["non_hdl"] == nil)
        #expect(values([hdl])["non_hdl"] == nil)
        #expect(values([result("total_cholesterol", .nan, "mg/dl"), hdl])["non_hdl"] == nil)
        #expect(values([result("ast", 60, "U/l", high: 50, issues: [.hemolysis]), result("alt", 40, "U/l", high: 45)])["de_ritis"] == nil)
        #expect(values([]).isEmpty)
        // Two days: nothing is mixed.
        let history = LabHistory(reports: [report([result("total_cholesterol", 200, "mg/dl")]), report([hdl], day: sampleDay + 1)], engine: engine())
        #expect(history.latest("non_hdl") == nil)
    }

    @Test func printedValuesWinExceptForTheKidneyRate() throws {
        let found = values([result("total_cholesterol", 200, "mg/dl"), result("hdl", 50, "mg/dl"), result("non_hdl", 151, "mg/dl")])
        #expect(found["non_hdl"] == nil)
        var printed = result("egfr", 92, "ml/min", low: 60)
        printed.printedValue = "92"
        let source = report([result("creatinine", 0.95, "mg/dl"), printed])
        let all = LabCalculator(engine: engine()).results(of: source)
        let rates = all.filter { $0.markerId == "egfr" }
        let rate = try #require(rates.first)
        #expect(rates.count == 1)
        #expect(isClose(rate.canonical, 107.0473))
        #expect(rate.low == 60)
        #expect(rate.origin == .computed("egfr_ckdepi_2021"))
        #expect(rate.printedForm(of: LabLibrary.shared["egfr"]) == "Your lab printed 92.")
        // Without sex or as a child the lab's number stays.
        #expect(LabCalculator(engine: engine(nil)).results(of: source).first { $0.markerId == "egfr" }?.canonical == 92)
        #expect(LabCalculator(engine: engine(.male, age: 16)).results(of: source).first { $0.markerId == "egfr" }?.canonical == 92)
        let both = values([result("creatinine", 1.3, "mg/dl"), result("cystatin_c", 0.85, "mg/l")])
        #expect(isClose(both["egfr"]?.canonical, 91.955, 1e-4) && both["egfr"]?.origin == .computed("egfr_cr_cys_2021"))
        #expect(isClose(both["egfr_cys"]?.canonical, 106.6507))
    }

    @Test func calculatedRowsKeepTheirIdentity() {
        let source = report([result("total_cholesterol", 200, "mg/dl"), result("hdl", 50, "mg/dl"), result("triglycerides", 150, "mg/dl")])
        let calculator = LabCalculator(engine: engine())
        let first = calculator.calculate(source).map(\.id), second = calculator.calculate(source).map(\.id)
        #expect(first == second)
        #expect(Set(first).count == first.count)
        #expect(!first.contains(source.id))
    }

    @Test func sharesAndCountsOfWhiteCells() {
        let all = result("leukocytes", 6.0, "G/l")
        for cell in ["neutrophils", "lymphocytes", "monocytes", "eosinophils", "basophils"] {
            #expect(isClose(values([all, result(cell, 1.5, "G/l")])[cell + "_pct"]?.canonical, 25), "\(cell)")
            #expect(isClose(values([all, result(cell + "_pct", 25, "%")])[cell]?.canonical, 1.5), "\(cell)")
        }
        #expect(values([result("neutrophils_pct", 60, "%"), result("lymphocytes_pct", 30, "%")])["nlr"]?.canonical == 2)
        #expect(values([result("neutrophils", 3, "G/l"), result("lymphocytes", 0, "G/l")])["nlr"] == nil)
    }
}
