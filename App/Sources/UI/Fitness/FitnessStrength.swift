import SwiftUI
import HeraCore

/// Sets, lifted weight and how fresh each muscle is. The sets come from George. Without him Hera only knows how long somebody
/// trained, so she shows the time and claims nothing about the muscles.
struct FitnessStrengthSection: View {
    let span: FitnessSpan

    @Environment(AppModel.self) private var app
    @State private var muscles = FitnessMuscles()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Strength", "Kraft"), detail: source)
            if hasSets {
                FitnessGrid {
                    FitnessTotalCard(metric: .hardSets, span: span, title: tr("Sets", "Sätze"))
                    FitnessTotalCard(metric: .liftedVolume, span: span, title: tr("Volume", "Volumen"))
                }
            } else if !canHaveSets {
                FitnessTotalCard(metric: .strengthMinutes, span: span)
            }
            if canHaveSets { FitnessFreshnessCard(muscles: muscles) }
        }
        .task(id: Request(day: app.day, version: app.health.version, sessions: app.store.strength.count)) { await calculate() }
    }

    /// The choice of the period stands above, over another section.
    private var source: String {
        guard SiblingApps.knows(.george) else { return tr("Last \(span.title)", "Letzte \(span.title)") }
        return hasSets ? tr("From George, last \(span.title)", "Aus George, letzte \(span.title)") : tr("Sets and weights from George", "Sätze und Gewichte aus George")
    }

    private var hasSets: Bool { !app.health[.hardSets].isEmpty || !app.health[.liftedVolume].isEmpty }

    /// On the Mac nobody tells that George is there, only his sets do.
    private var canHaveSets: Bool { SiblingApps.knows(.george) || hasSets || !app.store.strength.isEmpty }

    private struct Request: Equatable {
        var day: DayKey
        var version: Int
        var sessions: Int
    }

    /// Goes through every set of the last weeks, so it runs next to the interface.
    private func calculate() async {
        let day = app.day, sessions = app.store.strength, age = app.store.person.profile.age(on: day)
        let workouts = app.health.records.values.filter { $0.day <= day }.flatMap(\.workouts)
        let result = await Task.detached(priority: .userInitiated) { FitnessMuscles(sessions: sessions, workouts: workouts, age: age, day: day, now: Date()) }.value
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { muscles = result }
    }
}

/// Freshness and weekly sets of all muscles on a day.
struct FitnessMuscles: Equatable, Sendable {
    enum State: Equatable, Sendable { case loading, noSessions, ready }

    var state = State.loading
    var list: [MuscleFreshness] = []
    var weeklySets: [MuscleGroup: Double] = [:]

    init() {}

    init(sessions: [StrengthSession], workouts: [WorkoutRecord], age: Int?, day: DayKey, now: Date) {
        // Today as it is now, a past day as it was in the evening.
        let moment = min(day.end().addingTimeInterval(-60), now)
        let engine = MuscleEngine(strength: StrengthLog(sessions), workouts: workouts, age: age)
        guard engine.hasData(at: moment) else { state = .noSessions; return }
        list = engine.freshness(at: moment)
        weeklySets = engine.weeklySets(endingOn: day, timeZone: .current)
        state = .ready
    }

    subscript(muscle: MuscleGroup) -> MuscleFreshness? { list.first { $0.muscle == muscle } }
}

/// The body in colours, then the big muscles as a list, all of them on request. Tap one, here or there, to see when it was
/// trained and when it is ready again.
private struct FitnessFreshnessCard: View {
    let muscles: FitnessMuscles

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAll = false
    @State private var opened: MuscleGroup?
    /// Chosen on the figure. Its row comes first, so the answer stands right below the finger.
    @State private var picked: MuscleGroup?

    private static let main: [MuscleGroup] = [.chest, .lats, .biceps, .triceps, .quads, .glutes]

