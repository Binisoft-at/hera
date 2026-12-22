import Foundation
import HeraBase

/// Adds the values Hera can calculate to a report.
///
/// All inputs come from the same sample and are exact numbers. A value the lab printed wins over a calculated one, so the app matches
/// the paper. The one exception is eGFR: laboratories use different formulas and the curve would jump, so it is always calculated
/// with CKD-EPI 2021 and the lab's number stays in `printedValue`.
public struct LabCalculator: Sendable {
    public let engine: LabStatusEngine

    public init(engine: LabStatusEngine) { self.engine = engine }

    /// The results of the report as they are shown: printed ones first, then the calculated ones.
    public func results(of report: LabReport) -> [LabResult] {
        let calculated = calculate(report)
        let replaced = Set(calculated.compactMap(\.markerId))
        return report.results.filter { !($0.markerId.map(replaced.contains) ?? false) } + calculated
    }

    /// Only the calculated ones. Values with a condition (De Ritis, corrected calcium, TG/HDL) are left out when it isn't met.
    public func calculate(_ report: LabReport) -> [LabResult] {
        var sheet = Sheet(report: report, engine: engine)
        bloodFats(&sheet)
        sugar(&sheet)
        kidneys(&sheet)
        proteinsAndMinerals(&sheet)
        iron(&sheet)
        liver(&sheet)
        bloodCount(&sheet)
        return sheet.calculated
    }

    // MARK: Groups

    private func bloodFats(_ s: inout Sheet) {
        let total = s["total_cholesterol"], hdl = s["hdl"], triglycerides = s["triglycerides"]
        if let total, let hdl {
            s.add("non_hdl", LabFormulas.nonHDL(total: total, hdl: hdl))
            if let triglycerides {
                s.add("ldl", LabFormulas.ldlSampson(total: total, hdl: hdl, triglycerides: triglycerides))
            }
            if let ldl = s["ldl"] { s.add("vldl", LabFormulas.vldl(total: total, hdl: hdl, ldl: ldl)) }
            s.add("tc_hdl_ratio", LabFormulas.ratio(total, hdl))
        }
        // One number for insulin resistance: TG/HDL only stands in when insulin wasn't measured.
        if let hdl, let triglycerides, !s.isPrinted("insulin"), !s.isPrinted("homa_ir") {
            s.add("tg_hdl_ratio", LabFormulas.triglycerideHDLRatio(triglycerides: triglycerides, hdl: hdl))
        }
        if let b = s["apob"], let a = s["apoa1"] { s.add("apob_apoa1_ratio", LabFormulas.ratio(b, a)) }
    }

    private func sugar(_ s: inout Sheet) {
        // With low haemoglobin HbA1c is unreliable, so nothing is calculated from it.
        if let a1c = s["hba1c"], s.range("hemoglobin") != .low { s.add("eag", LabFormulas.averageGlucose(hba1c: a1c)) }
        if let glucose = s["glucose"], let insulin = s["insulin"], s.report.fasting != false, !engine.person.settings.usesInsulin {
            s.add("homa_ir", LabFormulas.homaIR(glucose: glucose, insulin: insulin))
        }
    }

    private func kidneys(_ s: inout Sheet) {
        if let age = engine.person.age(on: s.report.day), let sex = engine.person.sex {
            let creatinine = s["creatinine"], cystatin = s["cystatin_c"]
            if let creatinine, let cystatin {
                s.replace("egfr", LabFormulas.egfr(creatinine: creatinine, cystatinC: cystatin, age: age, sex: sex), formula: "egfr_cr_cys_2021")
            } else if let creatinine {
                s.replace("egfr", LabFormulas.egfr(creatinine: creatinine, age: age, sex: sex), formula: "egfr_ckdepi_2021")
            }
            if let cystatin { s.add("egfr_cys", LabFormulas.egfr(cystatinC: cystatin, age: age, sex: sex)) }
        }
        // In mmol/L urea nitrogen and urea are the same number.
        if let urea = s["urea"] ?? s["bun"], let creatinine = s["creatinine"] {
            s.add("bun_creatinine_ratio", LabFormulas.bunCreatinineRatio(urea: urea, creatinine: creatinine))
        }
        if let albumin = s["urine_albumin"], let creatinine = s["urine_creatinine"] {
            s.add("urine_acr", LabFormulas.urineACR(albumin: albumin, creatinine: creatinine))
        }
    }

    private func proteinsAndMinerals(_ s: inout Sheet) {
        if let calcium = s["calcium"], let albumin = s["albumin"], !s.isPrinted("ionized_calcium"),
           [.low, .high].contains(s.range("albumin")) {
            s.add("corrected_calcium", LabFormulas.correctedCalcium(calcium: calcium, albumin: albumin))
        }
        if let sodium = s["sodium"], let chloride = s["chloride"], let bicarbonate = s["bicarbonate"] {
            s.add("anion_gap", LabFormulas.anionGap(sodium: sodium, chloride: chloride, bicarbonate: bicarbonate))
        }
        if let protein = s["total_protein"], let albumin = s["albumin"] {
            s.add("globulin", LabFormulas.globulin(totalProtein: protein, albumin: albumin))
            s.add("ag_ratio", LabFormulas.albuminGlobulinRatio(totalProtein: protein, albumin: albumin))
        }
    }

