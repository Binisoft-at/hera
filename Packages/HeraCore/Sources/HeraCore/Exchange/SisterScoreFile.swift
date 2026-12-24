import Foundation
import HeraBase

public struct SisterScorePart: Codable, Hashable, Sendable {
    public var id: String
    public var value: Double
    public var weight: Double
    public var title: LocalText

    public init(id: String, value: Double, weight: Double, title: LocalText) {
        self.id = id
        self.value = value
        self.weight = weight
        self.title = title
    }
}

public struct SisterTip: Codable, Hashable, Sendable {
    public var text: LocalText
    public var url: URL?

    public init(text: LocalText, url: URL? = nil) {
        self.text = text
        self.url = url
    }
}

/// One finished score of Maria, George or Nina for one day.
public struct SisterScore: Codable, Hashable, Sendable {
    public var kind: SisterScoreKind
    public var day: DayKey
    /// 0…100.
    public var value: Double
    public var confidence: Confidence
    public var isRunning: Bool
    public var parts: [SisterScorePart]
    public var tip: SisterTip?
    public var scoreVersion: Int

    public init(kind: SisterScoreKind, day: DayKey, value: Double, confidence: Confidence = .low, isRunning: Bool = false, parts: [SisterScorePart] = [],
                tip: SisterTip? = nil, scoreVersion: Int = 1) {
        self.kind = kind
        self.day = day
        self.value = value
        self.confidence = confidence
        self.isRunning = isRunning
        self.parts = parts
        self.tip = tip
        self.scoreVersion = scoreVersion
    }

    /// Only the newest day has a tip, so without it a new day would look like a change of the day before.
    func says(_ other: SisterScore) -> Bool {
        var a = self, b = other
        (a.tip, b.tip) = (nil, nil)
        return a == b
    }
}

/// George's Fitness Score as he shows it. Next to the Health Score it is always this number, never one made of it.
public struct FitnessState: Codable, Equatable, Sendable {
    public var day: DayKey
    public var score: Int
    /// Points since his first four weeks with a score.
    public var change: Int?

    public init(day: DayKey, score: Int, change: Int? = nil) {
        self.day = day
        self.score = score
        self.change = change
    }

    public var band: String {
        switch HeraFitnessBand(score: score) {
        case .excellent: tr("Excellent", "Ausgezeichnet")
        case .strong: tr("Strong", "Stark")
        case .solid: tr("Solid", "Solide")
        case .building: tr("Building", "Im Aufbau")
        case .gettingStarted: tr("Getting started", "Am Anfang")
        }
    }

    /// "+4 since you started". nil without a change.
    public var changeText: String? {
        guard let change, change != 0 else { return nil }
        let points = HeraFormat.signed(Double(change))
        return tr("\(points) since you started", "\(points) seit deinem Start")
    }
}

/// What one file of Maria, George or Nina brings.
public struct SisterDelivery: Equatable, Sendable {
    public var writtenAt: Date
    /// Days before this one are too old for the file. That they are missing says nothing.
    public var firstDay: DayKey
    /// Oldest first.
    public var scores: [SisterScore]
    /// George's own number of the newest day.
    public var fitness: FitnessState?
    /// Broken entries that were left out.
    public var skipped: Int

    public init(writtenAt: Date, firstDay: DayKey, scores: [SisterScore], fitness: FitnessState? = nil, skipped: Int = 0) {
        self.writtenAt = writtenAt
        self.firstDay = firstDay
        self.scores = scores
        self.fitness = fitness
        self.skipped = skipped
    }
}

/// The scores Maria and Nina write to `<group>/<App>/hera/score.json` and George to his `fitness.json`. Hera only reads them. They can be
/// made of Apple Health, so neither the files nor anything taken from them ever leaves the device.
public enum SisterScoreFile {
    public enum Reading: Equatable, Sendable {
        /// The file from the last look, or no shared folder at all.
        case unchanged
        /// The app doesn't deliver, or no longer.
        case gone
        case delivery(SisterDelivery, changedAt: Date)
        /// Why it can't be used, for people. Everything stays as it is.
        case unreadable(String)
    }

    public static let supportedApps: [SiblingApp] = [.maria, .george, .nina]
    public static let version = 1, keepDays = 62
    static let maxSize = 256 * 1024
    /// Longer tips are cut at a word.
    static let tipLength = 140

    /// The first day a file can speak about.
    static func firstDay(_ writtenAt: Date) -> DayKey { DayKey(writtenAt) - (keepDays - 1) }

    public static func name(_ app: SiblingApp) -> String { app == .george ? HeraFitness.fileName : "score.json" }

    public static func url(for app: SiblingApp, in group: URL) -> URL {
        group.appendingPathComponent(app.name, isDirectory: true).appendingPathComponent("hera", isDirectory: true).appendingPathComponent(name(app))
    }

