import Foundation
import HeraBase

// The marker library as it stands in Resources/biomarkers.json. Decoding is forgiving: a field that
// is missing or has an unknown value gets a neutral default, so a newer file never breaks an older app.

/// One lab value (or one value from Apple Health that is shown next to them) with everything Hera knows about it.
public struct Biomarker: Sendable, Identifiable, Hashable {
    public let id: String
    public let names: LocalText
    /// Other names on reports, German and English.
    public let aliases: [String]
    public let category: LabCategory
    public let kind: Kind
    public let specimen: Specimen
    public let canonicalUnit: String
    /// What Austrian and German laboratories usually print.
    public let displayUnit: String
    /// Decimals in the display unit.
    public let decimals: Int
    /// The first one is the canonical unit.
    public let units: [LabUnit]
    /// Fallback ranges in the canonical unit. Orientation only, never the basis of a coloured verdict.
    public let ranges: [LabRange]
    public let evidence: LabEvidence
    /// nil = no guideline or outcome data names a better zone than the range.
    public let optimal: OptimalZone?
    public let higherIsWorse: Bool
    public let lowerIsWorse: Bool
    public let redFlags: [RedFlagLimit]
    /// Outside of it Hera asks "Is this right?". It never discards a value.
    public let plausible: ClosedBounds
    /// Natural and laboratory variation; nil for the markers without published data.
    public let variation: LabVariation?
    public let about: LocalText
    public let importance: LocalText
    public let tips: [LabTip]
    public let related: [String]
    public let isPhenoAgeInput: Bool
    public let fastingRecommended: Bool
    /// Same name on paper, other unit, other marker ("Neutrophile" in % and in G/l).
    public let unitSiblings: [String]
    /// Stored on its own, shown on that marker's card and curve.
    public let mergeInto: String?
    /// Set when Hera can calculate it.
    public let formulaId: String?
    public let source: String?
    public let loinc: String?
    /// Only measured for a reason. Such a marker is in no list until there is a value.
    public let isRare: Bool
    /// Laboratories use their own units for it, so any unit is right. Only values in a unit from `units` can be converted.
    public let takesAnyUnit: Bool

    public enum Kind: String, Codable, Sendable { case lab, derived, healthkit }
    public enum Specimen: String, Codable, Sendable { case blood, urine, stool, saliva, body }

    public var name: String { names.text }
    public var isMeasuredInLab: Bool { kind != .healthkit }

    /// The marker whose card and curve show this one.
    public var cardId: String { mergeInto ?? id }

    /// The page behind range or goal, if the source is one.
    public var sourceURL: URL? { source.flatMap(LabLink.url) }

    public static func == (a: Biomarker, b: Biomarker) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

public struct LabUnit: Codable, Equatable, Sendable {
    public let unit: String
    public let factor: Double
    /// Only HbA1c in mmol/mol has one.
    public let offset: Double

    public init(unit: String, factor: Double, offset: Double = 0) {
        self.unit = unit
        self.factor = factor
        self.offset = offset
    }

    public func toCanonical(_ value: Double) -> Double { value * factor + offset }
    public func fromCanonical(_ canonical: Double) -> Double { (canonical - offset) / factor }
    public var isCanonical: Bool { factor == 1 && offset == 0 }

    enum CodingKeys: String, CodingKey { case unit, factor = "factorToCanonical", offset }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = try c.decode(String.self, forKey: .unit)
        factor = try c.decode(Double.self, forKey: .factor)
        offset = c.lenient(Double.self, .offset) ?? 0
        guard factor > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .factor, in: c, debugDescription: "A factor must be positive")
        }
    }
}

/// A fallback range for a sex and an age, both limits included.
public struct LabRange: Equatable, Sendable {
    /// nil = both.
    public let sex: BiologicalSex?
    public let ageMin: Int?
    public let ageMax: Int?
    public let low: Double?
    public let high: Double?
}

/// How well a fallback range is supported. Shown as a "how sure is this" line.
public enum LabEvidence: String, Codable, Sendable {
    case seenInSource = "seen-in-source"
    case partlySeen = "partly-seen"
    case secondarySource = "secondary-source"
    case typical = "typical-not-verified"
    case derived
    case none

