import Foundation
import SwiftData
import HeraCore

/// Packs values for the store: JSON, compressed. A day minute by minute shrinks from about 25 KB to a few KB.
enum Packed {
    static func pack<Value: Encodable>(_ value: Value) -> Data? {
        let encoder = JSONEncoder()
        // Equal values mostly give equal bytes then, also after the next launch.
        encoder.outputFormatting = .sortedKeys
        guard let json = try? encoder.encode(value) else { return nil }
        return (try? (json as NSData).compressed(using: .lzfse)) as Data? ?? json
    }

    static func unpack<Value: Decodable>(_ data: Data?, as type: Value.Type = Value.self) -> Value? {
        guard let data else { return nil }
        let json = ((try? (data as NSData).decompressed(using: .lzfse)) as Data?) ?? data
        return try? JSONDecoder().decode(type, from: json)
    }
}

/// Reads and writes the device-only store away from the main thread.
@ModelActor
actor Archive: DayStore {
    /// SwiftData lets a model actor work where it was created. Made on the main thread, every calculation would hold up the screen.
    static func inBackground(_ container: ModelContainer) -> Archive {
        let isMade = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var archive: Archive!
        Thread.detachNewThread {
            archive = Archive(modelContainer: container)
            isMade.signal()
        }
        isMade.wait()
        return archive
    }

    /// For the log of debug builds: whether that has worked.
    var isInBackground: Bool { !Thread.isMainThread }

    // MARK: Days from Apple Health

    /// Replaces what is stored for these days.
    func store(_ days: [HealthDay]) throws {
        guard let first = days.map(\.day).min(), let last = days.map(\.day).max() else { return }
        let from = first.text, to = last.text
        let known = try modelContext.fetch(FetchDescriptor<HealthDayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to }))
        var rows = Dictionary(known.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        // The moment of saving. Reading takes a while, and a transfer to the Mac that ends in between would skip an earlier date.
        let readAt = Date()
        for day in days {
            guard let payload = Packed.pack(day) else { continue }
            if let row = rows[day.day.text] {
                row.payload = payload
                row.readAt = readAt
            } else {
                let row = HealthDayRow(day: day.day, payload: payload, readAt: readAt)
                modelContext.insert(row)
                rows[day.day.text] = row
            }
        }
        try modelContext.save()
    }

    func healthDays(from first: DayKey, to last: DayKey) throws -> [HealthDay] {
        let from = first.text, to = last.text
        let rows = try modelContext.fetch(FetchDescriptor<HealthDayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to },
                                                                        sortBy: [SortDescriptor(\.day)]))
        return rows.compactMap { Packed.unpack($0.payload, as: HealthDay.self) }
    }

    /// First and last stored day.
    func healthSpan() throws -> ClosedRange<DayKey>? {
        var oldest = FetchDescriptor<HealthDayRow>(sortBy: [SortDescriptor(\.day)])
        oldest.fetchLimit = 1
        var newest = FetchDescriptor<HealthDayRow>(sortBy: [SortDescriptor(\.day, order: .reverse)])
        newest.fetchLimit = 1
        guard let first = try modelContext.fetch(oldest).first.flatMap({ DayKey($0.day) }),
              let last = try modelContext.fetch(newest).first.flatMap({ DayKey($0.day) }), first <= last else { return nil }
        return first...last
    }

    // MARK: Results

    func store(_ results: [DayResult], engines: String) throws {
        guard let first = results.map(\.record.day).min(), let last = results.map(\.record.day).max() else { return }
        let from = first.text, to = last.text
        let known = try modelContext.fetch(FetchDescriptor<DayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to }))
        var rows = Dictionary(known.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        for result in results {
            guard let payload = Packed.pack(result.record) else { continue }
            let memory = Packed.pack(result.memory)
            if let row = rows[result.record.day.text] {
                row.payload = payload
                row.memory = memory
                row.engines = engines
                row.updatedAt = Date()
            } else {
                let row = DayRow(day: result.record.day, payload: payload, memory: memory, engines: engines)
                modelContext.insert(row)
                rows[result.record.day.text] = row
            }
        }
        try modelContext.save()
    }

    private func rows(from first: DayKey, to last: DayKey) throws -> [DayRow] {
        let from = first.text, to = last.text
        return try modelContext.fetch(FetchDescriptor<DayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to }, sortBy: [SortDescriptor(\.day)]))
    }

    func records(from first: DayKey, to last: DayKey) throws -> [DayRecord] {
        try rows(from: first, to: last).compactMap { Packed.unpack($0.payload) }
    }

    func memories(from first: DayKey, to last: DayKey) throws -> [DayMemory] {
        try rows(from: first, to: last).compactMap { Packed.unpack($0.memory) }
    }

    /// Versions of the engines behind the stored results.
    func storedEngines() throws -> Set<String> {
        var descriptor = FetchDescriptor<DayRow>()
        descriptor.propertiesToFetch = [\.engines]
        return Set(try modelContext.fetch(descriptor).map(\.engines))
    }

    // MARK: Biological Age

    func bioAge() throws -> [BioAgeResult] {
        try modelContext.fetch(FetchDescriptor<BioAgeRow>(sortBy: [SortDescriptor(\.week)])).compactMap { Packed.unpack($0.payload) }
    }

    func store(bioAge results: [BioAgeResult]) throws {
        var rows = Dictionary(try modelContext.fetch(FetchDescriptor<BioAgeRow>()).map { ($0.week, $0) }, uniquingKeysWith: { first, _ in first })
        for result in results {
            guard let payload = Packed.pack(result) else { continue }
            if let row = rows.removeValue(forKey: result.week.text) {
                // The same value keeps its date: the Mac then doesn't fetch it again.
                if !isSame(row.payload, payload, result) {
                    row.payload = payload
                    row.updatedAt = Date()
                }
            } else {
                modelContext.insert(BioAgeRow(week: result.week, payload: payload))
            }
        }
        // A week without a result any more stays as an empty row, because the Mac only hears of rows that have changed.
        for row in rows.values where row.payload != nil {
            row.payload = nil
            row.updatedAt = Date()
        }
        try modelContext.save()
    }

    // MARK: Small calculated things

    func cached(_ key: String) throws -> Data? {
        try modelContext.fetch(FetchDescriptor<CacheRow>(predicate: #Predicate { $0.key == key })).first?.payload
    }

    func cache(_ data: Data?, for key: String) throws {
        let row = try modelContext.fetch(FetchDescriptor<CacheRow>(predicate: #Predicate { $0.key == key })).first
        if let data {
            if let row { row.payload = data; row.updatedAt = Date() } else { modelContext.insert(CacheRow(key: key, payload: data)) }
        } else if let row {
            modelContext.delete(row)
        }
        try modelContext.save()
    }

    // MARK: History per metric

    func allSeries() throws -> [MetricID: MetricSeries] {
        var all: [MetricID: MetricSeries] = [:]
        for row in try modelContext.fetch(FetchDescriptor<SeriesRow>()) {
            guard let metric = MetricID(rawValue: row.metric), let series: MetricSeries = Packed.unpack(row.payload), !series.isEmpty else { continue }
            all[metric] = series
        }
        return all
    }

    func store(series: [MetricID: MetricSeries]) throws {
        var rows = Dictionary(try modelContext.fetch(FetchDescriptor<SeriesRow>()).map { ($0.metric, $0) }, uniquingKeysWith: { first, _ in first })
        // One without values any more stays as an empty row, because the Mac only hears of rows that have changed.
        let gone = rows.keys.compactMap { MetricID(rawValue: $0) }.filter { series[$0] == nil }.map { ($0, MetricSeries()) }
        for (metric, value) in Array(series) + gone {
            guard let payload = Packed.pack(value) else { continue }
            if let row = rows[metric.rawValue] {
                // Most of them only change once a day, but a run comes with every visit.
                guard !isSame(row.payload, payload, value) else { continue }
                row.payload = payload
                row.updatedAt = Date()
            } else {
                let row = SeriesRow(metric: metric, payload: payload)
                modelContext.insert(row)
                rows[metric.rawValue] = row
            }
        }
        try modelContext.save()
    }

    /// The bytes of equal values can still differ, because lists by metric have no fixed order.
    private func isSame<Value: Codable & Equatable>(_ stored: Data?, _ new: Data, _ value: Value) -> Bool {
        stored == new || Packed.unpack(stored) == value
    }

    // MARK: Facts from the other apps

    /// Keeps the newer file per app and day.
    func store(files: [ExchangeDayFile]) throws {
        for file in files {
            let source = file.source.lowercased(), day = file.day
            let made = file.generatedDate ?? .distantPast
            guard let payload = Packed.pack(file) else { continue }
            if let row = try modelContext.fetch(FetchDescriptor<FactRow>(predicate: #Predicate { $0.source == source && $0.day == day })).first {
                guard made >= row.generatedAt else { continue }
                row.payload = payload
                row.generatedAt = made
            } else {
                modelContext.insert(FactRow(source: source, day: day, generatedAt: made, payload: payload))
            }
        }
        try modelContext.save()
    }

    func files(from first: DayKey, to last: DayKey) throws -> [ExchangeDayFile] {
        let from = first.text, to = last.text
        return try modelContext.fetch(FetchDescriptor<FactRow>(predicate: #Predicate { $0.day >= from && $0.day <= to }))
            .compactMap { Packed.unpack($0.payload, as: ExchangeDayFile.self) }
    }

    /// False on a restored iPhone and after everything was deleted. Then the files have to be read once more.
    func hasFiles() throws -> Bool { try modelContext.fetchCount(FetchDescriptor<FactRow>()) > 0 }

    func fileDays() throws -> [FileDay] {
        try modelContext.fetch(FetchDescriptor<FactRow>()).map { FileDay(source: $0.source, day: $0.day) }
    }

    func eraseAppFiles() throws {
        try modelContext.delete(model: FactRow.self)
        try modelContext.save()
    }

    // MARK: Everything

    static let chatKey = "local.chat"

    /// Settings → "Delete health data". Apple Health itself isn't touched, and the chat isn't health data. What the link remembers stays
    /// too, otherwise a Mac wouldn't hear that something was deleted.
    func eraseHealthData() throws {
        try modelContext.delete(model: HealthDayRow.self)
        try modelContext.delete(model: DayRow.self)
        try modelContext.delete(model: SeriesRow.self)
        try modelContext.delete(model: BioAgeRow.self)
        // The values that went to other people and came from them.
        try modelContext.delete(model: CircleRow.self)
        let chat = Self.chatKey, place = Self.placeKey, entries = Self.entriesKey
        try modelContext.delete(model: CacheRow.self, where: #Predicate { $0.key != chat && $0.key != place && $0.key != entries })
        try modelContext.endLink()
        try modelContext.save()
    }
}
