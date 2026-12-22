import Foundation
import HeraBase

/// The formulas behind the calculated values. Inputs and results are in canonical units unless a name says otherwise.
/// nil where a formula isn't valid; nothing is estimated or filled in.
public enum LabFormulas {
    /// mmol/L per mg/dL: 10 / molar mass (cholesterol 386.65, triolein 885.43).
    static let cholesterol = 0.0258632
    static let triglyceride = 0.0112939
    /// µmol/L per mg/dL creatinine (113.12), and mmol/L urea per mg/dL urea nitrogen.
    static let creatinine = 88.4017
    static let ureaNitrogen = 0.356964
    /// µmol iron that 1 g transferrin can bind: 2 per molecule of about 79.6 kg/mol. The spec has no source for it yet.
    static let bindingPerTransferrin = 25.1

    // MARK: Blood fats

    public static func nonHDL(total: Double, hdl: Double) -> Double? { positive(total - hdl) }

    /// Sampson 2020, https://pubmed.ncbi.nlm.nih.gov/32101259/. Not valid from 800 mg/dL triglycerides.
    public static func ldlSampson(total: Double, hdl: Double, triglycerides: Double) -> Double? {
        guard triglycerides >= 0, triglycerides < 800 * triglyceride, total > hdl, hdl > 0 else { return nil }
        let t = total / cholesterol, h = hdl / cholesterol, g = triglycerides / triglyceride
        let rest = t - h
        let ldl = t / 0.948 - h / 0.971 - (g / 8.56 + g * rest / 2140 - g * g / 16_100) - 9.44
        return max(0, ldl * cholesterol)
    }

    /// Only to explain why an older report shows another LDL: many laboratories still calculate this way.
    /// Friedewald 1972, https://pubmed.ncbi.nlm.nih.gov/4337382/. Not valid from 400 mg/dL triglycerides.
    public static func ldlFriedewald(total: Double, hdl: Double, triglycerides: Double) -> Double? {
        guard triglycerides >= 0, triglycerides < 400 * triglyceride, total > hdl, hdl > 0 else { return nil }
        return max(0, total - hdl - triglycerides / triglyceride / 5 * cholesterol)
    }

    /// The rest, so that the parts add up to the total.
    public static func vldl(total: Double, hdl: Double, ldl: Double) -> Double { max(0, total - hdl - ldl) }

    /// Defined on mg/dL. The ratio of mmol/L values would be 2.29 times smaller.
    public static func triglycerideHDLRatio(triglycerides: Double, hdl: Double) -> Double? {
        ratio(triglycerides / triglyceride, hdl / cholesterol)
    }

    // MARK: Sugar

    /// ADAG study 2008, https://pubmed.ncbi.nlm.nih.gov/18540046/. HbA1c in %, result in mmol/L.
    public static func averageGlucose(hba1c: Double) -> Double? { positive(1.5944 * hba1c - 2.5944) }
    /// The same study's equation for mg/dL, as American reports print it.
    public static func averageGlucoseMgDl(hba1c: Double) -> Double? { positive(28.7 * hba1c - 46.7) }

    /// Matthews 1985, https://doi.org/10.1007/BF00280883. Glucose in mmol/L, insulin in mIU/L, both fasting.
    public static func homaIR(glucose: Double, insulin: Double) -> Double? {
        glucose > 0 && insulin > 0 ? glucose * insulin / 22.5 : nil
    }

    // MARK: Kidneys

    /// CKD-EPI 2021, https://www.kidney.org/professionals/ckd-epi-creatinine-equation-2021. Creatinine in µmol/L, adults only.
    public static func egfr(creatinine: Double, age: Int, sex: BiologicalSex) -> Double? {
        guard creatinine > 0, age >= 18 else { return nil }
        let scr = creatinine / LabFormulas.creatinine
        let (kappa, alpha, factor) = sex == .female ? (0.7, -0.241, 1.012) : (0.9, -0.302, 1.0)
        return 142 * pow(min(scr / kappa, 1), alpha) * pow(max(scr / kappa, 1), -1.200) * pow(0.9938, Double(age)) * factor
    }

    /// CKD-EPI 2012 for cystatin C in mg/L.
    /// https://www.niddk.nih.gov/research-funding/research-programs/kidney-clinical-research-epidemiology/laboratory/glomerular-filtration-rate-equations/adults
    public static func egfr(cystatinC: Double, age: Int, sex: BiologicalSex) -> Double? {
        guard cystatinC > 0, age >= 18 else { return nil }
        return 133 * pow(min(cystatinC / 0.8, 1), -0.499) * pow(max(cystatinC / 0.8, 1), -1.328) * pow(0.996, Double(age))
            * (sex == .female ? 0.932 : 1)
    }