    public var text: String? {
        switch self {
        case .seenInSource:
            tr("This range comes from a published reference list.", "Dieser Bereich stammt aus einer veröffentlichten Referenzliste.")
        case .partlySeen:
            tr("Part of this range comes from a published reference list, part is a usual value.",
               "Ein Teil dieses Bereichs stammt aus einer veröffentlichten Referenzliste, ein Teil ist ein üblicher Wert.")
        case .secondarySource:
            tr("This range comes from a collection that names a textbook.", "Dieser Bereich stammt aus einer Sammlung, die ein Lehrbuch nennt.")
        case .typical:
            tr("A usual range for adults. Laboratories differ, so take it as rough orientation.",
               "Ein üblicher Bereich für Erwachsene. Labore unterscheiden sich, nimm ihn als grobe Orientierung.")
        case .derived:
            tr("This range is calculated from the range of another value.", "Dieser Bereich ist aus dem Bereich eines anderen Werts berechnet.")
        case .none: nil
        }
    }
}

/// Where a guideline or outcome data sees the best values. A second, thinner band beside the range.
public struct OptimalZone: Equatable, Sendable {
    public let low: Double?
    public let high: Double?
    public let female: Bounds?
    public let male: Bounds?
    public let note: LocalText
    public let source: String?

    public struct Bounds: Equatable, Sendable {
        public let low: Double?
        public let high: Double?
    }

    public var sourceURL: URL? { source.flatMap(LabLink.url) }

    public func bounds(sex: BiologicalSex?) -> Bounds {
        switch sex {
        case .female: female ?? Bounds(low: low, high: high)
        case .male: male ?? Bounds(low: low, high: high)
        case nil: Bounds(low: low, high: high)
        }
    }
}

/// `urgent` = laboratories report such values by phone. `contact` = talk to a doctor about it.
public enum RedFlagLevel: String, Codable, Comparable, Sendable {
    case contact, urgent

    public static func < (a: RedFlagLevel, b: RedFlagLevel) -> Bool { a == .contact && b == .urgent }
}

public struct RedFlagLimit: Equatable, Sendable {
    public let level: RedFlagLevel
    /// nil = both.
    public let sex: BiologicalSex?
    public let low: Double?
    public let high: Double?
}

public struct ClosedBounds: Equatable, Sendable {
    public let low: Double
    public let high: Double?

    public func contains(_ value: Double) -> Bool { value >= low && value <= high ?? .infinity }
}

/// Coefficients of variation in percent, for "is this change real?".
public struct LabVariation: Codable, Equatable, Sendable {
    /// Within one healthy person.
    public let cvi: Double
    /// Of the measurement, as Hera uses it.
    public let cva: Double
    public let source: String?

    enum CodingKeys: String, CodingKey { case cvi, cva = "cvaUsed", source }
}

public struct LabTip: Equatable, Sendable, Identifiable {
    /// SF Symbol.
    public let symbol: String
    public let title: LocalText
    public let text: LocalText

    public var id: String { title.en }
}

