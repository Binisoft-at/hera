import Foundation
import HeraCore

/// The finished result of the demo person, kept for the day. Screenshots open the app about a hundred times,
/// and without it most pictures would show Hera still calculating. Only made-up values, never the person's own.
struct DemoCache: Codable {
    var stamp: String
    var records: [DayRecord]
    var series: [MetricID: MetricSeries]
    var bioAge: [BioAgeResult]
    var tonight: TonightPlan
    var insights: InsightRun?

    private static let file = FileManager.default.temporaryDirectory.appendingPathComponent("hera-demo.json")

    /// Another day, another version of the formulas or another build start from the beginning.
    static func stamp(today: DayKey) -> String {
        let built = (try? FileManager.default.attributesOfItem(atPath: Bundle.main.executablePath ?? "")[.modificationDate]) as? Date
        return [today.text, "\(DayRun.engines)", "\(built?.timeIntervalSince1970 ?? 0)", "\(HeraLanguage.isGerman)"].joined(separator: "|")
    }

    static func load(today: DayKey) -> DemoCache? {
        guard let data = try? Data(contentsOf: file), let cache = try? JSONDecoder().decode(DemoCache.self, from: data), cache.stamp == stamp(today: today) else { return nil }
        return cache
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.file, options: .atomic)
    }
}
