import Foundation

/// The three lists of the page about confidence.
public enum BioCheckArea: String, CaseIterable, Sendable, Identifiable {
    case blood, body, lifestyle

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .blood: tr("Blood", "Blut")
        case .body: tr("Body", "Körper")
        case .lifestyle: tr("Lifestyle", "Lebensstil")
        }
    }

    /// Parents and past illnesses never go out of date, so they are not on the list.
    init?(_ item: BioItemID) {
        switch item {
        case .phenoAge, .lipids, .hba1c, .lpa: self = .blood
        case .sleepDuration, .sleepRegularity, .steps, .mvpa, .strength, .vo2max, .restingHR, .bodyComposition, .grip, .bloodPressure: self = .body
        case .nutrition, .smoking, .alcohol, .psychosocial: self = .lifestyle
        case .history, .family: return nil
        }
    }
}

/// One line of the page about confidence: is this value up to date, and what helps if not.
public struct BioCheck: Equatable, Identifiable, Sendable {
    public enum Step: Equatable, Sendable {
        case labReport
        case measure(MetricID)
        case questions
        /// Nothing to type in: this value grows by wearing the watch, moving or eating.
        case live(String)
    }

    public var id: String
    public var area: BioCheckArea
    public var title: String
    public var symbol: String
    public var status: BioDataStatus
    /// "Tested on 3 November", "21 of 28 days with data".
    public var detail: String
    /// What to do. nil when nothing is needed.
    public var step: Step?
    /// Where the row leads: a metric or a lab marker.
    public var metric: MetricID?
    public var marker: String?
}

public extension BioAgeResult {
    /// Everything the confidence is made of. Blood is listed value by value, because a test is often incomplete.
    /// - Parameters:
    ///   - labDays: day of the newest sample by lab marker.
    ///   - day: today.
    func checks(labDays: [String: DayKey], on day: DayKey) -> [BioCheck] {
        let blood = PhenoMarker.allCases.map { check($0, labDays: labDays, on: day) }
        let known = Set(BioGroup.allCases.flatMap { rows(in: $0) }.map(\.item.id)).subtracting([.phenoAge])
        return blood + items.filter { known.contains($0.id) }.compactMap { check($0, on: day) }
    }

    private func check(_ marker: PhenoMarker, labDays: [String: DayKey], on day: DayKey) -> BioCheck {
        // Laboratories measure CRP and lymphocytes in one of two ways.
        let ids = [marker.labMarker, marker.rawValue]
        let newest = ids.compactMap { id in labDays[id].map { (id: id, day: $0) } }.max { $0.day < $1.day }
        var status = newest.map { BioDataStatus.lab(age: max(0, day - $0.day)) } ?? .missing
        if status != .missing, self.blood?.markers.contains(where: { $0.marker == marker && $0.isFilled }) == true { status = .notCounted }
        let title = marker.title.prefix(1).uppercased() + marker.title.dropFirst()
        let detail = newest.map { Self.date(tr("Tested on", "Getestet am"), $0.day, day) } ?? tr("No value yet", "Noch kein Wert")
        return BioCheck(id: marker.id, area: .blood, title: title, symbol: "drop.fill", status: status, detail: detail,
                        step: status.isCurrent || status == .notCounted ? nil : .labReport, metric: nil, marker: newest?.id ?? marker.labMarker)
    }

    private func check(_ item: BioItem, on day: DayKey) -> BioCheck? {
        guard let area = BioCheckArea(item.id) else { return nil }
        let gap = gaps.first { $0.item == item.id }
        let title = BioRow(whole: item).title
        return BioCheck(id: item.id.rawValue, area: area, title: title, symbol: item.id.symbol, status: item.status,
                        detail: Self.detail(item, on: day), step: item.status == .notCounted ? nil : Self.step(for: item, gap), metric: item.id.metric,
                        marker: Self.marker(of: item))
    }

