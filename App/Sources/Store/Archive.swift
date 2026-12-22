import Foundation
import SwiftData
import HeraCore

/// Packs values for the store: JSON, compressed. A day minute by minute shrinks from about 25 KB to a few KB.
enum Packed {
    static func pack<Value: Encodable>(_ value: Value) -> Data? {
        guard let json = try? JSONEncoder().encode(value) else { return nil }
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
actor Archive {
    // MARK: Days from Apple Health

    /// Replaces what is stored for these days.
    func store(_ days: [HealthDay]) throws {
        guard let first = days.map(\.day).min(), let last = days.map(\.day).max() else { return }
        let from = first.text, to = last.text
        let known = try modelContext.fetch(FetchDescriptor<HealthDayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to }))
        var rows = Dictionary(known.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        for day in days {
            guard let payload = Packed.pack(day) else { continue }
            let readAt = day.readAt ?? Date()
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

    func store<Result: Encodable>(results: [(day: DayKey, value: Result)], engines: String) throws {
        guard let first = results.map(\.day).min(), let last = results.map(\.day).max() else { return }
        let from = first.text, to = last.text
        let known = try modelContext.fetch(FetchDescriptor<DayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to }))
        var rows = Dictionary(known.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        for result in results {
            guard let payload = Packed.pack(result.value) else { continue }
            if let row = rows[result.day.text] {
                row.payload = payload
                row.engines = engines
                row.updatedAt = Date()
            } else {
                let row = DayRow(day: result.day, payload: payload, engines: engines)
                modelContext.insert(row)
                rows[result.day.text] = row
            }
        }
        try modelContext.save()
    }

    func results<Result: Decodable & Sendable>(from first: DayKey, to last: DayKey, as type: Result.Type = Result.self) throws -> [Result] {
        let from = first.text, to = last.text
        let rows = try modelContext.fetch(FetchDescriptor<DayRow>(predicate: #Predicate { $0.day >= from && $0.day <= to },
                                                                  sortBy: [SortDescriptor(\.day)]))
        return rows.compactMap { Packed.unpack($0.payload, as: type) }
    }

    /// Versions of the engines behind the stored results.
    func storedEngines() throws -> Set<String> {
        Set(try modelContext.fetch(FetchDescriptor<DayRow>()).map(\.engines))
    }

    // MARK: History per metric

    func allSeries() throws -> [MetricID: MetricSeries] {
        var all: [MetricID: MetricSeries] = [:]
        for row in try modelContext.fetch(FetchDescriptor<SeriesRow>()) {
            guard let metric = MetricID(rawValue: row.metric), let series: MetricSeries = Packed.unpack(row.payload) else { continue }
            all[metric] = series
        }
        return all
    }

    func store(series: [MetricID: MetricSeries]) throws {
        var rows = Dictionary(try modelContext.fetch(FetchDescriptor<SeriesRow>()).map { ($0.metric, $0) }, uniquingKeysWith: { first, _ in first })
        for (metric, value) in series {
            guard let payload = Packed.pack(value) else { continue }
            if let row = rows[metric.rawValue] {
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

    /// App → first day with a file and number of days, for the "Your apps" page.
    func fileOverview() throws -> [String: (first: String, last: String, days: Int)] {
        var overview: [String: (first: String, last: String, days: Int)] = [:]
        for row in try modelContext.fetch(FetchDescriptor<FactRow>()) {
            let known = overview[row.source]
            overview[row.source] = (min(known?.first ?? row.day, row.day), max(known?.last ?? row.day, row.day), (known?.days ?? 0) + 1)
        }
        return overview
    }

    // MARK: Everything

    /// Settings → "Delete everything Hera calculated". Apple Health itself isn't touched.
    func eraseHealthData() throws {
        try modelContext.delete(model: HealthDayRow.self)
        try modelContext.delete(model: DayRow.self)
        try modelContext.delete(model: SeriesRow.self)
        try modelContext.delete(model: BioAgeRow.self)
        try modelContext.save()
    }
}
