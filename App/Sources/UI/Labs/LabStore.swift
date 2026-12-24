import SwiftUI
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

// What the lab pages need from the store and from Apple Health. Every change comes with Undo.

extension HeraStore {
    /// Stores new and changed reports, and the names the person taught Hera, with one message.
    func saveReports(_ reports: [LabReport], names: [String: String] = [:], message: String) {
        let before = Dictionary(labReports.map { ($0.id, $0) }) { first, _ in first }
        let oldNames = person.labNames
        let newNames = names.filter { oldNames[$0.key] != $0.value }
        guard !reports.isEmpty || !newNames.isEmpty else { return }
        if !newNames.isEmpty { updatePerson { $0.labNames.merge(newNames) { _, new in new } } }
        for report in reports { saveReport(report) }
        tell(message) { [weak self] in
            guard let self else { return }
            if !newNames.isEmpty { self.updatePerson { $0.labNames = oldNames } }
            for report in reports {
                if let old = before[report.id] { self.saveReport(old) } else { self.removeReport(report.id) }
            }
        }
    }

    /// Without a message. Undo of a report that was new.
    private func removeReport(_ id: UUID) {
        guard let row = fetch(#Predicate<LabReportRow> { $0.uuid == id }).first else { return }
        row.moveToTrash()
        loadBody()
        save(.scores(from: DayKey(Date())))
    }

    /// Takes one value out of a report. The last one takes the report with it.
    func removeResult(_ resultID: UUID, from reportID: UUID) {
        guard var report = labReports.first(where: { $0.id == reportID }) else { return }
        report.results.removeAll { $0.id == resultID }
        guard report.results.contains(where: { !$0.origin.isComputed }) else { deleteReport(reportID); return }
        saveReports([report], message: tr("Value deleted", "Wert gelöscht"))
    }

    func replaceResult(_ result: LabResult, in reportID: UUID, names: [String: String] = [:]) {
        guard var report = labReports.first(where: { $0.id == reportID }), let index = report.results.firstIndex(where: { $0.id == result.id }) else { return }
        guard report.results[index] != result else { return }
        report.results[index] = result
        saveReports([report], names: names, message: tr("Value changed", "Wert geändert"))
    }

    // MARK: Favourites and units

    var labFavourites: Set<String> { Set(layout.labFavourites) }

    func toggleLabFavourite(_ id: String) {
        updateLayout { layout in
            if let index = layout.labFavourites.firstIndex(of: id) { layout.labFavourites.remove(at: index) } else { layout.labFavourites.append(id) }
        }
    }

    /// The unit the person chose for this marker, or the one its laboratories usually print.
    func labUnit(_ marker: Biomarker) -> LabUnit {
        layout.labUnits[marker.id].flatMap { marker.unit($0) } ?? usualUnit(marker)
    }

    /// Glucose follows Apple Health, and its two relatives follow glucose: one unit in the whole app.
    private func usualUnit(_ marker: Biomarker) -> LabUnit {
        switch marker.id {
        case Self.glucose: marker.unit(GlucoseUnit.usual.labUnit) ?? marker.shownUnit
        case "glucose_2h", "eag": marker.unit(GlucoseUnit.current.labUnit) ?? marker.shownUnit
        default: printedUnit(marker) ?? marker.shownUnit
        }
    }

    /// Hera's own units are the ones of Austria and Germany. Everywhere else the person's latest report decides.
    private func printedUnit(_ marker: Biomarker) -> LabUnit? {
        guard let country = HeraRegion.current, !["AT", "DE"].contains(country) else { return nil }
        return labReports.lazy.flatMap(\.results).first { $0.markerId == marker.id && $0.canonical != nil }.flatMap { marker.unit($0.unit) }
    }

    private static let glucose = "glucose"

    /// Tells every page which unit to write next to glucose. Not for the tour's practice page, whose choices are not the person's.
    func applyGlucoseUnit() { GlucoseUnit.choose(layout.labUnits[Self.glucose].map(GlucoseUnit.init(labUnit:))) }

    func setLabUnit(_ unit: LabUnit, for marker: Biomarker) {
        updateLayout { $0.labUnits[marker.id] = unit == usualUnit(marker) ? nil : unit.unit }
    }
}

extension Biomarker {
    /// Weight, resting pulse and the like are measured every day and have a page of their own.
    var healthMetric: MetricID? {
        switch id {
        case "blood_pressure_systolic": .systolic
        case "blood_pressure_diastolic": .diastolic
        case "weight": .weight
        case "body_fat_percentage": .bodyFat
        case "lean_body_mass": .leanMass
        case "vo2_max": .vo2Max
        case "hrv": .hrv
        case "resting_heart_rate": .restingHeartRate
        default: nil
        }
    }

