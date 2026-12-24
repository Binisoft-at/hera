import Foundation
import SwiftData
import BinisoftKit
import HeraCore

/// Opens Hera's two stores (rules in BinisoftKit `ModelStore`): what the person types syncs through Hera's own iCloud
/// container; everything from Apple Health and from doctors stays on this device.
enum Persistence {
    static let synced: [any PersistentModel.Type] = [
        JournalEntry.self, JournalFactorRecord.self, DayNote.self, ProgramRecord.self, ProgramMark.self, PlanRecord.self, SettingRecord.self,
    ]
    static let deviceOnly: [any PersistentModel.Type] = [
        HealthDayRow.self, DayRow.self, SeriesRow.self, LabReportRow.self, MeasurementRow.self, BioAgeRow.self, ProfileRow.self,
        FactRow.self, StrengthRow.self, ChatRow.self, CircleRow.self, CacheRow.self,
    ]

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    @MainActor
    static func open() -> ModelStore.Opened {
        let opened = ModelStore.open(name: AppInfo.name, models: synced, deviceOnlyModels: deviceOnly,
                                     initializeCloudKitSchema: isDebugBuild, seedDemo: DemoSeed.seed)
        if opened.mode != .demo { protectDeviceStore(opened.container) }
        return opened
    }

    /// The tour's practice page: made-up data in memory, gone when the tour closes.
    @MainActor
    static func practiceStore() -> ModelContainer {
        ModelStore.inMemory(name: "\(AppInfo.name)Tour", models: synced + deviceOnly, seed: DemoSeed.seed)
    }

    /// Keeps the device-only store out of iCloud and computer backups. Apple Health has its own encrypted backup, and Hera can read
    /// everything again from there. Lab values, measurements and the questionnaire are in no backup: the export page and "Where your data
    /// are" say so. The files stay readable after the first unlock, so background updates work.
    private static func protectDeviceStore(_ container: ModelContainer) {
        for configuration in container.configurations where configuration.name == "\(AppInfo.name)Device" {
            for ending in ["", "-wal", "-shm"] {
                var url = URL(fileURLWithPath: configuration.url.path + ending)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                do { try url.setResourceValues(values) } catch {
                    AppLog.warning("The device-only store couldn't be kept out of backups: \(error.localizedDescription)", category: "store")
                }
            }
        }
    }
}
