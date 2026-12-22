import Foundation
import HeraBase

/// All markers, with the indexes that make names, units and search quick. Built once, then only read.
///
/// `LabLibrary.shared` is loaded on first use. If the file is missing or damaged it is empty: every function
/// then answers "unknown", nothing crashes.
public struct LabLibrary: Sendable {
    public let markers: [Biomarker]

    private let position: [String: Int]
    /// Normalised name → marker id.
    private let names: [String: String]
    private let units: [[String: UnitHit]]
    private let searchKeys: [SearchKey]
    private let unitKeys: Set<String>
    /// Names of ratios that need their stroke.
    private let withSlash: Set<String>
    let words: LabWordIndex

    struct UnitHit: Sendable {
        let markerId: String
        let unit: LabUnit
    }

    private struct SearchKey: Sendable {
        let key: [UInt8]
        let marker: Int
        let isName: Bool
    }

    /// Rises when Hera learns more tests. The app then looks again at stored results it didn't know.
    public static let version = 2

    /// The tests most people get, with everything about them, and the many that are only made for a reason.
    static let files = ["biomarkers", "biomarkers-more"]

    public static let shared = LabLibrary(markers: files.flatMap { markers(contentsOf: Bundle.module.url(forResource: $0, withExtension: "json")) })

    public init(contentsOf url: URL?) { self.init(markers: LabLibrary.markers(contentsOf: url)) }
    public init(data: Data) { self.init(markers: LabLibrary.markers(data)) }

    private static func markers(contentsOf url: URL?) -> [Biomarker] { markers(url.flatMap { try? Data(contentsOf: $0) } ?? Data()) }
    private static func markers(_ data: Data) -> [Biomarker] { (try? JSONDecoder().decode(Tolerant<Biomarker>.self, from: data))?.elements ?? [] }

    public init(markers: [Biomarker]) {
        var position: [String: Int] = [:]
        var unique: [Biomarker] = []
        for marker in markers where position[marker.id] == nil {
            position[marker.id] = unique.count
            unique.append(marker)
        }
        var names: [String: String] = [:]
        var searchKeys: [SearchKey] = []
        for (index, marker) in unique.enumerated() {
            var seen = Set<String>()
            for (offset, name) in ([marker.names.en, marker.names.de] + marker.aliases).enumerated() {
                let key = LabText.key(name)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                if names[key] == nil { names[key] = marker.id }
                searchKeys.append(SearchKey(key: Array(key.utf8), marker: index, isName: offset < 2))
            }
        }
        let own = unique.map { marker in
            marker.units.map { (LabUnitText.key($0.unit), UnitHit(markerId: marker.id, unit: $0)) }
        }
        self.markers = unique
        self.position = position
        self.names = names
        self.searchKeys = searchKeys
        words = LabWordIndex(unique)
        unitKeys = Set(own.joined().map(\.0))
        withSlash = Set(unique.filter { $0.units[0].unit == "ratio" }.flatMap { marker -> [String] in
            let all = [marker.names.en, marker.names.de] + marker.aliases
            return Set(all.filter { $0.contains("/") }.map(LabText.key)).subtracting(all.filter { !$0.contains("/") }.map(LabText.key)).sorted()
        })
        units = unique.enumerated().map { index, marker in
            // The marker's own units win over those of its siblings.
            let siblings = marker.unitSiblings.compactMap { position[$0] }.flatMap { own[$0] }
            return Dictionary(own[index] + siblings, uniquingKeysWith: { first, _ in first })
        }
    }

    private init(copying other: LabLibrary, names: [String: String]) {
        markers = other.markers
        position = other.position
        units = other.units
        searchKeys = other.searchKeys
        words = other.words
        unitKeys = other.unitKeys
        withSlash = other.withSlash
        self.names = names
    }

    /// The library with the names the person has assigned by hand (name as printed → marker id). They win over the built-in ones.
    public func adding(personalNames: [String: String]) -> LabLibrary {
        var all = names
        for (name, id) in personalNames where position[id] != nil {
            let key = LabText.key(name)
            if !key.isEmpty { all[key] = id }
        }
        return LabLibrary(copying: self, names: all)
    }

    public var isEmpty: Bool { markers.isEmpty }
    /// Number of different names it recognises.
    public var nameCount: Int { names.count }

    public subscript(id: String) -> Biomarker? { position[id].map { markers[$0] } }

    /// The marker with exactly this name or alias, in any spelling of case, accents and punctuation.
    public func marker(named name: String) -> Biomarker? { names[LabText.key(name)].flatMap { self[$0] } }

    func id(forKey key: String) -> String? { names[key] }

    /// The marker with this printed name. "Cholesterin HDL" is not the ratio "Cholesterin/HDL", though both have the same letters.
    func id(printed name: String) -> String? {
        let key = LabText.key(name)
        guard let id = names[key] else { return nil }
        return withSlash.contains(key) && !name.contains("/") ? nil : id
    }

    // MARK: Units

    /// The unit of a marker, or of the sibling that shares its name on paper.
    func unit(_ text: String, of markerId: String) -> UnitHit? {
        position[markerId].flatMap { units[$0][LabUnitText.key(text)] }
    }

    /// True for a unit that some marker is measured in.
    func isUnit(_ text: String) -> Bool {
        let key = LabUnitText.key(text)
        return !key.isEmpty && unitKeys.contains(key)
    }