    /// CKD-EPI 2021 with both, the most exact of the three. Same page.
    public static func egfr(creatinine: Double, cystatinC: Double, age: Int, sex: BiologicalSex) -> Double? {
        guard creatinine > 0, cystatinC > 0, age >= 18 else { return nil }
        let scr = creatinine / LabFormulas.creatinine
        let (kappa, alpha, factor) = sex == .female ? (0.7, -0.219, 0.963) : (0.9, -0.144, 1.0)
        return 135 * pow(min(scr / kappa, 1), alpha) * pow(max(scr / kappa, 1), -0.544)
            * pow(min(cystatinC / 0.8, 1), -0.323) * pow(max(cystatinC / 0.8, 1), -0.778) * pow(0.9961, Double(age)) * factor
    }

    /// On mg/dL, the way the ratio is defined. Urea in mmol/L; urea nitrogen in mmol/L is the same number.
    public static func bunCreatinineRatio(urea: Double, creatinine: Double) -> Double? {
        ratio(urea / ureaNitrogen, creatinine / LabFormulas.creatinine)
    }

    /// Urine albumin in mg/L and creatinine in mmol/L → mg/g.
    public static func urineACR(albumin: Double, creatinine: Double) -> Double? { ratio(albumin, creatinine).map { $0 * 8.84017 } }

    // MARK: Minerals and proteins

    /// Predicts ionised calcium worse than plain total calcium (https://pubmed.ncbi.nlm.nih.gov/39836424/), so Hera only shows it
    /// when albumin is outside its range.
    public static func correctedCalcium(calcium: Double, albumin: Double) -> Double? { positive(calcium + 0.02 * (40 - albumin)) }

    /// Without potassium.
    public static func anionGap(sodium: Double, chloride: Double, bicarbonate: Double) -> Double { sodium - chloride - bicarbonate }

    public static func globulin(totalProtein: Double, albumin: Double) -> Double? { positive(totalProtein - albumin) }

    public static func albuminGlobulinRatio(totalProtein: Double, albumin: Double) -> Double? {
        globulin(totalProtein: totalProtein, albumin: albumin).flatMap { ratio(albumin, $0) }
    }

    public static func bindingCapacity(transferrin: Double) -> Double? { positive(transferrin * bindingPerTransferrin) }

    /// Iron and binding capacity in µmol/L → %.
    public static func transferrinSaturation(iron: Double, bindingCapacity: Double) -> Double? { ratio(iron, bindingCapacity).map { $0 * 100 } }

    // MARK: Liver, blood count, hormones, body

    /// Sterling 2006. Built for adults from 35 years on.
    public static func fib4(age: Int, ast: Double, alt: Double, platelets: Double) -> Double? {
        guard age >= 35, ast > 0, alt > 0, platelets > 0 else { return nil }
        return Double(age) * ast / (platelets * alt.squareRoot())
    }

    /// Free testosterone in pmol/L from testosterone and SHBG in nmol/L and albumin in g/L (Vermeulen's mass action formula).
    /// The binding constants still have to be checked, so `LabCalculator` leaves this value out; Hera shows testosterone and SHBG.
    public static func freeTestosterone(testosterone: Double, shbg: Double, albumin: Double) -> Double? {
        guard testosterone > 0, shbg > 0, albumin > 0 else { return nil }
        let albuminBinding = 1 + 3.6e4 * albumin / 66_437
        let k = 1e9
        let t = testosterone * 1e-9, s = shbg * 1e-9
        let b = albuminBinding + k * (s - t)
        return (-b + (b * b + 4 * albuminBinding * k * t).squareRoot()) / (2 * albuminBinding * k) * 1e12
    }

    /// Weight in kg, height in cm.
    public static func bmi(weightKg: Double, heightCm: Double) -> Double? {
        heightCm > 0 && weightKg > 0 ? weightKg / (heightCm / 100 * heightCm / 100) : nil
    }

    /// a / b, nil when b is zero or anything is negative or not a number.
    public static func ratio(_ a: Double, _ b: Double) -> Double? {
        a >= 0 && b > 0 && a.isFinite && b.isFinite ? a / b : nil
    }

    private static func positive(_ value: Double) -> Double? { value > 0 && value.isFinite ? value : nil }
}
