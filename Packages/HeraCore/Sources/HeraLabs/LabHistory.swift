import Foundation
import HeraBase

/// One result on the curve of its marker.
public struct LabPoint: Equatable, Identifiable, Sendable {
    public var reportId: UUID
    public var day: DayKey
    public var time: ClockTime?
    public var lab: String?
    public var fasting: Bool?
    public var result: LabResult
    /// nil for a result in words.
    public var status: LabStatus?

    public var id: UUID { result.id }
}

/// All reports of one person, with the calculated values, sorted by marker. Build it once after reports, profile or settings change;
/// every view then only reads.
public struct LabHistory: Sendable {
    public let engine: LabStatusEngine
    /// Oldest first.
    public let reports: [LabReport]

    private let byReport: [UUID: [LabPoint]]
    private let byMarker: [String: [LabPoint]]
    private let byCard: [String: [LabPoint]]

    public init(reports: [LabReport], engine: LabStatusEngine) {
        self.engine = engine
        let sorted = reports.sorted { ($0.day, $0.time ?? ClockTime(minutes: 0), $0.id.uuidString) < ($1.day, $1.time ?? ClockTime(minutes: 0), $1.id.uuidString) }
        self.reports = sorted
        let calculator = LabCalculator(engine: engine)
        var byReport: [UUID: [LabPoint]] = [:]
        var byMarker: [String: [LabPoint]] = [:]
        var byCard: [String: [LabPoint]] = [:]
        for report in sorted {
            let points = calculator.results(of: report).map { result in
                LabPoint(reportId: report.id, day: report.day, time: report.time, lab: report.lab, fasting: report.fasting, result: result,
                         status: engine.status(of: result, on: report.day, fasting: report.fasting))
            }
            byReport[report.id] = points
            var cards: [String: LabPoint] = [:]
            for point in points {
                guard let id = point.result.markerId, let marker = engine.library[id] else { continue }
                byMarker[id, default: []].append(point)
                // Urea and BUN of one sample are one point: the card's own marker wins over a merged one.
                if cards[marker.cardId] == nil || id == marker.cardId { cards[marker.cardId] = point }
            }
            for (id, point) in cards { byCard[id, default: []].append(point) }
        }
        self.byReport = byReport
        self.byMarker = byMarker
        self.byCard = byCard
    }

    /// The curve on a marker's card, oldest first. Includes merged markers: BUN is on the curve of urea.
    public func points(for markerId: String) -> [LabPoint] { byCard[markerId] ?? byMarker[markerId] ?? [] }

    public func latest(_ markerId: String) -> LabPoint? { points(for: markerId).last }

    /// Everything in one report, printed values first, then the calculated ones.
    public func points(in reportId: UUID) -> [LabPoint] { byReport[reportId] ?? [] }

    /// Markers with at least one result, from A to Z. One per card.
    public var markers: [Biomarker] { engine.library.alphabetical().filter { byCard[$0.id] != nil } }

    /// Results of tests Hera doesn't know, newest first.
    public var unknownTests: [LabPoint] {
        reports.reversed().flatMap { points(in: $0.id).filter { point in point.result.markerId.flatMap { engine.library[$0] } == nil } }
    }

    public func change(_ markerId: String) -> LabChange? {
        engine.library[markerId].flatMap { LabTrend.latestChange($0, points(for: markerId)) }
    }

    // MARK: "42 of 47 in range"

    public struct Count: Equatable, Sendable {
        public var inRange: Int
        /// Only results with a printed range that can be compared with it.
        public var compared: Int

        public var text: String { tr("\(inRange) of \(compared) in range", "\(inRange) von \(compared) im Bereich") }
    }

    public static func count(_ points: [LabPoint]) -> Count {
        let compared = points.filter { $0.status?.source == .report && [.inRange, .low, .high].contains($0.status?.range) }
        return Count(inRange: compared.filter { $0.status?.range == .inRange }.count, compared: compared.count)
    }

    /// Over the newest result of every marker. No percentage and no lab score.
    public var count: Count { LabHistory.count(byCard.values.compactMap(\.last)) }
    public func count(in reportId: UUID) -> Count { LabHistory.count(points(in: reportId)) }

