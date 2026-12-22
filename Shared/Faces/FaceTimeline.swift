import AppIntents
import SwiftUI
import WidgetKit
import HeraCore

/// Which score a widget or complication shows. Chosen by holding the widget.
enum FaceScore: String, AppEnum {
    case recovery, strain, sleep, energy, stress, nutrition

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Score")
    static let caseDisplayRepresentations: [FaceScore: DisplayRepresentation] = [
        .recovery: "Recovery", .strain: "Strain", .sleep: "Sleep", .energy: "Energy", .stress: "Stress", .nutrition: "Nutrition",
    ]

    var kind: ScoreKind { ScoreKind(rawValue: rawValue) ?? .recovery }
}

struct FaceIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Score"
    static let description = IntentDescription("Choose which score to show.")

    @Parameter(title: "Score", default: .recovery) var score: FaceScore

    init() {}
    init(_ score: FaceScore) { self.score = score }
}

struct FaceEntry: TimelineEntry {
    let date: Date
    let snapshot: HeraSnapshot?
    var kind: ScoreKind = .recovery

    /// Energy follows its curve; everything else is what the iPhone last sent. After midnight nothing is left of yesterday.
    func result(_ kind: ScoreKind) -> ScoreResult {
        guard let snapshot else { return .missing(kind, .nothingRecorded, engine: "none") }
        var result = snapshot.result(kind, at: date)
        if kind == .energy, let now = snapshot.energyNow(at: date), result.state.hasNumber { result.value = now }
        return result
    }

    func word(_ kind: ScoreKind) -> String { snapshot?.word(kind, at: date) ?? "" }

    var isCurrent: Bool { snapshot?.isCurrent(at: date) ?? false }

    /// Now, every half hour while energy changes, and midnight.
    static func timeline(_ snapshot: HeraSnapshot?, _ kind: ScoreKind, now: Date = Date()) -> Timeline<FaceEntry> {
        let midnight = DayKey(now).end()
        var dates = [now]
        if snapshot?.isCurrent(at: now) == true {
            dates += stride(from: 1_800.0, to: midnight.timeIntervalSince(now), by: 1_800).map { now.addingTimeInterval($0) }
        }
        dates.append(midnight)
        return Timeline(entries: dates.map { FaceEntry(date: $0, snapshot: snapshot, kind: kind) }, policy: .never)
    }
}

/// For widgets with a choice of score.
struct FaceProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: Date(), snapshot: .sample()) }

    func snapshot(for configuration: FaceIntent, in context: Context) async -> FaceEntry {
        FaceEntry(date: Date(), snapshot: context.isPreview ? .sample() : WidgetBridge.read(), kind: configuration.score.kind)
    }

    func timeline(for configuration: FaceIntent, in context: Context) async -> Timeline<FaceEntry> {
        FaceEntry.timeline(WidgetBridge.read(), configuration.score.kind)
    }

    #if os(watchOS)
    func recommendations() -> [AppIntentRecommendation<FaceIntent>] {
        [FaceScore.recovery, .strain, .sleep, .energy, .stress].map { AppIntentRecommendation(intent: FaceIntent($0), description: $0.kind.title) }
    }
    #endif
}

/// For widgets that always look the same.
struct OverviewProvider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: Date(), snapshot: .sample()) }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(FaceEntry(date: Date(), snapshot: context.isPreview ? .sample() : WidgetBridge.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        completion(FaceEntry.timeline(WidgetBridge.read(), .recovery))
    }
}
