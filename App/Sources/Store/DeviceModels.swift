import Foundation
import SwiftData
import BinisoftKit
import HeraCore

// Everything that comes from Apple Health or a doctor, and everything calculated from it.
// These models live in a second store without iCloud (`ModelStore` → deviceOnlyModels) that is also kept out of device
// backups. A Mac gets them only by a direct, encrypted transfer from the iPhone (Hera Link).

/// What Hera read from Apple Health for one day, as JSON. Kept so that scores can be recalculated without reading again.
@Model
final class HealthDayRow {
    var day: String = ""
    @Attribute(.externalStorage) var payload: Data?
    var readAt: Date = Date()

    init(day: DayKey, payload: Data, readAt: Date) {
        self.day = day.text
        self.payload = payload
        self.readAt = readAt
    }
}

/// All results of one day, as JSON.
@Model
final class DayRow {
    var day: String = ""
    @Attribute(.externalStorage) var payload: Data?
    /// Versions of the engines that made it, so an update never changes history silently.
    var engines: String = ""
    var updatedAt: Date = Date()

    init(day: DayKey, payload: Data, engines: String) {
        self.day = day.text
        self.payload = payload
        self.engines = engines
    }
}

/// The history of one metric (`MetricSeries`).
@Model
final class SeriesRow {
    var metric: String = ""
    @Attribute(.externalStorage) var payload: Data?
    var updatedAt: Date = Date()

    init(metric: MetricID, payload: Data) {
        self.metric = metric.rawValue
        self.payload = payload
    }
}

/// A confirmed lab report.
@Model
final class LabReportRow: SoftDeletable {
    var uuid: UUID = UUID()
    var collectedOn: String = ""
    var lab: String = ""
    @Attribute(.externalStorage) var payload: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(uuid: UUID, collectedOn: DayKey, lab: String, payload: Data) {
        self.uuid = uuid
        self.collectedOn = collectedOn.text
        self.lab = lab
        self.payload = payload
    }
}

/// A value the person typed in or imported, for example a waist measurement.
@Model
final class MeasurementRow: SoftDeletable {
    var uuid: UUID = UUID()
    var metric: String = ""
    var day: String = ""
    var value: Double = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?

    init(metric: MetricID, day: DayKey, value: Double) {
        self.metric = metric.rawValue
        self.day = day.text
        self.value = value
    }
}

/// Biological Age of one week.
@Model
final class BioAgeRow {
    var week: String = ""
    var payload: Data?

    init(week: DayKey, payload: Data) {
        self.week = week.text
        self.payload = payload
    }
}

/// The person: birthday, body, answers to the first questions. One row.
@Model
final class ProfileRow {
    var payload: Data?
    var updatedAt: Date = Date()

    init(payload: Data) { self.payload = payload }
}

/// One day of one other Binisoft app, as read from the shared folder. Kept because those files disappear after 62 days.
@Model
final class FactRow {
    var source: String = ""
    var day: String = ""
    var generatedAt: Date = Date()
    var payload: Data?

    init(source: String, day: String, generatedAt: Date, payload: Data) {
        self.source = source
        self.day = day
        self.generatedAt = generatedAt
        self.payload = payload
    }
}

/// A gym session with its sets, from George.
@Model
final class StrengthRow {
    var uuid: UUID = UUID()
    var day: String = ""
    @Attribute(.externalStorage) var payload: Data?

    init(uuid: UUID, day: DayKey, payload: Data) {
        self.uuid = uuid
        self.day = day.text
        self.payload = payload
    }
}

/// A message in the conversation with the buddy.
@Model
final class ChatRow {
    var uuid: UUID = UUID()
    var date: Date = Date()
    /// "person" or "hera".
    var role: String = "person"
    var text: String = ""
    var payload: Data?

    init(role: String, text: String, payload: Data? = nil) {
        self.role = role
        self.text = text
        self.payload = payload
    }
}
