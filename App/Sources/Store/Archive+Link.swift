import Foundation
import SwiftData
import HeraCore

/// Rows as they travel to the Mac. The Mac never calculates; it shows a copy of what the iPhone has.
extension Archive {
    // "local.": both stay on their own device.
    static let placeKey = "local.link.place", entriesKey = "local.link.entries"

    /// Minute-by-minute days are large and only needed for the charts of recent days.
    private static let rawDays = 60

    /// Rows changed after `since`, oldest change first.
    func copies(since: Date?, limit: Int) throws -> LinkBatch {
        let after = since ?? .distantPast, oldestRaw = (DayKey(Date()) - Self.rawDays).text
        var tables: [LinkBatch.Table] = []
        func add<Model: PersistentModel>(_ predicate: Predicate<Model>, _ key: KeyPath<Model, Date> & Sendable, _ copy: (Model) -> LinkRow) throws {
            var descriptor = FetchDescriptor<Model>(predicate: predicate, sortBy: [SortDescriptor(key)])
            descriptor.fetchLimit = limit + 1
            var found = try modelContext.fetch(descriptor)
            var isCut = found.count > limit
            // Saved in one go: they carry the same moment and can't be told apart by it, so all of them are needed.
            if isCut, let first = found.first, found.last?[keyPath: key] == first[keyPath: key] {
                descriptor.fetchLimit = nil
                found = try modelContext.fetch(descriptor)
                isCut = false
            }
            tables.append(LinkBatch.Table(found.map(copy), isCut: isCut))
        }
        try add(#Predicate<DayRow> { $0.updatedAt > after }, \.updatedAt) { row in
            LinkRow(table: "day", key: row.day, changedAt: row.updatedAt, payload: row.payload, fields: ["engines": row.engines])
        }
        try add(#Predicate<HealthDayRow> { $0.readAt > after && $0.day >= oldestRaw }, \.readAt) { row in
            LinkRow(table: "health", key: row.day, changedAt: row.readAt, payload: row.payload)
        }
        try add(#Predicate<SeriesRow> { $0.updatedAt > after }, \.updatedAt) { row in
            LinkRow(table: "series", key: row.metric, changedAt: row.updatedAt, payload: row.payload)
        }
        try add(#Predicate<BioAgeRow> { $0.updatedAt > after }, \.updatedAt) { row in
            LinkRow(table: "bioage", key: row.week, changedAt: row.updatedAt, payload: row.payload)
        }
        try add(#Predicate<LabReportRow> { $0.modifiedAt > after }, \.modifiedAt) { row in
            LinkRow(table: "lab", key: row.uuid.uuidString, changedAt: row.modifiedAt, payload: row.payload,
                    fields: ["day": row.collectedOn, "lab": row.lab, "deleted": row.deletedAt == nil ? "" : "1"])
        }
        try add(#Predicate<MeasurementRow> { $0.modifiedAt > after }, \.modifiedAt) { row in
            LinkRow(table: "measurement", key: row.uuid.uuidString, changedAt: row.modifiedAt, payload: nil,
                    fields: ["day": row.day, "metric": row.metric, "value": String(row.value), "deleted": row.deletedAt == nil ? "" : "1"])
        }
        try add(#Predicate<StrengthRow> { $0.updatedAt > after }, \.updatedAt) { row in
            LinkRow(table: "strength", key: row.uuid.uuidString, changedAt: row.updatedAt, payload: row.payload, fields: ["day": row.day])
        }
        try add(#Predicate<ProfileRow> { $0.updatedAt > after }, \.updatedAt) { row in
            LinkRow(table: "person", key: "person", changedAt: row.updatedAt, payload: row.payload)
        }
        // Chats stay on the device they were written on.
        try add(#Predicate<CacheRow> { $0.updatedAt > after && !$0.key.starts(with: "local.") }, \.updatedAt) { row in
            LinkRow(table: "cache", key: row.key, changedAt: row.updatedAt, payload: row.payload)
        }
        return LinkBatch(tables, since: since, limit: limit)
    }

    // MARK: Where the link stands

    func linkPlace() throws -> LinkPlace { Packed.unpack(try cached(Self.placeKey)) ?? LinkPlace() }

    /// iPhone: with an epoch, made before the first transfer.
    func openLinkPlace() throws -> LinkPlace {
        let known = try linkPlace()
        var place = known
        _ = place.begin()
        if place != known { try cache(Packed.pack(place), for: Self.placeKey) }
        return place
    }

    /// iPhone: lab reports, values and gym sessions that the person deleted for good.
    func goneEntries() throws -> [String] {
        let present = try modelContext.fetch(FetchDescriptor<LabReportRow>()).map(\.uuid.uuidString)
            + modelContext.fetch(FetchDescriptor<MeasurementRow>()).map(\.uuid.uuidString)
            + modelContext.fetch(FetchDescriptor<StrengthRow>()).map(\.uuid.uuidString)
        let known = Packed.unpack(try cached(Self.entriesKey), as: LinkEntries.self) ?? LinkEntries()
        var entries = known
        let gone = entries.gone(present: present)
        if entries != known { try cache(Packed.pack(entries), for: Self.entriesKey) }
        return gone
    }