    /// A printed value in the canonical unit. The marker can change: "Neutrophile 55 %" belongs to the share, not the count.
    /// nil when the marker isn't measured in that unit.
    public func canonical(_ value: Double, unit: String, of markerId: String) -> (markerId: String, value: Double)? {
        guard value.isFinite, let hit = self.unit(unit, of: markerId) else { return nil }
        return (hit.markerId, hit.unit.toCanonical(value))
    }

    // MARK: Search

    /// Markers for a typed text, best first. Finds any part of any name in both languages and forgives small typos.
    /// An empty text gives every marker from A to Z.
    public func search(_ text: String, includingBody: Bool = true) -> [Biomarker] {
        let query = Array(LabText.key(text).utf8)
        guard !query.isEmpty else { return alphabetical(includingBody: includingBody) }
        var scores = [Int](repeating: .max, count: markers.count)
        for entry in searchKeys {
            let score: Int
            if entry.key == query { score = 0 }
            else if entry.key.starts(with: query) { score = entry.isName ? 1 : 2 }
            else if contains(entry.key, query) { score = entry.isName ? 3 : 4 }
            else { continue }
            if score < scores[entry.marker] { scores[entry.marker] = score }
        }
        let words = LabText.words(text).map { Array(LabText.key($0).utf8) }.filter { !$0.isEmpty }
        if words.count > 1 { searchWords(words, scores: &scores) }
        if !scores.contains(where: { $0 < .max }) { searchTypos(query, scores: &scores) }
        return scores.enumerated()
            .filter { $0.element < .max && (includingBody || markers[$0.offset].isMeasuredInLab) }
            .map { (score: $0.element, name: LabText.key(markers[$0.offset].name), marker: markers[$0.offset]) }
            .sorted { ($0.score, $0.name) < ($1.score, $1.name) }
            .map(\.marker)
    }

    /// "cholesterin ldl": every word in one of the marker's names, in any order.
    private func searchWords(_ words: [[UInt8]], scores: inout [Int]) {
        var found = [Set<Int>](repeating: [], count: markers.count)
        for entry in searchKeys where scores[entry.marker] == .max {
            for (index, word) in words.enumerated() where contains(entry.key, word) { found[entry.marker].insert(index) }
        }
        for (index, hits) in found.enumerated() where hits.count == words.count { scores[index] = 5 }
    }

    private func searchTypos(_ query: [UInt8], scores: inout [Int]) {
        for entry in searchKeys {
            guard let edits = LabText.distance(query, entry.key, limit: LabLibrary.allowedEdits(query.count)) else { continue }
            scores[entry.marker] = min(scores[entry.marker], 10 + edits)
        }
    }

    /// Two edits turn one short name into another ("GOT", "GPT"), so short names allow fewer.
    static func allowedEdits(_ length: Int) -> Int { length < 4 ? 0 : length < 6 ? 1 : 2 }

    private func contains(_ text: [UInt8], _ part: [UInt8]) -> Bool {
        guard let first = part.first, text.count >= part.count else { return false }
        for start in 0...(text.count - part.count) where text[start] == first {
            if text[start..<(start + part.count)].elementsEqual(part) { return true }
        }
        return false
    }

    private static let inBrackets = Pattern(#"\(([^()]+)\)"#)

    /// Up to three markers for an unknown name: the one in brackets ("PTZ (Quick)") and those at most two typos away.
    /// For the review screen, never applied by itself.
    public func suggestions(for name: String) -> [Biomarker] {
        if let known = LabLibrary.inBrackets.first(in: name)?.groups[1].flatMap(marker(named:)) { return [known] }
        let key = Array(LabText.key(name).utf8)
        let limit = LabLibrary.allowedEdits(key.count)
        guard limit > 0 else { return [] }
        var best: [Int: Int] = [:]
        for entry in searchKeys {
            guard let edits = LabText.distance(key, entry.key, limit: limit) else { continue }
            best[entry.marker] = min(best[entry.marker] ?? .max, edits)
        }
        return best.sorted { ($0.value, $0.key) < ($1.value, $1.key) }.prefix(3).map { markers[$0.key] }
    }

    public func alphabetical(includingBody: Bool = true) -> [Biomarker] {
        markers.filter { includingBody || $0.isMeasuredInLab }
            .map { (key: LabText.key($0.name), marker: $0) }
            .sorted { $0.key < $1.key }
            .map(\.marker)
    }

    public struct Section: Identifiable, Sendable {
        /// The index letter; "#" for names that start with a digit.
        public let letter: String
        public let markers: [Biomarker]
        public var id: String { letter }
    }

    /// The A to Z list in the app's language.
    public func sections(includingBody: Bool = true) -> [Section] {
        var sections: [Section] = []
        var letter = ""
        var group: [Biomarker] = []
        for marker in alphabetical(includingBody: includingBody) {
            let first = LabText.key(marker.name).first.map { $0.isNumber ? "#" : String($0).uppercased() } ?? "#"
            if first != letter, !group.isEmpty {
                sections.append(Section(letter: letter, markers: group))
                group = []
            }
            letter = first
            group.append(marker)
        }
        if !group.isEmpty { sections.append(Section(letter: letter, markers: group)) }
        return sections
    }

    /// The names the prompt for another AI lists, so that it writes the ones Hera knows.
    public var promptNames: [String] { markers.filter { $0.isMeasuredInLab && !$0.isRare }.map(\.names.en) }
}