    private func iron(_ s: inout Sheet) {
        if let transferrin = s["transferrin"] { s.add("tibc", LabFormulas.bindingCapacity(transferrin: transferrin)) }
        if let iron = s["iron"], let capacity = s["tibc"] {
            s.add("tsat", LabFormulas.transferrinSaturation(iron: iron, bindingCapacity: capacity))
        }
    }

    private func liver(_ s: inout Sheet) {
        guard let ast = s["ast"], let alt = s["alt"] else { return }
        // With both enzymes in range the ratio has no meaning.
        if s.range("ast") == .high || s.range("alt") == .high { s.add("de_ritis", LabFormulas.ratio(ast, alt)) }
        if let platelets = s["platelets"], let age = engine.person.age(on: s.report.day) {
            s.add("fib4", LabFormulas.fib4(age: age, ast: ast, alt: alt, platelets: platelets))
        }
    }

    private func bloodCount(_ s: inout Sheet) {
        if let all = s["leukocytes"], all > 0 {
            for cell in ["neutrophils", "lymphocytes", "monocytes", "eosinophils", "basophils"] {
                if let count = s[cell] { s.add(cell + "_pct", LabFormulas.ratio(count, all).map { $0 * 100 }, formula: "share_of_wbc") }
                if let share = s[cell + "_pct"] { s.add(cell, all * share / 100, formula: "count_from_share") }
            }
        }
        if let neutrophils = s["neutrophils"], let lymphocytes = s["lymphocytes"] {
            s.add("nlr", LabFormulas.ratio(neutrophils, lymphocytes))
        } else if let neutrophils = s["neutrophils_pct"], let lymphocytes = s["lymphocytes_pct"] {
            s.add("nlr", LabFormulas.ratio(neutrophils, lymphocytes))
        }
    }

    // MARK: Working copy of one report

    private struct Sheet {
        let report: LabReport
        let engine: LabStatusEngine
        private var printed: [String: LabResult] = [:]
        private var values: [String: Double] = [:]
        private(set) var calculated: [LabResult] = []

        init(report: LabReport, engine: LabStatusEngine) {
            self.report = report
            self.engine = engine
            for result in report.results {
                guard let id = result.markerId, printed[id] == nil else { continue }
                printed[id] = result
                // "<5" is no number to calculate with, and neither is a value from a damaged sample.
                if let value = result.exact, value.isFinite, value >= 0, !result.issues.contains(.hemolysis) { values[id] = value }
            }
        }

        subscript(id: String) -> Double? { values[id] }
        func isPrinted(_ id: String) -> Bool { printed[id] != nil }

        func range(_ id: String) -> LabStatus.RangeResult? {
            printed[id].flatMap { engine.status(of: $0, on: report.day, fasting: report.fasting) }?.range
        }

        /// Does nothing when the lab printed the value or the formula gave none.
        mutating func add(_ id: String, _ value: Double?, formula: String? = nil) {
            guard printed[id] == nil else { return }
            replace(id, value, formula: formula)
        }

        /// Also replaces a printed value and keeps the lab's own number and range.
        mutating func replace(_ id: String, _ value: Double?, formula: String? = nil) {
            guard let value, value.isFinite, let marker = engine.library[id] else { return }
            let old = printed[id]
            values[id] = value
            calculated.append(LabResult(
                id: LabCalculator.stableID(report.id, id), markerId: id, printedName: old?.printedName ?? "",
                printedValue: old?.printedValue ?? "", value: value, unit: marker.canonicalUnit, canonical: value,
                low: old?.canonicalLimit(old?.low, marker), high: old?.canonicalLimit(old?.high, marker),
                lowInclusive: old?.lowInclusive ?? true, highInclusive: old?.highInclusive ?? true,
                origin: .computed(formula ?? marker.formulaId ?? id)))
        }
    }

    /// The same calculated value keeps its identity in lists: the report's id with the marker mixed into it (FNV-1a).
    static func stableID(_ report: UUID, _ markerId: String) -> UUID {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in markerId.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        var bytes = report.uuid
        withUnsafeMutableBytes(of: &bytes) { buffer in
            for index in 0..<8 { buffer[index] ^= UInt8(truncatingIfNeeded: hash >> (8 * UInt64(index))) }
        }
        return UUID(uuid: bytes)
    }
}

private extension LabResult {
    func canonicalLimit(_ limit: Double?, _ marker: Biomarker) -> Double? {
        guard let limit, let unit = marker.unit(self.unit) else { return nil }
        return unit.toCanonical(limit)
    }
}