    // MARK: Mac

    /// Saves what arrived, and only then how far that is.
    func take(_ rows: LinkMessage.Rows) throws {
        let place = try linkPlace().after(rows)
        if rows.erases { try eraseCopies() }
        try save(copies: rows.rows)
        try cache(Packed.pack(place), for: Self.placeKey)
    }

    private func save(copies: [LinkRow]) throws {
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
                let row = LabReportRow(uuid: id, collectedOn: day, lab: copy.fields["lab"] ?? "", payload: payload)
                row.isCopy = true
                modelContext.insert(row)
            case "measurement":
                guard let id = UUID(uuidString: key) else { continue }
                try modelContext.delete(model: MeasurementRow.self, where: #Predicate { $0.uuid == id })
                guard copy.fields["deleted"] != "1", let metric = copy.fields["metric"].flatMap(MetricID.init(rawValue:)),
                      let day = copy.fields["day"].flatMap({ DayKey($0) }), let value = copy.fields["value"].flatMap(Double.init) else { continue }
                let row = MeasurementRow(metric: metric, day: day, value: value)
                row.uuid = id
                row.isCopy = true
                row.modifiedAt = copy.changedAt
                modelContext.insert(row)
            case "strength":
                guard let id = UUID(uuidString: key) else { continue }
                try modelContext.delete(model: StrengthRow.self, where: #Predicate { $0.uuid == id })
                guard let day = copy.fields["day"].flatMap({ DayKey($0) }), let payload = copy.payload else { continue }
                let row = StrengthRow(uuid: id, day: day, payload: payload)
                row.isCopy = true
                modelContext.insert(row)
            case "person":
                guard let payload = copy.payload else { continue }
                let known = try modelContext.fetch(FetchDescriptor<ProfileRow>()), row = ProfileRow(payload: payload)
                row.isCopy = true
                // The photo doesn't travel, so one that was chosen on this Mac stays.
                row.photo = known.lazy.compactMap(\.photo).first
                for old in known { modelContext.delete(old) }
                modelContext.insert(row)
            case "cache":
                try modelContext.delete(model: CacheRow.self, where: #Predicate { $0.key == key })
                guard let payload = copy.payload else { continue }
                modelContext.insert(CacheRow(key: key, payload: payload))
            default: break
            }
        }
        try modelContext.save()
    }

    /// Removes the copies of what the person deleted for good on the iPhone. Never what the iPhone just doesn't have: after a restore
    /// these are the last copies.
    func removeCopies(of gone: [String]) throws {
        guard !gone.isEmpty else { return }
        let gone = Set(gone)
        for row in try modelContext.fetch(FetchDescriptor<LabReportRow>(predicate: #Predicate { $0.isCopy })) where gone.contains(row.uuid.uuidString) {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(FetchDescriptor<MeasurementRow>(predicate: #Predicate { $0.isCopy })) where gone.contains(row.uuid.uuidString) {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(FetchDescriptor<StrengthRow>(predicate: #Predicate { $0.isCopy })) where gone.contains(row.uuid.uuidString) {
            modelContext.delete(row)
        }
        try modelContext.save()
    }

    /// The person deleted the health data on the iPhone. Lab reports, values and gym sessions stay there, so they stay here too; `removeCopies` takes
    /// those that were deleted with everything else. What only this Mac has stays as well: its own entries, the photo and the chats.
    private func eraseCopies() throws {
        try modelContext.delete(model: DayRow.self)
        try modelContext.delete(model: HealthDayRow.self)
        try modelContext.delete(model: SeriesRow.self)
        try modelContext.delete(model: BioAgeRow.self)
        for copy in try modelContext.fetch(FetchDescriptor<ProfileRow>(predicate: #Predicate { $0.isCopy })) {
            if let photo = copy.photo {
                let own = ProfileRow(payload: Data())
                own.photo = photo
                modelContext.insert(own)
            }
            modelContext.delete(copy)
        }
        try modelContext.delete(model: CacheRow.self, where: #Predicate { !$0.key.starts(with: "local.") })
        try modelContext.save()
    }
}

extension ModelContext {
    /// The person deletes the data of this archive: the next transfer starts over, and a Mac deletes its copies.
    func endLink() throws {
        let key = Archive.placeKey
        guard let row = try fetch(FetchDescriptor<CacheRow>(predicate: #Predicate { $0.key == key })).first,
              var place = Packed.unpack(row.payload, as: LinkPlace.self) else { return }
        place.end()
        row.payload = Packed.pack(place)
    }
}