    /// Posted by the app after it wrote or removed the file.
    public static func changedNotification(_ app: SiblingApp) -> String { "at.binisoft.\(app.rawValue).hera.changed" }

    /// - Parameters:
    ///   - group: the shared folder of the Binisoft apps.
    ///   - known: `changedAt` of the last file that was read.
    public static func read(_ app: SiblingApp, in group: URL, known: Date? = nil, now: Date = Date()) -> Reading {
        let files = FileManager.default, url = url(for: app, in: group)
        guard files.fileExists(atPath: group.path) else { return .unchanged }
        guard files.fileExists(atPath: url.path) else { return .gone }
        guard let values = try? files.attributesOfItem(atPath: url.path), let changedAt = values[.modificationDate] as? Date else { return .unchanged }
        guard changedAt != known else { return .unchanged }
        guard (values[.size] as? NSNumber)?.intValue ?? 0 <= maxSize else { return .unreadable(tr("The file is too large", "Die Datei ist zu groß")) }
        guard let data = try? Data(contentsOf: url) else {
            return .unreadable(tr("The file couldn't be opened", "Die Datei ließ sich nicht öffnen"))
        }
        // A day further ahead than any time zone can be is a mistake.
        let latest = DayKey(now) + 1
        return app == .george ? readFitness(data, changedAt: changedAt, latest: latest) : read(data, from: app, changedAt: changedAt, latest: latest)
    }

    // MARK: score.json

    static func read(_ data: Data, from app: SiblingApp, changedAt: Date, latest: DayKey) -> Reading {
        guard data.contains(where: { !" \n\r\t".utf8.contains($0) }) else { return .unreadable(ExchangeReadError.empty.explanation) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unreadable(ExchangeReadError.notJSON.explanation) }
        if let version = number(json["v"]), version > Double(Self.version) { return .unreadable(isNewer(app)) }
        guard let source = json["source"] as? String else { return .unreadable(ExchangeReadError.missingField("source").explanation) }
        guard source.lowercased() == app.rawValue else { return .unreadable(isForeign(app)) }
        guard let given = json["scores"] else { return .unreadable(ExchangeReadError.missingField("scores").explanation) }
        guard let list = given as? [Any] else { return .unreadable(ExchangeReadError.wrongType("scores").explanation) }

        let writtenAt = (json["writtenAt"] as? String).flatMap(date) ?? changedAt
        let formula = number(json["scoreVersion"]).flatMap { Int(exactly: $0) } ?? 1
        var scores: [SisterScoreKind: [DayKey: SisterScore]] = [:], skipped = 0
        for item in list {
            guard let entry = item as? [String: Any], let name = entry["kind"] as? String else { skipped += 1; continue }
            // A kind Hera doesn't know yet, or one that belongs to another app, is no mistake of the day.
            guard let kind = SisterScoreKind(rawValue: name), kind.app == app else { continue }
            guard let score = score(kind, entry, formula: formula, latest: latest) else { skipped += 1; continue }
            scores[kind, default: [:]][score.day] = score
        }
        let sorted = scores.values.flatMap(\.values).sorted { ($0.day, $0.kind.rawValue) < ($1.day, $1.kind.rawValue) }
        return .delivery(SisterDelivery(writtenAt: writtenAt, firstDay: firstDay(writtenAt), scores: sorted, skipped: skipped), changedAt: changedAt)
    }

    /// nil for an entry that can't be true.
    private static func score(_ kind: SisterScoreKind, _ entry: [String: Any], formula: Int, latest: DayKey) -> SisterScore? {
        guard let day = (entry["day"] as? String).flatMap({ DayKey($0) }), day <= latest, let value = points(entry["value"]) else { return nil }
        let parts = (entry["parts"] as? [Any] ?? []).compactMap { item -> SisterScorePart? in
            guard let part = item as? [String: Any], let id = part["id"] as? String, let value = points(part["value"]),
                  let weight = number(part["weight"]), weight >= 0 else { return nil }
            let en = clean(part["en"], 40), de = clean(part["de"], 40)
            return SisterScorePart(id: id, value: value, weight: weight, title: LocalText(en ?? de ?? id, de ?? en ?? id))
        }
        return SisterScore(kind: kind, day: day, value: value, confidence: (entry["confidence"] as? String).flatMap(Confidence.init) ?? .low,
                           isRunning: entry["isRunning"] as? Bool ?? false, parts: parts, tip: (entry["tip"] as? [String: Any]).flatMap { tip($0, from: kind.app) },
                           scoreVersion: formula)
    }

