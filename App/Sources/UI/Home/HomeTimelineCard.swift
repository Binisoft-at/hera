import SwiftUI
import HeraCore

/// The day in the order it happened: waking up, coffee, training, what was ticked off, quiet minutes, going to sleep.
struct HomeTimelineCard: View {
    let record: DayRecord

    @Environment(AppModel.self) private var app
    @State private var showsAll = false
    @State private var moments = Moments()

    private static let limit = 5

    /// Times that aren't part of the record and are read from the day's samples.
    private struct Moments {
        var day: DayKey?
        var mindful: [DateInterval] = []
        var mood: [TimedSample] = []
    }

    private struct Trigger: Equatable {
        let day: DayKey
        let version: Int
    }

    var body: some View {
        let line = timeline
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(HomeCard.timeline.title, detail: line.doneCount > 0 ? "\(line.doneCount)" : nil, spokenDetail: count(line))
            HeraCard(padding: 0) {
                if line.events.isEmpty { empty } else { rows(line) }
            }
        }
        .task(id: Trigger(day: record.day, version: app.health.version)) { await readMoments() }
        .onChange(of: record.day) { _, _ in showsAll = false }
    }

    private func readMoments() async {
        let day = record.day, found = await app.health.healthDay(day)
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { moments = Moments(day: day, mindful: found?.mindful ?? [], mood: found?.mood ?? []) }
    }

    private var timeline: DayTimeline {
        let day = record.day, isCurrent = moments.day == day
        let names = Dictionary(record.workouts.map { ($0.id, app.workoutName($0)) }) { first, _ in first }
        var lastMeal: ClockTime?
        if case .time(let clock)? = app.store.journal.answer("lastMeal", on: day)?.value { lastMeal = clock }
        return DayTimeline(record: record, next: app.isToday ? nil : app.health.records[day + 1], mindful: isCurrent ? moments.mindful : [],
                           mood: isCurrent ? moments.mood : [], plan: app.agenda(on: day).items, lastMeal: lastMeal,
                           bedtime: app.isToday ? app.health.tonight.bedtime : nil, names: names, now: Date())
    }

    private func count(_ line: DayTimeline) -> String? {
        switch line.doneCount {
        case 0: nil
        case 1: tr("1 event", "1 Ereignis")
        default: tr("\(line.doneCount) events", "\(line.doneCount) Ereignisse")
        }
    }

    private func rows(_ line: DayTimeline) -> some View {
        let shown = showsAll ? line.events : line.short(Self.limit)
        return VStack(spacing: 0) {
            ForEach(shown) { event in
                TimelineRow(event: event, time: line.timeText(event), isFirst: event.id == shown.first?.id, isLast: event.id == shown.last?.id)
            }
            if line.events.count > Self.limit {
                Hairline().padding(.horizontal, Space.large)
                MoreButton(isOpen: showsAll) { showsAll.toggle() }
            }
        }
        .padding(.top, Space.small)
        .padding(.bottom, line.events.count > Self.limit ? 0 : Space.small)
    }

    private var empty: some View {
        EmptyHint(symbol: "clock", title: tr("Nothing yet", "Noch nichts"),
                  message: tr("Sleep, workouts, coffee and what you tick off will line up here.", "Schlaf, Trainings, Kaffee und was du abhakst, reiht sich hier auf."))
            .padding(.horizontal, Space.large)
    }
}

private struct TimelineRow: View {
    let event: DayEvent
    let time: String
    let isFirst: Bool
    let isLast: Bool

    @Environment(AppModel.self) private var app

    var body: some View {
        Button(action: open) {
            HStack(alignment: .center, spacing: Space.medium) {
                Text(time)
                    .font(.footnote)
                    .foregroundStyle(Palette.label)
                    .monospacedDigit()
                    .frame(minWidth: 42, alignment: .leading)
                badge
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).font(.subheadline.weight(.medium)).foregroundStyle(event.isAhead ? Palette.label : Palette.text)
                    if let detail = event.detail { Text(detail).font(.footnote).foregroundStyle(Palette.label).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                if let value = event.value { Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit() }
            }
            .padding(.horizontal, Space.large)
            .frame(minHeight: 54)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// The symbol on a thin thread that connects the day.
    private var badge: some View {
        SymbolBadge(symbol: event.symbol, tint: event.isAhead ? Palette.label : tint, size: 32)
            .background(Palette.card)
            .background {
                VStack(spacing: 0) {
                    Rectangle().fill(isFirst ? Color.clear : Palette.hairline)
                    Rectangle().fill(isLast ? Color.clear : Palette.hairline)
                }
                .frame(width: 2, height: 54)
            }
    }

    private var tint: Color {
        switch event.kind {
        case .wake: ScoreKind.energy.ink
        case .sleep, .nap, .windDown: ScoreKind.sleep.ink
        case .workout: ScoreKind.strain.ink
        case .caffeine, .meal: ScoreKind.nutrition.ink
        case .mindful: ScoreKind.recovery.ink
        case .mood: ScoreKind.stress.ink
        case .plan: Palette.better
        }
    }

    private func open() {
        switch event.kind {
        case .workout(let id): app.open(.workout(id))
        case .plan(let program): app.open(program.map { AppPlace.program(key: $0) } ?? .programs)
        default: if let metric = event.metric { app.open(.metric(metric)) }
        }
    }
}
