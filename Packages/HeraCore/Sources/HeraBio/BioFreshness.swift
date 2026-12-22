import Foundation

public extension BioDataStatus {
    /// The word for one blood value by the age of its sample: the same rule the calculation uses for the whole test.
    static func lab(age days: Int) -> BioDataStatus { BioQuality.lab(age: days).status }

    /// Counts fully or almost fully, so nothing needs to be done.
    var isCurrent: Bool { self == .upToDate || self == .stillGood }
}

public extension BioRow {
    /// One line for the whole item, for lists that don't split movement into zones.
    init(whole item: BioItem) { self.init(item: item, part: .whole, years: item.years) }
}
