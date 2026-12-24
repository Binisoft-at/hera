import SwiftUI
import HeraCore

/// What you did on the day: strain against the day's target, every workout, and what is still planned.
struct FitnessTodaySection: View {
    let record: DayRecord

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title, actionTitle: tr("All workouts", "Alle Trainings")) { app.open(.workouts) }
            strainCard
            if !record.workouts.isEmpty { workouts } else if openSessions.isEmpty || record.mode != .normal { nothingYet }
            // What is still planned says by itself that nothing was done yet.
            if !openSessions.isEmpty { planned }
            FitnessScoreRow()
        }
    }

    private var isToday: Bool { record.day == DayKey(Date()) }

    private var title: String {
        if isToday { return tr("Today's activity", "Aktivität heute") }
        return tr("Activity, \(HeraFormat.day(record.day))", "Aktivität, \(HeraFormat.day(record.day))")
    }

    // MARK: Strain

    private var strainCard: some View {
        let target = record.target
        return Button { app.open(.metric(.strain)) } label: {
            HeraCard {
                HStack(spacing: Space.large) {
                    ScoreRing(score: record.strain.score, size: 68, lineWidth: 7, target: target.isPaused ? nil : target.low...max(target.low, target.high))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Strain", "Belastung")).font(.headline).foregroundStyle(Palette.text)
                        Text(target.text(points: record.strain.loadPoints ?? 0)).font(.subheadline).foregroundStyle(Palette.body)
                        if !target.isPaused {
                            Text("\(StatSign.target.inline) \(target.rangeText)")
                                .accessibilityLabel(tr("Target \(HeraFormat.spoken(target.rangeText))", "Ziel \(HeraFormat.spoken(target.rangeText))"))
                                .font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
                        }
                        if isToday, let hint = target.hint(points: record.strain.loadPoints ?? 0, sex: app.store.person.profile.sex) {
                            Text(hint).font(.footnote).foregroundStyle(Palette.label)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
                }
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
    }

    // MARK: Workouts

    private var workouts: some View {
        RowCard {
            VStack(spacing: 0) {
                ForEach(record.workouts) { workout in
                    if workout.id != record.workouts.first?.id { Hairline().padding(.leading, 44) }
                    row(workout)
                }
                if let everyday = record.strain.parts.first(where: \.isEveryday), record.strain.points(of: everyday) >= 1 {
                    Hairline().padding(.leading, 44)
                    everydayRow(everyday)
                }
            }
        }
    }

    private func part(_ workout: WorkoutRecord) -> StrainPart? {
        record.strain.parts.first { $0.workoutID == workout.id }
    }

    private func row(_ workout: WorkoutRecord) -> some View {
        let name = app.workoutName(workout), part = part(workout)
        let entry = WorkoutEntry(workout: workout, name: name, day: record.day)
        return Button { app.open(.workout(workout.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: workout.kind.symbol, tint: ScoreKind.strain.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(ClockTime(workout.start, timeZone: record.timeZone).text + " · " + entry.detail).font(.footnote).foregroundStyle(Palette.label).monospacedDigit()
                    if let part, let note = StrainText.note(for: part) { Text(note).font(.caption).foregroundStyle(Palette.label) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                if let part { share(part) }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func everydayRow(_ part: StrainPart) -> some View {
        HStack(spacing: Space.medium) {
            SymbolBadge(symbol: "figure.walk", tint: Palette.label)
            VStack(alignment: .leading, spacing: 2) {
                Text(StrainText.title(for: part)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                Text(tr("Everything outside your workouts", "Alles außerhalb deiner Trainings")).font(.footnote).foregroundStyle(Palette.label)
            }
            Spacer(minLength: Space.small)
            share(part)
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }

    private func share(_ part: StrainPart) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(HeraFormat.signed(Double(record.strain.points(of: part)))).font(.headline).foregroundStyle(Palette.text).monospacedDigit()
            Text(tr("strain", "Belastung")).font(.caption2).foregroundStyle(Palette.label)
        }
    }

    // MARK: No workout

    private var nothingYet: some View {
        RowCard {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: restSymbol, tint: Palette.label)
                VStack(alignment: .leading, spacing: 2) {
                    Text(restTitle).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(restText).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
        }
        .accessibilityElement(children: .combine)
    }

    private var restSymbol: String { record.mode == .normal ? (isToday ? "circle.dotted" : "zzz") : record.mode.symbol }

    private var restTitle: String {
        if record.mode != .normal { return record.mode.title }
        return isToday ? tr("No workout yet", "Noch kein Training") : tr("Rest day", "Ruhetag")
    }

    private var restText: String {
        if record.mode == .sick { return tr("Rest is the plan. Everything else can wait.", "Ausruhen ist der Plan. Alles andere kann warten.") }
        guard isToday else { return tr("No workout on this day.", "An diesem Tag kein Training.") }
        if !openSessions.isEmpty { return tr("This is planned for today.", "Das ist für heute geplant.") }
        return tr("Nothing is planned. A walk counts too.", "Es ist nichts geplant. Ein Spaziergang zählt auch.")
    }

    // MARK: Plan

    /// Workouts and tests of the running programs that are still open. Everything else of the day is in the programs below.
    private var openSessions: [PlannedItem] {
        guard isToday else { return [] }
        return app.agenda(on: record.day).items.filter { $0.state == .open && isWorkout($0.item) }
    }

    private func isWorkout(_ item: ProgramItem) -> Bool {
        if item.kind == .test { return true }
        guard item.kind == .session, case .activity? = item.activity else { return false }
        return true
    }

    private var planned: some View {
        RowCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Planned for today", "Für heute geplant")).font(.footnote.weight(.medium)).foregroundStyle(Palette.label)
                // The tick has a margin of its own, so its circle starts where the words do.
                ForEach(openSessions) { item in PlanRow(item: item).padding(.leading, -Space.medium) }
            }
        }
    }
}
