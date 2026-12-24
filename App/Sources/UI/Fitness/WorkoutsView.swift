import SwiftUI
import HeraCore

/// All workouts Hera knows, newest first, by week or month. Filter by kind, or search for a name, an app or a date.
struct WorkoutsView: View {
    @Environment(AppModel.self) private var app
    @State private var entries: [WorkoutEntry] = []
    @State private var phase = Phase.loading
    @State private var kind: ActivityKind?
    @State private var grouping = WorkoutGrouping.week
    @State private var text = ""
    /// A part of the archive couldn't be read.
    @State private var hasGap = false
    @State private var attempt = 0

    private enum Phase { case loading, reading, done }

    var body: some View {
        let found = WorkoutBook.find(entries, kind: kind, text: text)
        let groups = WorkoutBook.groups(found, by: grouping, today: DayKey(Date()))
        ScrollView {
            // Lazy: ten years of workouts are thousands of rows.
            LazyVStack(alignment: .leading, spacing: Space.medium) {
                if !entries.isEmpty { filters }
                if groups.isEmpty { nothing } else { ForEach(groups) { group in card(group) } }
                if phase == .reading, !entries.isEmpty { older }
                if phase == .done, hasGap { gap }
            }
            .padding(.horizontal, Space.page)
            .padding(.bottom, Space.section)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .modifier(DemoScroll())
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle(tr("All workouts", "Alle Trainings"))
        .workSign()
        .searchable(text: $text, prompt: tr("Name, kind or month", "Name, Sportart oder Monat"))
        .task(id: Request(version: app.health.version, attempt: attempt)) { await load() }
        .animation(.snappy, value: grouping)
    }

    // MARK: Filter

    /// nil = all kinds.
    private var kinds: [ActivityKind?] {
        var result: [ActivityKind?] = [nil]
        for kind in WorkoutBook.kinds(entries) { result.append(kind) }
        return result
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            ChipRow(items: kinds, selection: $kind, title: { (item: ActivityKind?) -> String in item?.title ?? tr("All", "Alle") },
                    symbol: { (item: ActivityKind?) -> String? in item?.symbol })
                .scrollClipDisabled()
                .padding(.horizontal, -Space.large)
            Picker(tr("Group by", "Gruppieren"), selection: $grouping) {
                ForEach(WorkoutGrouping.allCases) { item in Text(item.title).tag(item) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 420)
        }
    }

    // MARK: List

    private func card(_ group: WorkoutGroup) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            SectionTitle(group.title, detail: group.summary).padding(.top, Space.small)
            RowCard {
                VStack(spacing: 0) {
                    ForEach(group.entries) { entry in
                        if entry.id != group.entries.first?.id { Hairline().padding(.leading, 44) }
                        WorkoutListRow(entry: entry)
                    }
                }
            }
        }
    }

    private var older: some View {
        HStack(spacing: Space.small) {
            ProgressView().controlSize(.small)
            Text(tr("Reading older workouts", "Ältere Trainings werden gelesen")).font(.footnote).foregroundStyle(Palette.label)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var gap: some View {
        HeraCard {
            EmptyHint(symbol: "arrow.clockwise", title: tr("Some workouts couldn't be read", "Einige Trainings konnten nicht gelesen werden"),
                      message: tr("Nothing is lost. Try it once more.", "Es ist nichts verloren. Versuch es noch einmal."),
                      actionTitle: tr("Read again", "Noch einmal lesen"), action: { attempt += 1 }, hera: entries.isEmpty ? .supportive : nil)
        }
    }

    @ViewBuilder private var nothing: some View {
        if phase != .done, entries.isEmpty {
            FitnessPlaceholder(height: 160)
            FitnessPlaceholder(height: 220)
        } else if entries.isEmpty, hasGap {
            // The card below says what happened.
            EmptyView()
        } else if entries.isEmpty {
            HeraCard {
                EmptyHint(symbol: "figure.run", title: tr("No workouts yet", "Noch keine Trainings"),
                          message: SiblingApps.knows(.george)
                              ? tr("Record one with your watch or in George, and it appears here.", "Zeichne eines mit deiner Uhr oder in George auf, dann erscheint es hier.")
                              : tr("Record one with your watch or a sports app that writes to Apple Health.", "Zeichne eines mit deiner Uhr auf oder mit einer Sport-App, die in Apple Health schreibt."),
                          actionTitle: app.health.hasBeenAsked ? nil : tr("Allow Apple Health", "Apple Health erlauben"), action: { app.open(.welcome) },
                          hera: .encouraging)
            }
        } else {
            HeraCard {
                EmptyHint(symbol: "magnifyingglass", title: tr("Nothing found", "Nichts gefunden"),
                          message: tr("Try another word or another kind of sport.", "Versuch ein anderes Wort oder eine andere Sportart."),
                          actionTitle: tr("Show all", "Alle anzeigen")) { reset() }
            }
        }
    }

    private func reset() {
        withAnimation(.snappy) {
            text = ""
            kind = nil
        }
    }

    // MARK: Reading

    private struct Request: Equatable {
        var version: Int
        var attempt: Int
    }

    /// Newest first in steps, so the first page is there at once. The small memory of each day is enough on the iPhone;
    /// the Mac only has the full days, so its steps are shorter.
    private func load() async {
        guard app.health.phase == .ready else { return }
        let today = DayKey(Date()), archive = app.health.archive
        let start = app.health.span?.lowerBound ?? app.health[.strain].first ?? today - 60
        var all: [UUID: WorkoutEntry] = [:]
        func add(_ day: DayKey, _ workouts: [WorkoutRecord]) {
            for workout in workouts { all[workout.id] = WorkoutEntry(workout: workout, name: app.workoutName(workout), day: day) }
        }
        for record in app.health.records.values { add(record.day, record.workouts) }
        // A refresh keeps the older rows on the screen until they are read again.
        if phase == .loading { show(all) }
        phase = .reading
        let length = app.health.isMirror ? 60 : 366
        var last = today, failed = false
        while last >= start {
            let first = max(start, last - (length - 1))
            if let memories = try? await archive.memories(from: first, to: last), !memories.isEmpty {
                for memory in memories { add(memory.day, memory.workouts) }
            } else if let records = try? await archive.records(from: first, to: last) {
                for record in records { add(record.day, record.workouts) }
            } else {
                failed = true
            }
            guard !Task.isCancelled else { return }
            if all.count > entries.count { show(all) }
            last = first - 1
        }
        show(all)
        hasGap = failed
        phase = .done
    }

    private func show(_ all: [UUID: WorkoutEntry]) {
        entries = all.values.sorted { $0.workout.start > $1.workout.start }
    }
}

/// One workout in the list: what, when, how long. Opens its page.
struct WorkoutListRow: View {
    let entry: WorkoutEntry

    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.workout(entry.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: entry.workout.kind.symbol, tint: ScoreKind.strain.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(entry.detail).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(when).font(.footnote).foregroundStyle(Palette.body)
                    if let rate = entry.workout.averageHeartRate {
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill").imageScale(.small).accessibilityHidden(true)
                            Text(MetricID.restingHeartRate.text(rate))
                        }
                        .font(.caption)
                        .foregroundStyle(Palette.label)
                    }
                }
                .multilineTextAlignment(.trailing)
            }
            // Room above and below when the second line needs two.
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// "Today", "Yesterday", or a short date with its weekday: the same form for every row of a week. The group above has the month and the year.
    private var when: String {
        let today = DayKey(Date())
        guard today - entry.day > 1 else { return HeraFormat.relativeDay(entry.day, today: today) }
        let month = HeraFormat.month(entry.day.month).prefix(3)
        return HeraFormat.shortWeekday(entry.day.weekday) + ",\u{00A0}" + tr("\(entry.day.dayOfMonth)\u{00A0}\(month)", "\(entry.day.dayOfMonth).\(entry.day.month).")
    }
}