    private static func step(for item: BioItem, _ gap: BioGap?) -> BioCheck.Step? {
        if let gap, !(item.status == .upToDate && gap.gain < 1) {
            switch gap.action {
            case .measureWaist: return .measure(.waist)
            case .measureBloodPressure: return .measure(.systolic)
            case .addBloodTest, .completeBloodTest, .repeatBloodTest, .addLipids: return .labReport
            case .answerQuestions, .confirmAnswers: return .questions
            case .wearWatchAtNight, .wearWatchByDay, .moveOutdoors, .logFood: return .live(gap.text)
            }
        }
        guard !item.status.isCurrent else { return nil }
        switch item.id {
        case .bodyComposition: return .measure(.waist)
        case .grip: return .measure(.gripStrength)
        case .bloodPressure: return .measure(.systolic)
        case .phenoAge, .lipids, .hba1c, .lpa: return .labReport
        case .nutrition, .smoking, .alcohol, .psychosocial: return .questions
        default: return nil
        }
    }

    /// The lab marker a blood row opens with. nil for everything that isn't blood.
    static func marker(of item: BioItem) -> String? {
        switch (item.id, item.basis) {
        case (.lipids, .nonHDL): "non_hdl"
        case (.lipids, .ldl): "ldl"
        case (.lipids, _): "apob"
        case (.hba1c, _): "hba1c"
        case (.lpa, .lipoproteinMass): "lpa_mass"
        case (.lpa, _): "lpa"
        default: nil
        }
    }

    private static func date(_ verb: String, _ day: DayKey, _ today: DayKey) -> String {
        verb + " " + HeraFormat.day(day, withYear: day.year != today.year)
    }

    private static func detail(_ item: BioItem, on today: DayKey) -> String {
        guard item.value != nil else { return tr("No value yet", "Noch kein Wert") }
        let count = item.count ?? 0
        switch item.basis {
        case .watch, .sleepingHeartRate:
            if item.id == .vo2max {
                return count == 1 ? tr("1 estimate in 3 months", "1 Schätzung in 3 Monaten") : tr("\(count) estimates in 3 months", "\(count) Schätzungen in 3 Monaten")
            }
            if item.id == .sleepRegularity { return tr("\(count) nights compared", "\(count) Nächte verglichen") }
            return tr("\(min(count, BioWeek.windowDays)) of \(BioWeek.windowDays) days with data", "\(min(count, BioWeek.windowDays)) von \(BioWeek.windowDays) Tagen mit Daten")
        case .foodLog: return tr("\(count) of \(BioWeek.windowDays) days logged", "\(count) von \(BioWeek.windowDays) Tagen eingetragen")
        case .journal: return tr("\(count) of \(BioWeek.windowDays) days in your journal", "\(count) von \(BioWeek.windowDays) Tagen im Journal")
        case .manual where item.id == .bloodPressure:
            // Several readings of a day are one: their average.
            let readings = count == 1 ? tr("1 day with readings", "1 Tag mit Messungen") : tr("\(count) days with readings", "\(count) Tage mit Messungen")
            guard let day = item.day else { return readings }
            return readings + ", " + date(tr("last on", "zuletzt am"), day, today)
        default: break
        }
        guard let day = item.day else { return BioRow(whole: item).valueText }
        switch item.basis {
        case .questionnaire: return date(tr("Answered on", "Beantwortet am"), day, today)
        case .bloodTest, .apoB, .nonHDL, .ldl, .lipoproteinMass, .lipoproteinMolar: return date(tr("Tested on", "Getestet am"), day, today)
        default: return date(tr("Measured on", "Gemessen am"), day, today)
        }
    }
}

public extension [BioCheck] {
    /// Values left out on purpose are neither missing nor up to date.
    var counted: [BioCheck] { filter { $0.status != .notCounted } }

    /// "18 of 23 up to date".
    var text: String {
        let current = counted.filter(\.status.isCurrent).count
        return tr("\(current) of \(counted.count) up to date", "\(current) von \(counted.count) aktuell")
    }
}

public extension BioDataStatus {
    /// Goes with the word, so colour is never the only signal.
    var symbol: String {
        switch self {
        case .upToDate: "checkmark.circle.fill"
        case .stillGood: "checkmark.circle"
        case .calibrating: "circle.dotted"
        case .refreshSuggested: "arrow.clockwise"
        case .missing: "plus.circle"
        case .notCounted: "minus.circle"
        }
    }
}