    /// These two rows are called a baseline, so they show the middle of 60 days and not the last night.
    var isBaseline: Bool { id == "hrv" || id == "resting_heart_rate" }
}

/// What a row shows for a value that comes from Apple Health and not from a report.
struct LabHealthValue {
    let glance: MetricGlance
    let isBaseline: Bool

    /// "–" while a baseline is still being learned: the last night would be a different number under the same name.
    var text: String { isBaseline ? glance.metric.text(glance.baseline) : glance.valueText }
    var isKnown: Bool { isBaseline ? glance.baseline != nil : glance.value != nil }

    var note: String? {
        guard isBaseline else { return nil }
        // The days that were measured, not the 60 that were looked at.
        guard !isKnown else { return tr("Your baseline from \(glance.range.days) days", "Dein Basiswert aus \(glance.range.days) Tagen") }
        let needed = ReadinessConstants.UsualRange.minimumDays
        return tr("\(glance.range.days)/\(needed) days measured", "\(glance.range.days)/\(needed) Tage gemessen")
    }

    var spoken: String {
        let known: [String?] = isKnown ? [text, glance.trend?.word, note] : [note.map(HeraFormat.spoken)]
        return known.compactMap { $0 }.joined(separator: ", ")
    }
}

extension HealthCenter {
    /// nil for markers that only a laboratory measures, and while there is no value. A baseline, or what is known of it so far,
    /// stays when the last night is missing.
    func labValue(_ marker: Biomarker) -> LabHealthValue? {
        guard let metric = marker.healthMetric else { return nil }
        let measured = LabHealthValue(glance: glance(metric, on: DayKey(Date())), isBaseline: marker.isBaseline)
        let hasDays = measured.isBaseline && measured.glance.range.days > 0
        return hasDays || measured.glance.value != nil ? measured : nil
    }
}

extension AppModel {
    /// The whole list with the newest values. Make it once per page and pass it down.
    func labOverview() -> LabOverview {
        let today = DayKey(Date()), history = store.labHistory
        // The same question the row asks, so nothing counts as measured and then says "No data".
        let measured = history.engine.library.markers.filter { health.labValue($0) != nil }
        return LabOverview(history, today: today, measuredInHealth: Set(measured.map(\.id)))
    }

    /// True after a strength session or a long endurance session in the five days before `day`. Either can raise CK for days.
    func trainedHard(before day: DayKey) -> Bool {
        let days = DayKey.range(day - 5, day - 1)
        if store.strength.contains(where: { days.contains(DayKey($0.start)) }) { return true }
        return days.contains { day in health.records[day]?.workouts.contains(where: AppModel.isHard) ?? false }
    }

    private static func isHard(_ workout: WorkoutRecord) -> Bool {
        switch workout.kind {
        case .strength, .functionalStrength, .hiit: true
        case .running, .cycling, .hiking, .rowing, .swimming, .crossCountrySkiing, .downhillSkiing, .football, .tennis, .climbing:
            workout.end.timeIntervalSince(workout.start) > 4_500
        default: false
        }
    }

    /// The reader with the names this person's laboratories use.
    var labParser: LabReportParser { LabReportParser(library: store.labLibrary, person: store.labPerson, today: DayKey(Date())) }
}

/// All reports as a table that other programs and Hera herself can read again.
struct LabExport: Transferable {
    let reports: [LabReport]
    let library: LabLibrary

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { file in
            // The mark at the start tells Excel that the umlauts are UTF-8.
            Data(("\u{FEFF}" + LabCSV.export(file.reports, library: file.library)).utf8)
        }
        .suggestedFileName(tr("Lab values.csv", "Laborwerte.csv"))
    }
}

/// A stored value to correct.
struct LabEditTarget: Identifiable, Hashable {
    let reportID: UUID
    let resultID: UUID
    var id: UUID { resultID }
}

extension HeraStore {
    /// The stored result behind a value on a page. A value that Hera calculated again stands for the lab's own number.
    /// nil when nothing is stored, because Hera calculated it from other values.
    func editTarget(_ point: LabPoint) -> LabEditTarget? {
        guard let report = labReports.first(where: { $0.id == point.reportId }) else { return nil }
        let stored = report.results.first { $0.id == point.result.id } ?? report.results.first { $0.markerId != nil && $0.markerId == point.result.markerId }
        return stored.map { LabEditTarget(reportID: report.id, resultID: $0.id) }
    }
}
