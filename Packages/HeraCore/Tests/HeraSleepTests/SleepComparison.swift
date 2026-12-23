import Foundation
import HeraBase
import SerenaCore
import Testing
@testable import HeraSleep

extension SleepFixture {
    /// Every night of both, number by number and with the reasons they give.
    static func compare(_ hera: [DayKey: SleepNight], _ serena: SleepAnalysis, location: SourceLocation = #_sourceLocation) throws {
        #expect(Set(hera.keys.map(\.text)) == Set(serena.days), sourceLocation: location)
        for (day, night) in hera {
            let other = try #require(serena.nights[day.text], sourceLocation: location)
            let metrics = try #require(other.metrics), score = try #require(other.score), need = try #require(other.need)
            #expect(night.score.rounded == score.score, "\(day)", sourceLocation: location)
            #expect(night.score.drivers.filter(\.isAvailable).map(\.id) == score.contributors.map(\.id), sourceLocation: location)
            for part in score.contributors {
                let driver = try #require(SleepDriver(rawValue: part.id))
                #expect(abs((night.quality(driver) ?? -1) - Double(part.score)) < 1e-6, "\(day) \(part.id)", sourceLocation: location)
            }
            #expect(night.need.totalMinutes == need.totalMinutes, sourceLocation: location)
            #expect(night.need.parts.map(\.minutes) == need.parts.map(\.minutes), sourceLocation: location)
            #expect(night.bank.debtMinutes == other.debt?.minutes, sourceLocation: location)
            #expect(night.bank.balanceMinutes == SleepTrends.bank(other), sourceLocation: location)
            #expect(night.asleepMinutes == metrics.asleepMinutes, "\(day)", sourceLocation: location)
            #expect(night.latencyMinutes == metrics.latencyMinutes, "\(day)", sourceLocation: location)
            #expect(night.efficiency == metrics.efficiency * 100, sourceLocation: location)
            #expect(night.fellAsleep == metrics.sleepOnset && night.wokeUp == metrics.finalWake, "\(day)", sourceLocation: location)
            #expect(night.inBedStart == metrics.inBedStart && night.inBedEnd == metrics.inBedEnd, "\(day)", sourceLocation: location)
            // "0 times awake" is only true when somebody could have noticed.
            #expect(night.awakeMinutes == (metrics.interruptionsMeasured ? metrics.wasoMinutes : nil), "\(day)", sourceLocation: location)
            #expect(night.awakenings == (metrics.awakeningsMeasured ? metrics.awakenings : nil), "\(day)", sourceLocation: location)
            #expect(night.knowsTimeInBed == metrics.efficiencyMeasured, "\(day)", sourceLocation: location)
            #expect(night.sourceName == other.night?.source.displayName, "\(day)", sourceLocation: location)
            #expect(night.otherSourceNames == other.night?.otherSources.map(\.displayName) ?? [], sourceLocation: location)
            HeraLanguage.$forced.withValue(true) {
                for part in score.contributors {
                    guard let driver = SleepDriver(rawValue: part.id), let reasons = reasons[driver] else { continue }
                    let text = night.text(for: driver).explanation
                    let reason = reasons.first { part.explanation.contains($0.serena) }
                    #expect(reason.map { text.contains($0.hera) } == true, "\(day): \(part.explanation) | \(text)", sourceLocation: location)
                }
            }
        }
        if let latest = hera.values.max(by: { $0.day < $1.day }) {
            #expect(latest.regularity.index == serena.regularity.sri, sourceLocation: location)
        }
    }

    /// How each app words the same reason. The first match counts.
    private static let reasons: [SleepDriver: [(serena: String, hera: String)]] = [
        .continuity: [("nicht aufgezeichnet", "aufgewacht bist"), ("ruhig durchgeschlafen", "ruhig geschlafen"),
                      ("insgesamt nur", "ruhig geschlafen"),
                      ("Zeit im Bett hast du geschlafen", "Zeit im Bett hast du geschlafen"), ("insgesamt", "zwischendurch"),
                      ("aufgewacht", "-mal aufgewacht")],
        .timing: [("Ziel-Schlafenszeit", "nach deiner geplanten Zeit"), ("später aufgewacht", "später aufgewacht"),
                  ("früher aufgewacht", "früher aufgewacht"), ("kostet keine Punkte", "kostet keine Punkte"),
                  ("später als sonst", "später als sonst"), ("früher als sonst", "früher als sonst"),
                  ("gewohnten Zeit", "üblichen Zeit"), ("rechtzeitig im Bett", "rechtzeitig ins Bett")],
        .depth: [("beide im gesunden", "beide im üblichen"), ("Tiefschlaf lag bei", "Tiefschlaf lag bei"),
                 ("REM-Schlaf lag bei", "REM-Schlaf lag bei")],
        .latency: [("weniger als 5", "weniger als 5"), ("genau im idealen", "Ideal sind"), ("zum Einschlafen gebraucht", "zum Einschlafen gebraucht")],
        .duration: [("gefehlt", "weniger geschlafen"), ("länger geschlafen", "mehr geschlafen"), ("ungefähr so viel", "ungefähr so viel")],
    ]
}
