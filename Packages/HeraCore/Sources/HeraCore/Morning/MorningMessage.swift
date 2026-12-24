import Foundation
import HeraBase
import HeraSleep

/// What the message about the night can contain. The sleep itself is always in it.
public enum MorningPart: String, Codable, CaseIterable, Identifiable, Sendable {
    case recovery, stages, hrv, heartRate, breathing, temperature, sleepBank, target

    public var id: String { rawValue }

    /// Short enough for a watch. The rest is one tap away.
    public static let standard: Set<MorningPart> = [.recovery, .stages, .hrv, .heartRate, .sleepBank, .target]

    public var title: String {
        switch self {
        case .recovery: MetricID.recovery.title
        case .stages: tr("Deep and REM sleep", "Tiefschlaf und REM")
        case .hrv: MetricID.hrv.title
        case .heartRate: MetricID.sleepingHeartRate.title
        case .breathing: MetricID.respiratoryRate.title
        case .temperature: MetricID.wristTemperature.title
        case .sleepBank: MetricID.sleepBank.title
        case .target: tr("Strain target for the day", "Belastungsziel für den Tag")
        }
    }

    public var symbol: String {
        switch self {
        case .recovery: MetricID.recovery.symbol
        case .stages: MetricID.deepMinutes.symbol
        case .hrv: MetricID.hrv.symbol
        case .heartRate: MetricID.sleepingHeartRate.symbol
        case .breathing: MetricID.respiratoryRate.symbol
        case .temperature: MetricID.wristTemperature.symbol
        case .sleepBank: MetricID.sleepBank.symbol
        case .target: MetricID.strain.symbol
        }
    }
}

/// The night in one notification, with exactly the numbers of the pages behind it.
public struct MorningMessage: Equatable, Sendable {
    public var title: String
    public var subtitle: String
    public var body: String

    /// Shown instead of all of it where the person hides previews on the lock screen.
    public static var hidden: String { tr("Your night is ready", "Deine Nacht ist ausgewertet") }

    /// nil without a night. Whatever wasn't measured is left out.
    public init?(_ record: DayRecord, parts: Set<MorningPart> = MorningPart.standard) {
        guard let night = record.night else { return nil }
        let zone = record.timeZone
        func score(_ metric: MetricID, _ value: Double?) -> String? { value.map { metric.title + " " + metric.text($0) } }
        title = [score(.sleepScore, night.score.value), parts.contains(.recovery) ? score(.recovery, record.recovery.score.value) : nil]
            .compactMap { $0 }.joined(separator: " · ")
        if title.isEmpty { title = tr("Your night", "Deine Nacht") }
        let slept = HeraFormat.duration(minutes: night.asleepMinutes), need = HeraFormat.duration(minutes: Double(night.need.totalMinutes))
        subtitle = tr("Slept \(slept), needed \(need)", "\(slept) geschlafen, Bedarf \(need)")

        let from = ClockTime(night.fellAsleep, timeZone: zone).text, to = ClockTime(night.wokeUp, timeZone: zone).text
        var times = [tr("\(from) to \(to)", "\(from) bis \(to)")]
        if parts.contains(.stages), let stages = night.stages {
            let deep = HeraFormat.duration(minutes: stages.deepMinutes), rem = HeraFormat.duration(minutes: stages.remMinutes)
            times += [tr("deep \(deep)", "tief \(deep)"), "REM \(rem)"]
        }

        /// "HRV 54 (usually 49)", against the same middle as on the Health Monitor. Everybody knows these units, and a line on the lock screen is short.
        func signal(_ part: MorningPart, _ metric: MetricID, _ name: String, withUnit: Bool = false) -> String? {
            guard parts.contains(part), let range = record.tiles.first(where: { $0.metric == metric })?.range, let value = range.value else { return nil }
            let usual = range.low == nil ? nil : range.median.map { tr(" (usually \(metric.text($0, withUnit: false)))", " (sonst \(metric.text($0, withUnit: false)))") }
            return name + " " + metric.text(value, withUnit: withUnit) + (usual ?? "")
        }
        let heart = [signal(.hrv, .hrv, "HRV"), signal(.heartRate, .sleepingHeartRate, tr("Heart rate", "Puls"))]
        let breathing = signal(.breathing, .respiratoryRate, tr("Breathing", "Atmung"))
        let temperature = signal(.temperature, .wristTemperature, tr("Wrist", "Handgelenk"), withUnit: true)
        let bank = parts.contains(.sleepBank) ? record[.sleepBank].map { MetricID.sleepBank.title + " " + MetricID.sleepBank.text($0) } : nil

        var target: String?
        if parts.contains(.target), !record.target.isPaused {
            let ends = [record.target.low, record.target.high].sorted().map { MetricID.strain.text($0) }
            target = tr("Strain target today: ", "Belastungsziel heute: ") + HeraFormat.spoken(HeraFormat.span(ends[0], ends[1]))
        }
        // A clear hint of the body is worth more than any number, so it comes first.
        let alert = record.body.level.flatMap { $0 == .notice ? nil : record.alert?.title.text }
        body = [alert, Self.line(times), Self.line(heart), breathing, temperature, bank, target].compactMap { $0 }.joined(separator: "\n")
    }

    /// Where a line is too long, it breaks between two values and never inside one.
    private static func line(_ parts: [String?]) -> String? {
        let known = parts.compactMap { $0?.replacingOccurrences(of: " ", with: "\u{00A0}") }
        return known.isEmpty ? nil : known.joined(separator: "\u{00A0}· ")
    }
}