    var body: some View {
        HeraCard {
            VStack(alignment: .leading, spacing: Space.medium) {
                HStack(alignment: .top) {
                    Text(LoadInfo.freshness.title).font(.headline).foregroundStyle(Palette.text)
                    Spacer(minLength: 0)
                    FitnessInfoButton(info: .freshness).padding(-10)
                }
                switch muscles.state {
                case .loading: ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 80)
                case .noSessions: noSessions
                case .ready: list
                }
            }
        }
    }

    private var shown: [MuscleFreshness] {
        let list = showsAll ? muscles.list : Self.main.compactMap { muscles[$0] }
        guard let picked, let first = muscles[picked] else { return list }
        return [first] + list.filter { $0.muscle != picked }
    }

    private var states: [MuscleGroup: FreshnessState] {
        Dictionary(muscles.list.map { ($0.muscle, $0.state) }) { first, _ in first }
    }

    private func pick(_ muscle: MuscleGroup) {
        let isOpen = opened == muscle
        withAnimation(reduceMotion ? nil : .snappy) {
            picked = isOpen ? nil : muscle
            opened = isOpen ? nil : muscle
        }
    }

    private func toggle(_ muscle: MuscleGroup) {
        let isOpen = opened == muscle
        withAnimation(reduceMotion ? nil : .snappy) {
            opened = isOpen ? nil : muscle
            if isOpen, picked == muscle { picked = nil }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            BodyFigureView(states: states, selected: opened) { muscle in pick(muscle) }
            FreshnessLegend().padding(.vertical, Space.small)
            ForEach(shown) { muscle in row(muscle) }
            Button { withAnimation(.snappy) { showsAll.toggle() } } label: {
                Label(showsAll ? tr("Show fewer", "Weniger anzeigen") : tr("Show all muscles", "Alle Muskeln anzeigen"), systemImage: showsAll ? "chevron.up" : "chevron.down")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .sensoryFeedback(.selection, trigger: opened)
    }

    private func row(_ muscle: MuscleFreshness) -> some View {
        let isOpen = opened == muscle.muscle
        return Button { toggle(muscle.muscle) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(muscle.muscle.title).font(.subheadline).foregroundStyle(Palette.body)
                    Spacer(minLength: Space.small)
                    Text(muscle.state.title).font(.caption).foregroundStyle(Palette.label)
                    Text(MetricID.strain.text(muscle.freshness * 100)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                        .frame(minWidth: 48, alignment: .trailing)
                }
                SegmentBar(share: muscle.freshness, tint: muscle.state.tint)
                if isOpen { details(muscle) }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Shows when it was trained", "Zeigt, wann er trainiert wurde"))
    }

    private func details(_ muscle: MuscleFreshness) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let last = muscle.lastTrained {
                let day = HeraFormat.relativeDay(DayKey(last), today: DayKey(Date()))
                Text("\(StatSign.last.inline) \(day)").accessibilityLabel(tr("Last trained: \(day)", "Zuletzt trainiert: \(day)"))
            }
            if muscle.hoursUntilRecovered >= 0.5 { ShortText(muscle.text) }
            if let sets = muscles.weeklySets[muscle.muscle] {
                Text(tr("\(HeraFormat.number(sets, decimals: 1)) sets in 7 days: \(WeeklySetsLevel(sets: sets).title)",
                        "\(HeraFormat.number(sets, decimals: 1)) Sätze in 7 Tagen: \(WeeklySetsLevel(sets: sets).title)"))
            }
            if muscle.isCalibrating { Text(tr("Still learning how much this muscle is used to.", "Hera lernt noch, wie viel dieser Muskel gewohnt ist.")) }
        }
        .font(.footnote)
        .foregroundStyle(Palette.label)
        .multilineTextAlignment(.leading)
        .transition(.opacity)
    }

    @ViewBuilder private var noSessions: some View {
        if app.health.isMirror {
            Text(tr("You see how fresh your muscles are on your iPhone.", "Wie frisch deine Muskeln sind, siehst du auf dem iPhone."))
                .font(.subheadline).foregroundStyle(Palette.label)
        } else {
            logFirst
        }
    }

    @ViewBuilder private var logFirst: some View {
        if SiblingApps.knows(.george) { logInGeorge } else {
            // Only for a day before the first sets.
            EmptyHint(symbol: "dumbbell", title: tr("No sets yet", "Noch keine Sätze"),
                      message: tr("From the first workout with sets on, I show which muscles are fresh again.",
                                  "Ab dem ersten Training mit Sätzen zeige ich, welche Muskeln wieder frisch sind."))
        }
    }

    private var logInGeorge: some View {
        EmptyHint(symbol: "dumbbell", title: tr("Log a workout in George", "Trag ein Training in George ein"),
                  message: tr("Then Hera knows which muscles worked and when they are fresh again.", "Dann weiß Hera, welche Muskeln gearbeitet haben und wann sie wieder frisch sind."),
                  actionTitle: tr("Binisoft apps", "Binisoft-Apps")) { app.open(.apps) }
    }
}
