import Foundation

/// A value people measure themselves and type in. Blood pressure has two numbers, everything else one.
public struct MeasurementKind: Equatable, Identifiable, Sendable {
    public struct Field: Equatable, Identifiable, Sendable {
        public var metric: MetricID
        private var ownScale: NumberScale
        /// In the unit people read and type.
        public var scale: NumberScale { metric.shownFactor == 1 ? ownScale : ownScale.converted(metric.shownFactor) }
        /// Short name next to the number; only needed when there are two.
        public var name: LocalText?

        public var id: String { metric.rawValue }

        init(metric: MetricID, scale: NumberScale, name: LocalText? = nil) {
            self.metric = metric
            ownScale = scale
            self.name = name
        }

        /// What was typed, in the unit Hera keeps.
        public func kept(_ typed: Double) -> Double { typed / metric.shownFactor }

        /// "86.5 cm". The metric's own format would round a waist to whole numbers.
        public func text(_ value: Double) -> String {
            let unit = metric.shownUnit, number = scale.text(value * metric.shownFactor)
            guard !unit.isEmpty else { return number }
            return number + (unit == "%" && !HeraLanguage.isGerman ? "" : "\u{00A0}") + unit
        }
    }

    public var id: String
    public var name: LocalText
    public var symbol: String
    public var fields: [Field]
    /// How to measure so that two values can be compared.
    public var tip: LocalText

    public var title: String { name.text }
    public var metric: MetricID { fields[0].metric }

    private init(_ id: String, _ name: LocalText, _ symbol: String, _ fields: [Field], tip: LocalText) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.fields = fields
        self.tip = tip
    }

    /// One number, with the name and symbol of its metric.
    private init(_ metric: MetricID, _ limits: ClosedRange<Double>, step: Double, start: Double, _ english: String, _ german: String) {
        self.init(metric.rawValue, metric.info.title, metric.symbol,
                  [Field(metric: metric, scale: NumberScale(limits, step: step, start: start))], tip: LocalText(english, german))
    }

    /// The most asked for first.
    public static let all: [MeasurementKind] = [
        MeasurementKind(.weight, 30...300, step: 0.1, start: 70,
                        "Best in the morning, before breakfast and always on the same scale.",
                        "Am besten in der Früh, vor dem Frühstück und immer auf derselben Waage."),
        MeasurementKind(.waist, 45...200, step: 0.5, start: 85,
                        "Put the tape halfway between the lowest rib and the hip bone, and breathe out.",
                        "Leg das Maßband in die Mitte zwischen unterster Rippe und Hüftknochen und atme aus."),
        MeasurementKind("bloodPressure", LocalText("Blood pressure", "Blutdruck"), "heart.text.clipboard", [
            Field(metric: .systolic, scale: NumberScale(60...280, step: 1, start: 120), name: LocalText("Upper value", "Oberer Wert")),
            Field(metric: .diastolic, scale: NumberScale(30...180, step: 1, start: 80), name: LocalText("Lower value", "Unterer Wert")),
        ], tip: LocalText("Sit still for five minutes first. From three days with readings on, Hera shows a level.",
                          "Sitz davor fünf Minuten ruhig. Ab drei Tagen mit Messungen zeigt Hera eine Stufe.")),
        MeasurementKind(.gripStrength, 1...120, step: 0.5, start: 35,
                        "Sitting, elbow at a right angle. Three tries with the stronger hand, the best one counts.",
                        "Im Sitzen, Ellbogen im rechten Winkel. Drei Versuche mit der stärkeren Hand, der beste zählt."),
        MeasurementKind(.bodyFat, 2...70, step: 0.1, start: 22,
                        "Scales only estimate it. The same device at the same time of day makes values comparable.",
                        "Waagen schätzen das nur. Dasselbe Gerät zur selben Tageszeit macht die Werte vergleichbar."),
        MeasurementKind(.leanMass, 15...200, step: 0.1, start: 55,
                        "Many body fat scales show it: your weight without the fat.",
                        "Viele Körperfettwaagen zeigen sie an: dein Gewicht ohne das Fett."),
        MeasurementKind(.restingHeartRate, 25...150, step: 1, start: 62,
                        "Count while you sit still, best before the first coffee.",
                        "Zähl, während du ruhig sitzt, am besten vor dem ersten Kaffee."),
        MeasurementKind(.bodyTemperature, 33...43, step: 0.1, start: 36.6,
                        "Measure at the same place every time, because ear, mouth and armpit differ.",
                        "Miss immer an derselben Stelle, denn Ohr, Mund und Achsel unterscheiden sich."),
        MeasurementKind(.vo2Max, 10...90, step: 0.1, start: 38,
                        "From a test in a lab or at the gym. Your watch estimates it by itself outdoors.",
                        "Aus einem Test im Labor oder im Studio. Deine Uhr schätzt ihn draußen von selbst."),
        MeasurementKind(.glucoseAverage, 40...400, step: 1, start: 95,
                        "The average of a whole day, as sensors and some meters show it.",
                        "Der Schnitt eines ganzen Tages, wie ihn Sensoren und manche Messgeräte zeigen."),
        MeasurementKind(.glucoseFasting, 40...400, step: 1, start: 90,
                        "After getting up and before breakfast. Single values compare best this way.",
                        "Nach dem Aufstehen und vor dem Frühstück. So lassen sich einzelne Werte am besten vergleichen."),
        MeasurementKind(.oxygen, 70...100, step: 1, start: 97,
                        "Warm fingers and a still hand give the best reading.",
                        "Warme Finger und eine ruhige Hand geben den besten Wert."),
        MeasurementKind(.respiratoryRate, 5...40, step: 0.5, start: 14,
                        "Count your breaths for one minute at rest.",
                        "Zähl deine Atemzüge eine Minute lang in Ruhe."),
        MeasurementKind(.heartRateRecovery, 0...120, step: 1, start: 25,
                        "How far your pulse falls in the first minute after a hard effort.",
                        "Wie weit dein Puls in der ersten Minute nach einer Anstrengung fällt."),
        MeasurementKind(.sixMinuteWalk, 50...1_200, step: 5, start: 550,
                        "How far you get in six minutes of brisk walking on flat ground.",
                        "Wie weit du in sechs Minuten zügigem Gehen auf ebenem Boden kommst."),
    ]

    /// The kind that holds a metric. The BMI follows from the weight. nil = nothing people type in.
    public static func kind(for metric: MetricID?) -> MeasurementKind? {
        guard let metric else { return nil }
        let wanted = metric == .bodyMassIndex ? .weight : metric
        return all.first { $0.fields.contains { $0.metric == wanted } }
    }

    /// What is wrong with the numbers, in the order of `fields`. nil = they can be saved, or one is still missing.
    public func problem(_ values: [Double?]) -> String? {
        for (field, value) in zip(fields, values) {
            guard let value, !field.scale.accepts(value) else { continue }
            return field.scale.limitsText(unit: field.metric.shownUnit)
        }
        guard fields.count == 2, values.count == 2, let upper = values[0], let lower = values[1], upper <= lower else { return nil }
        return tr("The upper value must be higher than the lower one.", "Der obere Wert muss höher sein als der untere.")
    }

    public func canSave(_ values: [Double?]) -> Bool {
        values.count == fields.count && values.allSatisfy { $0 != nil } && problem(values) == nil
    }
}
