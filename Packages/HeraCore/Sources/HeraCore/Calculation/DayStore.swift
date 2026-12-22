import Foundation
import HeraBase
import HeraBio
import HeraReadiness

/// Where days and results are kept: the app's device-only database, or a dictionary in tests, the tour and demos.
/// All ranges include both ends; days come back oldest first.
public protocol DayStore: Sendable {
    func healthDays(from first: DayKey, to last: DayKey) async throws -> [HealthDay]
    /// First and last day with something from Apple Health.
    func healthSpan() async throws -> ClosedRange<DayKey>?
    func records(from first: DayKey, to last: DayKey) async throws -> [DayRecord]
    func memories(from first: DayKey, to last: DayKey) async throws -> [DayMemory]
    func store(_ results: [DayResult], engines: String) async throws
    /// Versions of the engines behind the stored results.
    func storedEngines() async throws -> Set<String>
    func allSeries() async throws -> [MetricID: MetricSeries]
    /// Replaces the history of every metric. One that isn't in there has no values any more.
    func store(series: [MetricID: MetricSeries]) async throws
    /// Day files of the other Binisoft apps.
    func files(from first: DayKey, to last: DayKey) async throws -> [ExchangeDayFile]
    /// App and day of every stored file.
    func fileDays() async throws -> [FileDay]
    func bioAge() async throws -> [BioAgeResult]
    func store(bioAge: [BioAgeResult]) async throws
    /// Small things that can always be made again.
    func cached(_ key: String) async throws -> Data?
    func cache(_ data: Data?, for key: String) async throws
}

public struct DayResult: Sendable {
    public var record: DayRecord
    public var memory: DayMemory

    public init(record: DayRecord, memory: DayMemory) {
        self.record = record
        self.memory = memory
    }
}

public struct FileDay: Hashable, Sendable {
    public var source: String
    public var day: String

    public init(source: String, day: String) {
        self.source = source
        self.day = day
    }
}

/// Everything in memory. For tests, the tour's practice page and demo screenshots.
public actor MemoryDayStore: DayStore {
    private var days: [DayKey: HealthDay]
    private var results: [DayKey: DayResult] = [:]
    private var engines: [DayKey: String] = [:]
    private var series: [MetricID: MetricSeries] = [:]
    private var exchange: [ExchangeDayFile]
    private var bioResults: [BioAgeResult] = []
    private var cache: [String: Data] = [:]

    public init(days: [HealthDay] = [], files: [ExchangeDayFile] = []) {
        self.days = Dictionary(days.map { ($0.day, $0) }) { _, new in new }
        exchange = files
    }

    public func add(_ days: [HealthDay]) { for day in days { self.days[day.day] = day } }

    private func list<Value>(_ values: [DayKey: Value], _ first: DayKey, _ last: DayKey) -> [Value] {
        values.filter { $0.key >= first && $0.key <= last }.sorted { $0.key < $1.key }.map(\.value)
    }

    public func healthDays(from first: DayKey, to last: DayKey) -> [HealthDay] { list(days, first, last) }
    public func healthSpan() -> ClosedRange<DayKey>? {
        guard let first = days.keys.min(), let last = days.keys.max() else { return nil }
        return first...last
    }
    public func records(from first: DayKey, to last: DayKey) -> [DayRecord] { list(results, first, last).map(\.record) }
    public func memories(from first: DayKey, to last: DayKey) -> [DayMemory] { list(results, first, last).map(\.memory) }
    public func store(_ results: [DayResult], engines: String) {
        for result in results {
            self.results[result.record.day] = result
            self.engines[result.record.day] = engines
        }
    }
    public func storedEngines() -> Set<String> { Set(engines.values) }
    public func allSeries() -> [MetricID: MetricSeries] { series }
    public func store(series: [MetricID: MetricSeries]) { self.series = series }
    public func files(from first: DayKey, to last: DayKey) -> [ExchangeDayFile] {
        exchange.filter { $0.day >= first.text && $0.day <= last.text }.sorted { $0.day < $1.day }
    }
    public func fileDays() -> [FileDay] { exchange.map { FileDay(source: $0.source, day: $0.day) } }
    public func bioAge() -> [BioAgeResult] { bioResults }
    public func store(bioAge: [BioAgeResult]) { bioResults = bioAge }
    public func cached(_ key: String) -> Data? { cache[key] }
    public func cache(_ data: Data?, for key: String) { cache[key] = data }
}