public enum LabCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case bloodCount = "blood_count"
    case iron, lipids, metabolic, kidney, electrolytes
    case liverPancreas = "liver_pancreas"
    case proteins
    case inflammationImmune = "inflammation_immune"
    case vitaminsMinerals = "vitamins_minerals"
    case fattyAcids = "fatty_acids"
    case thyroid, hormones
    case heartMuscle = "heart_muscle"
    case coagulation
    case heavyMetals = "heavy_metals"
    case screening
    case tumourMarkers = "tumor_markers"
    case infections, urine, stool
    case bloodGas = "blood_gas"
    case body, other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bloodCount: tr("Blood count", "Blutbild")
        case .iron: tr("Iron", "Eisen")
        case .lipids: tr("Blood fats", "Blutfette")
        case .metabolic: tr("Sugar metabolism", "Zuckerstoffwechsel")
        case .kidney: tr("Kidneys", "Nieren")
        case .electrolytes: tr("Electrolytes", "Elektrolyte")
        case .liverPancreas: tr("Liver and pancreas", "Leber und Bauchspeicheldrüse")
        case .proteins: tr("Proteins", "Eiweiße")
        case .inflammationImmune: tr("Inflammation and immune system", "Entzündung und Immunsystem")
        case .vitaminsMinerals: tr("Vitamins and minerals", "Vitamine und Mineralstoffe")
        case .fattyAcids: tr("Fatty acids", "Fettsäuren")
        case .thyroid: tr("Thyroid", "Schilddrüse")
        case .hormones: tr("Hormones", "Hormone")
        case .heartMuscle: tr("Heart and muscles", "Herz und Muskeln")
        case .coagulation: tr("Clotting", "Gerinnung")
        case .heavyMetals: tr("Heavy metals", "Schwermetalle")
        case .screening: tr("Screening", "Vorsorge")
        case .tumourMarkers: tr("Tumour markers", "Tumormarker")
        case .infections: tr("Infections and vaccinations", "Infektionen und Impfschutz")
        case .urine: tr("Urine", "Harn")
        case .stool: tr("Stool", "Stuhl")
        case .bloodGas: tr("Blood gases", "Blutgase")
        case .body: tr("Body", "Körper")
        case .other: tr("Other", "Sonstige")
        }
    }

    /// Only symbols that the marker library uses too, so one test in the app covers them all.
    public var symbol: String {
        switch self {
        case .bloodCount: "drop.fill"
        case .iron: "mountain.2.fill"
        case .lipids: "drop.halffull"
        case .metabolic: "cube.fill"
        case .kidney: "waterbottle.fill"
        case .electrolytes: "drop.triangle.fill"
        case .liverPancreas: "mug.fill"
        case .proteins: "fork.knife"
        case .inflammationImmune: "allergens"
        case .vitaminsMinerals: "carrot.fill"
        case .fattyAcids: "fish.fill"
        case .thyroid: "flame.fill"
        case .hormones: "calendar"
        case .heartMuscle: "heart.circle.fill"
        case .coagulation: "syringe.fill"
        case .heavyMetals: "house.fill"
        case .screening: "stethoscope"
        case .tumourMarkers: "magnifyingglass"
        case .infections: "exclamationmark.shield.fill"
        case .urine: "drop.triangle.fill"
        case .stool: "leaf.fill"
        case .bloodGas: "wind"
        case .body: "scalemass.fill"
        case .other: "list.clipboard.fill"
        }
    }
}

enum LabLink {
    static func url(_ text: String) -> URL? {
        text.hasPrefix("https://") ? URL(string: text) : nil
    }
}

// MARK: - Decoding

extension KeyedDecodingContainer {
    /// The value, or nil when the key is missing, null or of another type.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? { (try? decodeIfPresent(type, forKey: key)) ?? nil }
}

/// Keeps the readable elements of an array instead of failing as a whole.
struct Tolerant<Element: Decodable>: Decodable {
    var elements: [Element] = []

    private struct Slot: Decodable {
        let value: Element?
        init(from decoder: Decoder) { value = try? Element(from: decoder) }
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        while !container.isAtEnd {
            if let value = try container.decode(Slot.self).value { elements.append(value) }
        }
    }
}

extension LabRange: Decodable {
    enum CodingKeys: String, CodingKey { case sex, ageMin, ageMax, low, high }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sex = try LabRange.sex(c, .sex)
        ageMin = c.lenient(Int.self, .ageMin)
        ageMax = c.lenient(Int.self, .ageMax)
        low = c.lenient(Double.self, .low)
        high = c.lenient(Double.self, .high)
    }

    /// "any" is nil. An unknown word fails, so a range is never applied to the wrong people.
    static func sex<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) throws -> BiologicalSex? {
        guard let text = try c.decodeIfPresent(String.self, forKey: key), text != "any" else { return nil }
        guard let sex = BiologicalSex(rawValue: text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Unknown sex \(text)")
        }
        return sex
    }
}

extension RedFlagLimit: Decodable {
    enum CodingKeys: String, CodingKey { case level, sex, low, high }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = try c.decode(RedFlagLevel.self, forKey: .level)
        sex = try LabRange.sex(c, .sex)
        low = c.lenient(Double.self, .low)
        high = c.lenient(Double.self, .high)
    }
}

extension ClosedBounds: Decodable {
    enum CodingKeys: String, CodingKey { case low, high }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        low = c.lenient(Double.self, .low) ?? 0
        high = c.lenient(Double.self, .high)
    }
}

extension OptimalZone.Bounds: Decodable {}

extension OptimalZone: Decodable {
    enum CodingKeys: String, CodingKey { case low, high, bySex, source, en = "text_en", de = "text_de" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        low = c.lenient(Double.self, .low)
        high = c.lenient(Double.self, .high)
        let bySex = c.lenient([String: Bounds].self, .bySex)
        female = bySex?[BiologicalSex.female.rawValue]
        male = bySex?[BiologicalSex.male.rawValue]
        let en = c.lenient(String.self, .en) ?? ""
        note = LocalText(en, c.lenient(String.self, .de) ?? en)
        source = c.lenient(String.self, .source)
        guard low != nil || high != nil else {
            throw DecodingError.dataCorruptedError(forKey: .low, in: c, debugDescription: "No zone")
        }
    }
}

