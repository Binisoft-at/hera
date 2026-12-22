import Foundation
import SwiftData
import BinisoftKit
import HeraCore

// What the person types or imports: programs, journal answers, goals. Synced through Hera's own iCloud container.
// CloudKit rules: every value has a default, nothing is unique, choices are stored as text.
// Nothing here may come from Apple Health (App Store rule 5.1.3); that lives in DeviceModels.swift.

/// One answer in the journal. The newest one per day and factor counts.
@Model
final class JournalEntry: SoftDeletable {
    var uuid: UUID = UUID()
    var day: String = ""
    var factorID: String = ""
    var value: Double = 0
    var sourceRaw: String = "manual"
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(day: DayKey, factorID: String, value: Double, source: String = "manual") {
        self.day = day.text
        self.factorID = factorID
        self.value = value
        self.sourceRaw = source
    }
}

/// A journal factor the person made or a program brought along, or a change to a built-in one (hidden, favourite, order).
@Model
final class JournalFactorRecord: SoftDeletable {
    var uuid: UUID = UUID()
    var factorID: String = ""
    /// The definition of a custom factor as JSON. nil for built-in ones.
    var definition: Data?
    var isHidden: Bool = false
    var isFavourite: Bool = false
    var sortOrder: Double = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(factorID: String, definition: Data? = nil) {
        self.factorID = factorID
        self.definition = definition
    }
}

/// How the person felt in the morning (1–5 each) and which kind of day it is.
@Model
final class DayNote: SoftDeletable {
    var uuid: UUID = UUID()
    var day: String = ""
    var energy: Int?
    var bodyFeeling: Int?
    var mood: Int?
    var modeRaw: String = "normal"
    var text: String = ""
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(day: DayKey) { self.day = day.text }
}

/// A program: imported, built in or made with the buddy.
@Model
final class ProgramRecord: SoftDeletable {
    var uuid: UUID = UUID()
    /// Stable key from the file, so importing it again updates instead of duplicating.
    var key: String = ""
    var title: String = ""
    var category: String = ""
    /// The whole structure as JSON.
    @Attribute(.externalStorage) var content: Data?
    /// First day, when the program is running.
    var startDay: String?
    /// "library", "active", "paused" or "finished".
    var stateRaw: String = "library"
    /// Pauses as JSON, so a sick week moves the rest of the plan.
    var pauses: Data?
    var isFavourite: Bool = false
    var sortOrder: Double = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(key: String, title: String, category: String = "", content: Data?, sortOrder: Double = 0) {
        self.key = key
        self.title = title
        self.category = category
        self.content = content
        self.sortOrder = sortOrder
    }
}

/// Something done, skipped or moved in a program on a day.
@Model
final class ProgramMark: SoftDeletable {
    var uuid: UUID = UUID()
    var programKey: String = ""
    var itemKey: String = ""
    var day: String = ""
    /// "done", "skipped" or "moved".
    var stateRaw: String = "done"
    var value: Double?
    var answers: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(programKey: String, itemKey: String, day: DayKey, state: String, value: Double? = nil) {
        self.programKey = programKey
        self.itemKey = itemKey
        self.day = day.text
        self.stateRaw = state
        self.value = value
    }
}

/// A goal or an experiment, stored as its JSON definition.
@Model
final class PlanRecord: SoftDeletable {
    var uuid: UUID = UUID()
    var key: String = ""
    /// "goal" or "experiment".
    var kindRaw: String = "goal"
    var title: String = ""
    var content: Data?
    var startDay: String?
    var isFinished: Bool = false
    var sortOrder: Double = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(key: String, kind: String, title: String, content: Data?, startDay: DayKey?) {
        self.key = key
        self.kindRaw = kind
        self.title = title
        self.content = content
        self.startDay = startDay?.text
    }
}

/// Small choices that follow the person to every device: the order of cards on Home, favourite metrics, own groups.
@Model
final class SettingRecord: SoftDeletable {
    var uuid: UUID = UUID()
    var key: String = ""
    var content: Data?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var deletedAt: Date?
    /// Room for later additions without a new CloudKit schema.
    var extras: Data?

    init(key: String, content: Data?) {
        self.key = key
        self.content = content
    }
}
