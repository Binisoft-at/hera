import SwiftUI
import HeraCore

/// Sets, lifted weight and how fresh each muscle is. The sets come from George; without him Hera can't know them.
struct FitnessStrengthSection: View {
    let span: FitnessSpan

    @Environment(AppModel.self) private var app
    @State private var muscles = FitnessMuscles()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Strength", "Kraft"), detail: tr("Sets and weights from George", "Sätze und Gewichte aus George"))
            if hasSets {
                FitnessGrid {
                    FitnessTotalCard(metric: .hardSets, span: span, title: tr("Total sets", "Sätze gesamt"))
                    FitnessTotalCard(metric: .liftedVolume, span: span, title: tr("Total volume", "Volumen gesamt"))
                }
            }
            FitnessFreshnessCard(muscles: muscles)
        }
        .task(id: Request(day: app.day, version: app.health.version, sessions: app.store.strength.count)) { await calculate() }
    }

    private var hasSets: Bool { !app.health[.hardSets].isEmpty || !app.health[.liftedVolume].isEmpty }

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

/// The big muscles first, all of them on request. Tap one to see when it was trained and when it is ready again.
private struct FitnessFreshnessCard: View {
    let muscles: FitnessMuscles

    @Environment(AppModel.self) private var app
    @State private var showsAll = false
    @State private var opened: MuscleGroup?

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
        guard !showsAll else { return muscles.list }
        return Self.main.compactMap { muscles[$0] }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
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
    }

    private func row(_ muscle: MuscleFreshness) -> some View {
        let isOpen = opened == muscle.muscle
        return Button { withAnimation(.snappy) { opened = isOpen ? nil : muscle.muscle } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(muscle.muscle.title).font(.subheadline).foregroundStyle(Palette.body)
                    Spacer(minLength: Space.small)
                    Text(muscle.state.title).font(.caption).foregroundStyle(Palette.label)
                    Text(MetricID.strain.text(muscle.freshness * 100)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                        .frame(minWidth: 48, alignment: .trailing)
                }
                SegmentBar(share: muscle.freshness, tint: tint(muscle.state))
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

    private func tint(_ state: FreshnessState) -> Color {
        switch state {
        case .recovered: Palette.better
        case .recovering: ScoreKind.energy.gradient[1]
        case .depleted: ScoreKind.strain.gradient[1]
        }
    }

    private func details(_ muscle: MuscleFreshness) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let last = muscle.lastTrained {
                Text(tr("Last trained: \(HeraFormat.relativeDay(DayKey(last), today: DayKey(Date())))", "Zuletzt trainiert: \(HeraFormat.relativeDay(DayKey(last), today: DayKey(Date())))"))
            }
            if muscle.hoursUntilRecovered >= 0.5 { Text(muscle.text) }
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

    private var logFirst: some View {
        EmptyHint(symbol: "dumbbell", title: tr("Log a workout in George", "Trag ein Training in George ein"),
                  message: tr("Then Hera knows which muscles worked and when they are fresh again.", "Dann weiß Hera, welche Muskeln gearbeitet haben und wann sie wieder frisch sind."),
                  actionTitle: tr("Binisoft apps", "Binisoft-Apps")) { app.open(.apps) }
    }
}
