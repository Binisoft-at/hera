import Foundation
import HeraBase
import HeraSleep

/// What Hera took over from the score file of Maria, George or Nina. Their files only reach back two months; what has been shown stays in
/// here. Lives in the database that never leaves the device.
struct SisterScoreBook: Codable, Equatable, Sendable {
    /// "local.": the Mac gets the finished Health Score, not this.
    static func key(_ app: SiblingApp) -> String { "local.sister.\(app.rawValue)" }

    /// Date of the file that was read last. nil when a part of it was broken: then it is read again with every look.
    var fileDate: Date?
    var writtenAt: Date?
    /// Oldest first.
    var scores: [SisterScore] = []
    /// Only from George.
    var fitness: FitnessState?

    func byDay(_ kind: SisterScoreKind) -> [DayKey: SisterScore] {
        Dictionary(scores.filter { $0.kind == kind }.map { ($0.day, $0) }) { _, new in new }
    }

    /// Takes the file over and tells what is different now.
    mutating func take(_ delivery: SisterDelivery, changedAt: Date) -> (kinds: Set<SisterScoreKind>, first: DayKey?) {
        var kinds: Set<SisterScoreKind> = [], changed: [DayKey] = [], result: [SisterScore] = []
        for kind in SisterScoreKind.allCases {
            var known = byDay(kind)
            let fresh = Dictionary(delivery.scores.filter { $0.kind == kind }.map { ($0.day, $0) }) { _, new in new }
            for (day, score) in fresh where known[day] != score {
                if known[day]?.says(score) != true { changed.append(day) }
                known[day] = score
                kinds.insert(kind)
            }
            // The file is everything the app has to say about its two months. But a broken day in it isn't a day that is gone.
            if delivery.skipped == 0 {
                for day in known.keys where day >= delivery.firstDay && fresh[day] == nil {
                    known[day] = nil
                    changed.append(day)
                    kinds.insert(kind)
                }
            }
            result += known.values
        }
        if fitness != delivery.fitness { kinds.insert(.fitness) }
        scores = result.sorted { ($0.day, $0.kind.rawValue) < ($1.day, $1.kind.rawValue) }
        (fileDate, writtenAt, fitness) = (delivery.skipped == 0 ? changedAt : nil, delivery.writtenAt, delivery.fitness)
        return (kinds, changed.min())
    }
}

/// What a look at the score file of Maria, George or Nina found.
public struct SisterLook: Equatable, Sendable {
    /// When the app wrote what Hera has now. nil when it doesn't deliver.
    public var writtenAt: Date?
    public var changedKinds: Set<SisterScoreKind>
    /// The first day with another score than before. nil when nothing has changed.
    public var firstChanged: DayKey?
    /// The first scores have arrived.
    public var isNewSource = false
    /// The newest score of each kind, for the page of the app.
    public var newest: [SisterScore]
    /// George's own number.
    public var fitness: FitnessState?
    /// Shown on the page of the connected apps.
    public var problem: ExchangeScan.Problem?

    public init(writtenAt: Date? = nil, changedKinds: Set<SisterScoreKind> = [], firstChanged: DayKey? = nil, newest: [SisterScore] = [],
                fitness: FitnessState? = nil, problem: ExchangeScan.Problem? = nil) {
        self.writtenAt = writtenAt
        self.changedKinds = changedKinds
        self.firstChanged = firstChanged
        self.newest = newest
        self.fitness = fitness
        self.problem = problem
    }
}

public extension DayCalculator {
    /// Reads the score file of an app when it has changed. Nothing is calculated yet, but it is noted what has to be.
    /// - Parameter group: the shared folder of the Binisoft apps.
    func readSister(_ app: SiblingApp, in group: URL) async throws -> SisterLook {
        var book = await sisterBook(app), look = SisterLook()
        let before = book
        func report(_ reason: String) { look.problem = .init(app: app.rawValue, file: SisterScoreFile.name(app), reason: reason) }
        switch SisterScoreFile.read(app, in: group, known: book.fileDate) {
        case .unchanged: break
        case .unreadable(let reason): report(reason)
        case .gone:
            look.changedKinds = Set(book.scores.map(\.kind))
            look.firstChanged = book.scores.first?.day
            book = SisterScoreBook()
        case .delivery(let delivery, let changedAt):
            (look.changedKinds, look.firstChanged) = book.take(delivery, changedAt: changedAt)
            if delivery.skipped > 0 {
                report(delivery.skipped == 1 ? tr("One entry couldn't be read", "Ein Eintrag war nicht lesbar")
                    : tr("\(delivery.skipped) entries couldn't be read", "\(delivery.skipped) Einträge waren nicht lesbar"))
            }
        }
        look.writtenAt = book.writtenAt
        look.newest = SisterScoreKind.allCases.compactMap { kind in book.scores.last { $0.kind == kind } }
        look.fitness = book.fitness
        look.isNewSource = before.scores.isEmpty && !book.scores.isEmpty
        guard book != before else { return look }
        // Only Nina's days are part of the daily scores. First what is to be done: Hera can be closed between the two.
        if look.changedKinds.contains(.nutrition), let from = look.firstChanged { try await postpone(from: from) }
        try await store.cache(book == SisterScoreBook() ? nil : try JSONEncoder().encode(book), for: SisterScoreBook.key(app))
        return look
    }

    internal func sisterBook(_ app: SiblingApp) async -> SisterScoreBook {
        guard let data = try? await store.cached(SisterScoreBook.key(app)) else { return SisterScoreBook() }
        return (try? JSONDecoder().decode(SisterScoreBook.self, from: data)) ?? SisterScoreBook()
    }
}

extension NutritionDay {
    /// Nina knows the meals, so her number of the day counts, with her parts as the reasons. The nutrients and targets stay Hera's.
    mutating func take(_ hers: SisterScore) {
        let own = Dictionary(score.drivers.map { ($0.id, $0.value) }) { first, _ in first }, all = hers.parts.reduce(0) { $0 + $1.weight }
        let drivers = hers.parts.map { part in
            let known = NutritionPart(rawValue: part.id), weight = all > 0 ? part.weight / all : 0
            return ScoreDriver(id: part.id, metric: known?.metric, value: own[part.id] ?? known?.metric.flatMap { intake[$0] }, effect: -(100 - part.value) * weight, weight: weight)
        }
        score = ScoreResult(kind: .nutrition, value: hers.value, state: hers.isRunning ? .provisional : .ready, drivers: drivers, confidence: hers.confidence,
                            engine: "nina.\(hers.scoreVersion)")
        log = hers.isRunning ? .soFar : .complete
        coverage = 100
        alcoholPoints = 0
        neededCalories = nil
    }
}
