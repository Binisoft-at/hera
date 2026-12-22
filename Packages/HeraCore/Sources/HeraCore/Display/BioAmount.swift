import Foundation
import HeraBase
import HeraBio
import HeraSleep

/// How the numbers of a row are written for this person. Alcohol is told in drinks a week, in the size of the person's own
/// glass, because nobody thinks in grams a day. Everything else keeps the unit of the calculation.
public struct BioAmount: Equatable, Sendable {
    public var item: BioItemID
    public var unit: BioUnit
    public var gramsPerDrink: Double

    public init(_ row: BioRow, gramsPerDrink: Double = Alcohol.defaultGramsPerDrink) {
        item = row.item.id
        unit = row.unit
        self.gramsPerDrink = gramsPerDrink > 0 ? gramsPerDrink : Alcohol.defaultGramsPerDrink
    }

    private var isAlcohol: Bool { item == .alcohol && unit == .gramsPerDay }

    /// From the number of the calculation to the one people see: grams a day to drinks a week, 0.48 to 48% of the height.
    var factor: Double { isAlcohol ? 7 / gramsPerDrink : unit == .waistToHeight ? 100 : 1 }

    public func text(_ value: Double?) -> String {
        guard isAlcohol, let value, value.isFinite else { return unit.text(value) }
        return Alcohol.weekText(drinks: max(0, value) * factor)
    }

    /// The end of a range. It comes out of a curve: "above 7,204 steps" would only pretend to be exact.
    func border(_ value: Double) -> String { text(unit == .stepsPerDay ? (value / 100).rounded() * 100 : value) }

    /// The grams behind the drinks: "98 g of pure alcohol". nil for everything else and for nothing drunk.
    public func grams(_ value: Double?) -> String? {
        guard isAlcohol, let value, value > 0 else { return nil }
        let grams = HeraFormat.number(value * 7)
        return tr("\(grams)\u{00A0}g of pure alcohol a week, one drink is \(HeraFormat.number(gramsPerDrink))\u{00A0}g",
                  "\(grams)\u{00A0}g reiner Alkohol pro Woche, ein Getränk sind \(HeraFormat.number(gramsPerDrink))\u{00A0}g")
    }

    /// Smallest height of a chart in the numbers people see, so a tiny change never looks dramatic.
    var minimumSpan: Double {
        switch unit {
        case .hours: 1.5
        case .regularity, .score: 15
        case .stepsPerDay: 2_000
        case .minutesPerWeek: 40
        case .vo2, .cigarettesPerDay, .waistToHeight, .percent: item == .hba1c ? 0.6 : 4
        case .beatsPerMinute: 8
        case .bodyMassIndex, .yearsSinceQuitting: 2
        case .kilograms: 6
        case .gramsPerDay: 4
        case .mmHg: 12
        case .mmolPerLiter: 0.9
        case .mgPerDeciliter, .nmolPerLiter: 20
        case .metHoursPerWeek, .years: 5
        case .logHazard: 1
        }
    }
}

public extension BioRow {
    /// The value as every page shows it.
    func text(gramsPerDrink: Double) -> String {
        guard item.id == .alcohol, value != nil else { return valueText }
        return BioAmount(self, gramsPerDrink: gramsPerDrink).text(value)
    }
}

public extension BioImprovement {
    /// "Walk 2,000 more steps a day". Alcohol in drinks like on every other page.
    func text(gramsPerDrink: Double) -> String {
        guard step == .lessAlcohol, let perWeek = Alcohol.drinks(grams: 7, gramsPerDrink: gramsPerDrink) else { return BioTexts.step(self) }
        let drinks = Alcohol.weekText(drinks: to * perWeek, insteadOf: from * perWeek)
        return tr("Less alcohol: \(drinks)", "Weniger Alkohol: \(drinks)")
    }
}