    // MARK: Red flags

    /// The banner for one marker, from its newest number. `trainedHard`: a strength or long endurance session in the five days before that day.
    public func banner(for markerId: String, today: DayKey, trainedHard: (DayKey) -> Bool = { _ in false }) -> RedFlagBanner? {
        guard let point = points(for: markerId).last(where: { $0.status != nil }), let status = point.status else { return nil }
        return RedFlagBanner(status, result: point.result, day: point.day, today: today,
                             hardTrainingBefore: status.markerId == "ck" && trainedHard(point.day))
    }

    /// All banners, urgent ones first, then the newest.
    public func banners(today: DayKey, trainedHard: (DayKey) -> Bool = { _ in false }) -> [RedFlagBanner] {
        byCard.keys.compactMap { banner(for: $0, today: today, trainedHard: trainedHard) }
            .sorted { a, b in
                if a.level != b.level { return a.level > b.level }
                return a.day != b.day ? a.day > b.day : a.markerId < b.markerId
            }
    }

    // MARK: Notes under a value

    /// mg/L. WHO ferritin guideline 2020, https://www.ncbi.nlm.nih.gov/books/NBK569877/.
    private static let inflammationCRP = 5.0

    /// Sentences a value needs to be read correctly: calculated by Hera, assumes fasting, HbA1c with low haemoglobin, the lipid goal in use.
    public func notes(for point: LabPoint) -> [String] {
        guard let id = point.result.markerId else { return [] }
        var notes: [String] = []
        if point.result.origin.isComputed { notes.append(LabWording.computed + ".") }
        if id == "homa_ir", point.fasting == nil { notes.append(LabWording.assumesFasting) }
        if id == "hba1c", points(in: point.reportId).contains(where: { $0.result.markerId == "hemoglobin" && $0.status?.range == .low }) {
            notes.append(LabWording.hba1cUnreliable)
        }
        if id == "ferritin", points(in: point.reportId).contains(where: { ["crp", "hs_crp"].contains($0.result.markerId) && $0.result.exact ?? 0 > LabHistory.inflammationCRP }) {
            notes.append(LabWording.ferritinWithInflammation)
        }
        if let goal = engine.person.settings.lipidGoal.sentence(for: id) { notes.append(goal) }
        if point.result.issues.contains(.feuOrDdu) { notes.append(LabIssue.feuOrDdu.text) }
        return notes
    }

    // MARK: Biological Age

    /// What Biological Age may read. The first ten are the inputs of PhenoAge; `rdw_sd` is another unit and must never stand in for `rdw_cv`.
    public static let bioAgeMarkers: Set<String> = [
        "albumin", "creatinine", "glucose", "hs_crp", "crp", "lymphocytes_pct", "mcv", "rdw_cv", "alp", "leukocytes",
        "apob", "non_hdl", "ldl", "hba1c", "lpa", "lpa_mass", "cystatin_c", "egfr",
    ]

    /// One value for Biological Age, in the canonical unit (CRP in mg/L: divide by 10 for PhenoAge).
    public struct BioAgeValue: Codable, Equatable, Sendable {
        public var markerId: String
        public var canonical: Double
        /// "<5": `canonical` is then the limit.
        public var qualifier: LabQualifier?
        public var day: DayKey
        /// Values with the same id come from one sample.
        public var reportId: UUID
        public var fasting: Bool?
        public var isComputed: Bool
    }

    /// All values Biological Age can use from all reports, oldest first. Shares are calculated from counts, LDL and non-HDL where the lab
    /// printed none. Values from damaged samples are left out.
    public var bioAgeValues: [BioAgeValue] {
        reports.flatMap { report in
            points(in: report.id).compactMap { point in
                guard let id = point.result.markerId, LabHistory.bioAgeMarkers.contains(id), let canonical = point.result.canonical,
                      canonical.isFinite, !point.result.issues.contains(.hemolysis) else { return nil }
                return BioAgeValue(markerId: id, canonical: canonical, qualifier: point.result.qualifier, day: point.day,
                                   reportId: point.reportId, fasting: point.fasting, isComputed: point.result.origin.isComputed)
            }
        }
    }
}
