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

    /// Today's number. Energy follows its curve; everything else is what the iPhone last sent. After midnight nothing is left of yesterday.
    func result(_ kind: ScoreKind) -> ScoreResult {
        guard let snapshot else { return .missing(kind, .nothingRecorded, engine: "none") }
        var result = snapshot.result(kind, at: date)
        if kind == .energy, let now = snapshot.energyNow(at: date), result.state.hasNumber { result.value = now }
        return result
    }

    /// Today's number, or the last one Hera knows. Only for a face with room for `age`.
    func lastResult(_ kind: ScoreKind) -> ScoreResult { isCurrent ? result(kind) : snapshot?.lastResult(kind, at: date) ?? result(kind) }

    /// The night may not be over, so the number can still move. Faces write "≈" before it, and nothing else.
    func isAbout(_ kind: ScoreKind) -> Bool { snapshot?.isAbout(kind, at: date) ?? false }

    func word(_ kind: ScoreKind) -> String { snapshot?.word(kind, at: date) ?? "" }

    var isCurrent: Bool { snapshot?.isCurrent(at: date) ?? false }

    /// What a face with these scores has to say.
    enum Content: Equatable {
        case today
        /// Numbers from an earlier day, and from when they are.
        case older(age: String)
        /// Before the first start, after midnight when only energy or stress is shown, or when the health data were deleted.
        case nothing
    }

    func content(_ kinds: [ScoreKind]) -> Content {
        guard let snapshot else { return .nothing }
        if isCurrent { return .today }
        guard let age = snapshot.age(at: date), kinds.contains(where: { lastResult($0).state.hasNumber }) else { return .nothing }
        return .older(age: age)
    }

    /// Now, every half hour while energy changes, when the night counts as over, and every midnight until the age of the numbers is a date ("yesterday" is only true for a day).
    static func timeline(_ snapshot: HeraSnapshot?, _ kind: ScoreKind, now: Date = Date()) -> Timeline<FaceEntry> {
        let midnight = DayKey(now).end()
        var dates = [now]
        if snapshot?.isCurrent(at: now) == true {
            dates += stride(from: 1_800.0, to: midnight.timeIntervalSince(now), by: 1_800).map { now.addingTimeInterval($0) }
            if let settlesAt = snapshot?.settlesAt, settlesAt > now, settlesAt < midnight { dates.append(settlesAt) }
        }
        dates += (0...7).map { (DayKey(now) + $0).end() }
        return Timeline(entries: dates.sorted().map { FaceEntry(date: $0, snapshot: snapshot, kind: kind) }, policy: .never)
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