extension LabTip: Decodable {
    enum CodingKeys: String, CodingKey { case symbol, title, text, titleDE = "title_de", textDE = "text_de" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try c.decode(String.self, forKey: .symbol)
        let titleEN = try c.decode(String.self, forKey: .title)
        let textEN = try c.decode(String.self, forKey: .text)
        title = LocalText(titleEN, c.lenient(String.self, .titleDE) ?? titleEN)
        text = LocalText(textEN, c.lenient(String.self, .textDE) ?? textEN)
    }
}

extension Biomarker: Decodable {
    enum CodingKeys: String, CodingKey {
        case id, aliases, category, kind, specimen, canonicalUnit, defaultDisplayUnit, decimals, units, refRanges, refRangeStatus,
             optimal, higherIsWorse, lowerIsWorse, redFlags, plausible, variation, whatIsIt, whyItMatters, improve, related,
             phenoAge, fastingRecommended, unitSiblings, mergeInto, formulaId, source, loinc, rare, anyUnit
        case nameEN = "name_en", nameDE = "name_de", whatIsItDE = "whatIsIt_de", whyItMattersDE = "whyItMatters_de"
    }

    /// Fails only without an id, a name or a usable canonical unit: such an entry can't be shown or converted.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        let nameEN = try c.decode(String.self, forKey: .nameEN)
        names = LocalText(nameEN, c.lenient(String.self, .nameDE) ?? nameEN)
        aliases = c.lenient(Tolerant<String>.self, .aliases)?.elements ?? []
        category = c.lenient(LabCategory.self, .category) ?? .other
        kind = c.lenient(Kind.self, .kind) ?? .lab
        specimen = c.lenient(Specimen.self, .specimen) ?? .blood
        let readUnits = c.lenient(Tolerant<LabUnit>.self, .units)?.elements ?? []
        guard let first = readUnits.first, first.isCanonical else {
            throw DecodingError.dataCorruptedError(forKey: .units, in: c, debugDescription: "The first unit must be canonical")
        }
        units = readUnits
        canonicalUnit = first.unit
        let shown = c.lenient(String.self, .defaultDisplayUnit)
        displayUnit = readUnits.first { $0.unit == shown }?.unit ?? first.unit
        decimals = max(0, min(c.lenient(Int.self, .decimals) ?? 1, 4))
        ranges = c.lenient(Tolerant<LabRange>.self, .refRanges)?.elements ?? []
        evidence = c.lenient(LabEvidence.self, .refRangeStatus) ?? .none
        optimal = c.lenient(OptimalZone.self, .optimal)
        higherIsWorse = c.lenient(Bool.self, .higherIsWorse) ?? false
        lowerIsWorse = c.lenient(Bool.self, .lowerIsWorse) ?? false
        redFlags = c.lenient(Tolerant<RedFlagLimit>.self, .redFlags)?.elements ?? []
        plausible = c.lenient(ClosedBounds.self, .plausible) ?? ClosedBounds(low: 0, high: nil)
        variation = c.lenient(LabVariation.self, .variation)
        let aboutEN = c.lenient(String.self, .whatIsIt) ?? ""
        about = LocalText(aboutEN, c.lenient(String.self, .whatIsItDE) ?? aboutEN)
        let whyEN = c.lenient(String.self, .whyItMatters) ?? ""
        importance = LocalText(whyEN, c.lenient(String.self, .whyItMattersDE) ?? whyEN)
        tips = c.lenient(Tolerant<LabTip>.self, .improve)?.elements ?? []
        related = c.lenient([String].self, .related) ?? []
        isPhenoAgeInput = c.lenient(Bool.self, .phenoAge) ?? false
        fastingRecommended = c.lenient(Bool.self, .fastingRecommended) ?? false
        unitSiblings = c.lenient([String].self, .unitSiblings) ?? []
        mergeInto = c.lenient(String.self, .mergeInto)
        formulaId = c.lenient(String.self, .formulaId)
        source = c.lenient(String.self, .source)
        loinc = c.lenient(String.self, .loinc)
        isRare = c.lenient(Bool.self, .rare) ?? false
        takesAnyUnit = c.lenient(Bool.self, .anyUnit) ?? false
    }
}