    private static func tip(_ tip: [String: Any], from app: SiblingApp) -> SisterTip? {
        let en = clean(tip["en"], tipLength), de = clean(tip["de"], tipLength)
        guard let first = en ?? de else { return nil }
        // Only into the app it comes from.
        let url = (tip["url"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme?.lowercased() == app.rawValue ? $0 : nil }
        return SisterTip(text: LocalText(first, de ?? first), url: url)
    }

    /// One line of text, cut at a word.
    static func clean(_ value: Any?, _ length: Int) -> String? {
        guard let text = value as? String else { return nil }
        let words = text.split { $0.isWhitespace || $0.isNewline }, line = words.joined(separator: " ")
        guard line.count > length else { return line.isEmpty ? nil : line }
        var short = ""
        for word in words {
            guard short.count + word.count + 1 < length else { break }
            short += short.isEmpty ? String(word) : " " + word
        }
        return (short.isEmpty ? String(line.prefix(length - 1)) : short) + "…"
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = (value as? NSNumber)?.doubleValue, number.isFinite else { return nil }
        return number
    }

    private static func points(_ value: Any?) -> Double? { number(value).flatMap { (0...100).contains($0) ? $0 : nil } }

    private static func date(_ text: String) -> Date? { HeraFitnessField.date(text) }

    static func isNewer(_ app: SiblingApp) -> String { tr("\(app.name) is newer, please update Hera", "\(app.name) ist neuer, bitte aktualisiere Hera") }
    static func isForeign(_ app: SiblingApp) -> String { tr("The file isn't from \(app.name)", "Die Datei ist nicht von \(app.name)") }

    // MARK: George's fitness.json

    static func readFitness(_ data: Data, changedAt: Date, latest: DayKey) -> Reading {
        switch HeraFitnessReader.read(data) {
        case .failure(let error): return .unreadable(error.explanation)
        case .success(let read):
            let file = read.file, writtenAt = file.generatedDate ?? changedAt
            let zone = TimeZone(identifier: file.timeZone) ?? .current
            let formula = Int(file.scoreVersion.reversed().prefix { $0.isNumber }.reversed().map(String.init).joined()) ?? 1
            let days = file.days.compactMap { day -> SisterScore? in
                guard let key = DayKey(day.day), key <= latest else { return nil }
                return SisterScore(kind: .fitness, day: key, value: Double(day.score), confidence: day.coverage >= 80 ? .high : day.coverage >= 60 ? .medium : .low,
                                   parts: HeraFitnessParts.trained(day.parts, goal: file.goal), scoreVersion: formula)
            }
            let newest = file.current.flatMap { now in DayKey(now.day).map { FitnessState(day: $0, score: now.score, change: now.change) } }
                ?? days.last.map { FitnessState(day: $0.day, score: Int($0.value)) }
            return .delivery(SisterDelivery(writtenAt: writtenAt, firstDay: DayKey(writtenAt, timeZone: zone) - HeraFitness.keepDays, scores: days,
                                            fitness: newest.flatMap { $0.day <= latest ? $0 : nil }, skipped: read.skipped.count + file.days.count - days.count),
                             changedAt: changedAt)
        }
    }
}

/// The parts of George's score that Hera counts: what somebody does and can do. His sleep, recovery and body values come from Hera or
/// from the same place, so they would count twice and travel in a circle.
enum HeraFitnessParts {
    static let counted = ["cardio", "strength", "consistency"]

    /// Percent of George's own score, by training goal.
    private static let weights: [String: [Double]] = ["strength": [15, 40, 20], "muscle": [15, 30, 25], "fitness": [30, 20, 20], "endurance": [20, 30, 25]]

    static func trained(_ parts: HeraFitnessFile.Parts, goal: String) -> [SisterScorePart] {
        let shares = weights[goal] ?? weights["fitness"] ?? [], values = [parts.cardio, parts.strength, parts.consistency]
        return zip(counted, zip(values, shares)).compactMap { id, known in
            known.0.map { SisterScorePart(id: id, value: Double($0), weight: known.1, title: title(id)) }
        }
    }

    private static func title(_ id: String) -> LocalText {
        switch id {
        case "cardio": LocalText("Endurance", "Ausdauer")
        case "strength": LocalText("Strength", "Kraft")
        default: LocalText("Regularity", "Regelmäßigkeit")
        }
    }
}

extension HeraFitnessReadError {
    /// `reason` in the shared file is German; this one follows Hera's language.
    var explanation: String {
        switch self {
        case .empty: ExchangeReadError.empty.explanation
        case .newerVersion: SisterScoreFile.isNewer(.george)
        case .missingField(let name): ExchangeReadError.missingField(name).explanation
        case .wrongType(let name): ExchangeReadError.wrongType(name).explanation
        case .wrongSource: SisterScoreFile.isForeign(.george)
        case .notJSON, .notAnObject, .elementNotAnObject, .unsupportedVersion: ExchangeReadError.notJSON.explanation
        }
    }
}
