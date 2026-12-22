import Foundation
import HeraBase

/// An item ready to be counted.
struct BioEntry: Equatable, Sendable {
    var value: BioValue
    /// 0…1.
    var quality: Double
    /// Error of the input when it is known better than the item table (PhenoAge with filled markers).
    var noise: Double?
}

/// What the items add up to for one person.
struct BioSum: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        /// Overlap weight. Also known for missing items, as if they were there.
        var weight: Double
        var years: Double?
    }

    var raw = 0.0
    var delta = 0.0
    /// One standard deviation in years.
    var sigma = 0.0
    var items: [BioItemID: Item] = [:]
    var zones23 = 0.0
    var zones45 = 0.0
    /// Applied to every item so they still add up after the cap.
    var capScale = 1.0
}

/// Adds the items without counting shared effects twice.
struct BioCombiner: Sendable {
    let curves: BioCurves
    let items: [BioModel.Item]
    /// `overlap[i][j]`: how much item j takes from item i when both are known.
    private let overlap: [[Double]]

    /// Uncertainty of the whole approach in years; different biological clocks easily disagree by more.
    static let modelSD = 1.5
    /// Up to here the sum stands as it is; beyond, several extreme factors stack up and multiplying them is least tested.
    static let capStart = 8.0
    /// The part beyond `capStart` approaches 7 more years, so nothing moves the age by more than 15.
    static let capRoom = 7.0
    /// Half of the 80 % range in standard deviations.
    static let rangeFactor = 1.2816
    /// Curve error when smoking rests on the assumption about vaping or pouches.
    static let assumptionError = 0.6

    init(model: BioModel) {
        curves = BioCurves(model: model)
        let list = model.items.list
        items = list
        var shares: [BioItemID: [BioItemID: Double]] = [:]
        for pair in model.overlaps.pairs {
            shares[pair.a, default: [:]][pair.b] = pair.share
            shares[pair.b, default: [:]][pair.a] = pair.share
        }
        // A strong item loses little to a weak neighbour, a weak one more to a strong one; at most twice the overlap.
        overlap = list.map { a in
            list.map { b in a.id == b.id ? 0 : (shares[a.id]?[b.id] ?? 0) * min(2, b.spread / a.spread) }
        }
    }

    /// Items that share an effect with this one, the largest overlap first.
    func neighbours(of id: BioItemID) -> [BioItemID] {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return [] }
        return items.indices.filter { overlap[i][$0] > 0 }.sorted { overlap[i][$0] > overlap[i][$1] }.map { items[$0].id }
    }

    static let bundled: BioCombiner? = BioModel.bundled.map(BioCombiner.init(model:))

    func item(_ id: BioItemID) -> BioModel.Item? { items.first { $0.id == id } }

    /// The quality that counts: HbA1c adds nothing once PhenoAge is there.
    func qualities(_ entries: [BioItemID: BioEntry]) -> [Double] {
        let hasPhenoAge = (entries[.phenoAge]?.quality ?? 0) > 0
        return items.map { item in
            if item.id == .hba1c, hasPhenoAge { return 0 }
            guard let quality = entries[item.id]?.quality, quality.isFinite else { return 0 }
            return Stats.clamp(quality, 0, 1)
        }
    }

    func confidence(_ entries: [BioItemID: BioEntry]) -> Double {
        zip(items, qualities(entries)).reduce(0) { $0 + $1.0.points * $1.1 }
    }

    func sum(_ entries: [BioItemID: BioEntry], for person: BioPerson) -> BioSum {
        let q = qualities(entries), k = curves.model.k
        var result = BioSum()
        var variance = Self.modelSD * Self.modelSD
        for (i, item) in items.enumerated() {
            var shared = 0.0
            for j in items.indices { shared += q[j] * overlap[i][j] }
            let weight = 1 / (1 + shared)
            var years: Double?
            if q[i] > 0, let entry = entries[item.id] {
                let share = weight * item.credibility * q[i] / k
                let own = share * curves.difference(item.id, entry.value, person)
                years = own
                result.raw += own
                var error = item.curveError
                switch entry.value {
                case .zones(let zones):
                    let parts = curves.zoneShares(zones)
                    result.zones23 = share * parts.zones23
                    result.zones45 = share * parts.zones45
                case .smoking(let smoking) where curves.restsOnAssumption(smoking, age: person.age): error = Self.assumptionError
                default: break
                }
                let noise = share * curves.noiseSlope(item.id, entry.value, noise: entry.noise ?? item.noise, person)
                variance += error * own * error * own + noise * noise
            }
            if item.points > 0 {
                let unknown = (1 - q[i]) * weight * item.spread
                variance += unknown * unknown
            }
            result.items[item.id] = BioSum.Item(weight: weight, years: years)
        }
        result.sigma = variance.squareRoot()
        result.delta = Self.capped(result.raw)
        result.capScale = result.raw == 0 ? 1 : result.delta / result.raw
        let scale = result.capScale
        result.items = result.items.mapValues { BioSum.Item(weight: $0.weight, years: $0.years.map { $0 * scale }) }
        result.zones23 *= result.capScale
        result.zones45 *= result.capScale
        return result
    }

    static func capped(_ raw: Double) -> Double {
        guard abs(raw) > capStart else { return raw }
        let size = capStart + capRoom * tanh((abs(raw) - capStart) / capRoom)
        return raw < 0 ? -size : size
    }
}
