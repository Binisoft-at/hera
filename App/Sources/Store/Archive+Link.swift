import Foundation
import SwiftData
import HeraCore

/// Rows as they travel to the Mac. The Mac never calculates; it shows an exact copy of what the iPhone has.
extension Archive {
    struct Batch: Sendable {
        var rows: [LinkRow]
        /// Everything changed up to here is in `rows` or was sent before.
        var through: Date?
        var hasMore: Bool
    }

    /// Minute-by-minute days are large and only needed for the charts of recent days.
    private static let rawDays = 60

    /// Rows changed after `since`, oldest change first.
    func copies(since: Date?, limit: Int) throws -> Batch {
        let after = since ?? .distantPast, oldestRaw = (DayKey(Date()) - Self.rawDays).text
        var rows: [LinkRow] = []
        func sorted<Model: PersistentModel>(_ predicate: Predicate<Model>, _ key: KeyPath<Model, Date> & Sendable) throws -> [Model] {
            var descriptor = FetchDescriptor<Model>(predicate: predicate, sortBy: [SortDescriptor(key)])
            descriptor.fetchLimit = limit + 1
            return try modelContext.fetch(descriptor)
        }
        for row in try sorted(#Predicate<DayRow> { $0.updatedAt > after }, \.updatedAt) {
            rows.append(LinkRow(table: "day", key: row.day, changedAt: row.updatedAt, payload: row.payload, fields: ["engines": row.engines]))
        }
        for row in try sorted(#Predicate<HealthDayRow> { $0.readAt > after && $0.day >= oldestRaw }, \.readAt) {
            rows.append(LinkRow(table: "health", key: row.day, changedAt: row.readAt, payload: row.payload))
        }
        for row in try sorted(#Predicate<SeriesRow> { $0.updatedAt > after }, \.updatedAt) {
            rows.append(LinkRow(table: "series", key: row.metric, changedAt: row.updatedAt, payload: row.payload))
        }
        for row in try sorted(#Predicate<BioAgeRow> { $0.updatedAt > after }, \.updatedAt) {
            rows.append(LinkRow(table: "bioage", key: row.week, changedAt: row.updatedAt, payload: row.payload))
        }
        for row in try sorted(#Predicate<LabReportRow> { $0.modifiedAt > after }, \.modifiedAt) {
            rows.append(LinkRow(table: "lab", key: row.uuid.uuidString, changedAt: row.modifiedAt, payload: row.payload,
                                fields: ["day": row.collectedOn, "lab": row.lab, "deleted": row.deletedAt == nil ? "" : "1"]))
        }
        for row in try sorted(#Predicate<MeasurementRow> { $0.modifiedAt > after }, \.modifiedAt) {
            rows.append(LinkRow(table: "measurement", key: row.uuid.uuidString, changedAt: row.modifiedAt, payload: nil,
                                fields: ["day": row.day, "metric": row.metric, "value": String(row.value), "deleted": row.deletedAt == nil ? "" : "1"]))
        }
        for row in try sorted(#Predicate<ProfileRow> { $0.updatedAt > after }, \.updatedAt) {
            rows.append(LinkRow(table: "person", key: "person", changedAt: row.updatedAt, payload: row.payload))
        }
        // The chat stays on the device it was written on.
        for row in try sorted(#Predicate<CacheRow> { $0.updatedAt > after && !$0.key.starts(with: "local.") }, \.updatedAt) {
            rows.append(LinkRow(table: "cache", key: row.key, changedAt: row.updatedAt, payload: row.payload))
        }
        rows.sort { $0.changedAt < $1.changedAt }
        guard rows.count > limit, let edge = rows.dropFirst(limit - 1).first?.changedAt else {
            return Batch(rows: rows, through: rows.last?.changedAt ?? since, hasMore: false)
        }
        // Rows saved in the same moment belong together, otherwise the next batch would skip some of them.
        let end = rows.lastIndex { $0.changedAt == edge }.map { $0 + 1 } ?? limit
        return Batch(rows: Array(rows[..<end]), through: edge, hasMore: end < rows.count || rows.count > limit)
    }

    func save(copies: [LinkRow]) throws {
        for copy in copies {
            let key = copy.key
            switch copy.table {
            case "day":
                try modelContext.delete(model: DayRow.self, where: #Predicate { $0.day == key })
                guard let day = DayKey(key), let payload = copy.payload else { continue }
                let row = DayRow(day: day, payload: payload, memory: nil, engines: copy.fields["engines"] ?? "")
                row.updatedAt = copy.changedAt
                modelContext.insert(row)
            case "health":
                try modelContext.delete(model: HealthDayRow.self, where: #Predicate { $0.day == key })
                guard let day = DayKey(key), let payload = copy.payload else { continue }
                modelContext.insert(HealthDayRow(day: day, payload: payload, readAt: copy.changedAt))
            case "series":
                try modelContext.delete(model: SeriesRow.self, where: #Predicate { $0.metric == key })
                guard let metric = MetricID(rawValue: key), let payload = copy.payload else { continue }
                modelContext.insert(SeriesRow(metric: metric, payload: payload))
            case "bioage":
                try modelContext.delete(model: BioAgeRow.self, where: #Predicate { $0.week == key })
                guard let week = DayKey(key), let payload = copy.payload else { continue }
                modelContext.insert(BioAgeRow(week: week, payload: payload))
            case "lab":
                guard let id = UUID(uuidString: key) else { continue }
                try modelContext.delete(model: LabReportRow.self, where: #Predicate { $0.uuid == id })
                guard copy.fields["deleted"] != "1", let day = copy.fields["day"].flatMap({ DayKey($0) }), let payload = copy.payload else { continue }
                modelContext.insert(LabReportRow(uuid: id, collectedOn: day, lab: copy.fields["lab"] ?? "", payload: payload))
            case "measurement":
                guard let id = UUID(uuidString: key) else { continue }
                try modelContext.delete(model: MeasurementRow.self, where: #Predicate { $0.uuid == id })
                guard copy.fields["deleted"] != "1", let metric = copy.fields["metric"].flatMap(MetricID.init(rawValue:)),
                      let day = copy.fields["day"].flatMap({ DayKey($0) }), let value = copy.fields["value"].flatMap(Double.init) else { continue }
                let row = MeasurementRow(metric: metric, day: day, value: value)
                row.uuid = id
                row.modifiedAt = copy.changedAt
                modelContext.insert(row)
            case "person":
                try modelContext.delete(model: ProfileRow.self)
                guard let payload = copy.payload else { continue }
                modelContext.insert(ProfileRow(payload: payload))
            case "cache":
                try modelContext.delete(model: CacheRow.self, where: #Predicate { $0.key == key })
                guard let payload = copy.payload else { continue }
                modelContext.insert(CacheRow(key: key, payload: payload))
            default: break
            }
        }
        try modelContext.save()
    }

    /// Before the first transfer, or after the iPhone's data was deleted.
    func eraseCopies() throws {
        try modelContext.delete(model: DayRow.self)
        try modelContext.delete(model: HealthDayRow.self)
        try modelContext.delete(model: SeriesRow.self)
        try modelContext.delete(model: BioAgeRow.self)
        try modelContext.delete(model: LabReportRow.self)
        try modelContext.delete(model: MeasurementRow.self)
        try modelContext.delete(model: ProfileRow.self)
        try modelContext.delete(model: CacheRow.self)
        try modelContext.save()
    }
}
