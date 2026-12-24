import SwiftUI
import HeraCore

/// One workout: how hard it was, minute by minute, and what it did to the day and the muscles.
struct WorkoutDetailView: View {
    let id: UUID

    @Environment(AppModel.self) private var app
    @State private var page: Page = .loading

    private enum Page {
        case loading, missing
        case found(WorkoutRecord, DayRecord)
    }

    var body: some View {
        HeraPage(spacing: Space.section) {
            switch page {
            case .loading: MetricPlaceholder()
            case .missing: missing
            case .found(let workout, let record): WorkoutContent(workout: workout, record: record)
            }
        }
        #if os(iOS)
        // The name is right below, large.
        .navigationTitle(tr("Workout", "Training"))
        .navigationBarTitleDisplayMode(.inline)
        #else
        .navigationTitle(title)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("Ask Hera", "Hera fragen"), systemImage: "bubble.left.and.text.bubble.right") { app.open(.buddy(question: question)) }
                    .disabled(!isFound)
            }
        }
        .workSign()
        .task(id: "\(id)|\(app.health.version)") { await load() }
    }

    private var isFound: Bool {
        if case .found = page { return true }
        return false
    }

    private var title: String {
        if case .found(let workout, _) = page { return app.workoutName(workout) }
        return tr("Workout", "Training")
    }

    private var question: String {
        guard case .found(let workout, _) = page else { return tr("What did my workout do?", "Was hat mein Training bewirkt?") }
        let name = app.workoutName(workout), day = HeraFormat.day(DayKey(workout.start))
        return tr("How was my workout \(name) on \(day), and what did it do to my body?",
                  "Wie war mein Training \(name) am \(day), und was hat es mit meinem Körper gemacht?")
    }

    private var missing: some View {
        HeraCard {
            EmptyHint(symbol: "figure.run", title: tr("Workout not found", "Training nicht gefunden"),
                      message: tr("It may have been deleted in Apple Health. I only show workouts that are still there.",
                                  "Vielleicht wurde es in Apple Health gelöscht. Ich zeige nur Trainings, die es dort noch gibt."),
                      actionTitle: tr("Open Fitness", "Fitness öffnen"), action: { app.show(.fitness) }, hera: .uncertain)
        }
    }

    /// The loaded weeks first, then the archive, two months at a time.
    private func load() async {
        if show(in: Array(app.health.records.values)) { return }
        let today = DayKey(Date())
        let oldest = (try? await app.health.archive.healthSpan())?.lowerBound ?? today - 730
        var last = today
        while last >= oldest, !Task.isCancelled {
            if let records = try? await app.health.archive.records(from: last - 59, to: last), show(in: records) { return }
            last = last - 60
        }
        // While the first calculation is running the workout may still appear; `version` starts this again.
        guard !Task.isCancelled, !app.health.isCalculating, app.health.phase == .ready, !isFound else { return }
        page = .missing
    }

    private func show(in records: [DayRecord]) -> Bool {
        for record in records {
            guard let workout = record.workouts.first(where: { $0.id == id }) else { continue }
            page = .found(workout, record)
            return true
        }
        return false
    }
}

private struct WorkoutContent: View {
    let workout: WorkoutRecord
    let record: DayRecord

    @Environment(AppModel.self) private var app
    @State private var pulse: [TimedSample] = []
    @State private var isLoadingPulse = true
    @State private var freshness: [MuscleFreshness] = []

    private var part: StrainPart? { record.strain.parts.first { $0.workoutID == workout.id } }

    private var session: StrengthSession? {
        if let id = workout.georgeSessionID, let known = app.store.strength.first(where: { $0.id == id }) { return known }
        guard workout.kind.isStrength else { return nil }
        return StrengthLog(app.store.strength).session(matching: workout)
    }

    var body: some View {
        let session = session
        VStack(alignment: .leading, spacing: Space.section) {
            header
            MetricPanel(tr("At a glance", "Auf einen Blick")) { StatStrip(stats: facts, minimumWidth: facts.count == 4 ? 130 : 100) }
            strain
            WorkoutPulseCard(workout: workout, samples: pulse, isLoading: isLoadingPulse, anchors: record.strain.anchors, zoneMinutes: part?.zoneMinutes ?? [])
            effort
            recovery
            if let session { WorkoutSetsCard(session: session) }
            WorkoutMusclesCard(worked: WorkedMuscles(workout, session: session, freshness: freshness), end: workout.end)
            source
            MetricFooter()
        }
        .task(id: workout.id) { await loadPulse() }
        .task(id: workout.id) { await loadFreshness() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: Space.large) {
            SymbolBadge(symbol: workout.kind.symbol, tint: ScoreKind.strain.ink, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.workoutName(workout)).font(.title2.weight(.semibold)).foregroundStyle(Palette.text)
                ShortText(when.short, spoken: when.spoken).font(.subheadline).foregroundStyle(Palette.label)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.top, Space.small)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var when: (short: String, spoken: String) {
        let day = HeraFormat.relativeDay(DayKey(workout.start, timeZone: record.timeZone), today: DayKey(Date()))
        let from = ClockTime(workout.start, timeZone: record.timeZone).text, to = ClockTime(workout.end, timeZone: record.timeZone).text
        return ("\(day), \(from)–\(to)", tr("\(day), \(from) to \(to)", "\(day), \(from) bis \(to)"))
    }

    // MARK: Facts

    private var facts: [Stat] {
        var facts = [Stat(.duration, HeraFormat.duration(minutes: workout.activeMinutes), detail: pauses)]
        if let distance = workout.distanceText { facts.append(Stat(.distance, distance)) }
        if let pace = workout.paceText { facts.append(Stat(.pace, pace)) }
        if let energy = workout.activeKcal, energy > 0 { facts.append(Stat(.burned, MetricID.activeEnergy.text(energy))) }
        if let average = workout.averageHeartRate { facts.append(Stat(.average, MetricID.daytimeHeartRate.text(average))) }
        if let highest = workout.peakHeartRate ?? workout.maxHeartRate { facts.append(Stat(.highest, MetricID.daytimeHeartRate.text(highest))) }
        return facts
    }

    /// Only worth a word from two minutes on.
    private var pauses: String? {
        let paused = workout.end.timeIntervalSince(workout.start) / 60 - workout.activeMinutes
        guard paused >= 2 else { return nil }
        let text = HeraFormat.duration(minutes: paused)
        return tr("+ \(text) of breaks", "+ \(text) Pause")
    }

    // MARK: Strain

    @ViewBuilder private var strain: some View {
        if let part {
            MetricPanel(tr("What it added to the day", "Was es dem Tag gebracht hat"), info: LoadInfo.strain.text) {
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Text("+" + HeraFormat.number(Double(record.strain.points(of: part))))
                        .font(.title.weight(.semibold)).fontDesign(.rounded).foregroundStyle(Palette.text).monospacedDigit()
                    if let total = record.strain.score.value {
                        ShortText("/ " + MetricID.strain.text(total), spoken: tr("of \(MetricID.strain.text(total)) strain", "von \(MetricID.strain.text(total)) Belastung")).font(.subheadline).foregroundStyle(Palette.label)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                // The whole track is the day's strain, as the line above says.
                MetricAmountBar(value: part.share, end: max(record.strain.score.value ?? 100, part.share), tint: ScoreKind.strain.ink)
                StatStrip(stats: [
                    Stat(StatSign(symbol: "heart.fill", LocalText("Heart, points", "Herz, Punkte")), HeraFormat.number(part.cardioPoints)),
                    Stat(StatSign(symbol: "dumbbell.fill", LocalText("Muscles, points", "Muskeln, Punkte")), HeraFormat.number(part.muscularPoints)),
                ])
                MetricNote(tr("The closer a day gets to 100%, the more points it takes.", "Je näher ein Tag an 100\u{00A0}% kommt, desto mehr Punkte braucht es."))
                if let note = StrainText.note(for: part) { MetricNote(note) }
                MetricLink(metric: .strain, title: tr("Strain of the day", "Belastung des Tages"), value: MetricID.strain.text(record.strain.score.value))
                    .simultaneousGesture(TapGesture().onEnded { app.day = record.day })
            }
        }
    }

    // MARK: Effort

    @ViewBuilder private var effort: some View {
        if let effort = workout.bestEffort {
            let origin = workout.effort == nil ? tr("Estimated by your watch", "Von deiner Uhr geschätzt") : tr("Your own rating", "Deine eigene Bewertung")
            MetricPanel(tr("Effort", "Anstrengung"), detail: origin) {
                HStack(spacing: Space.medium) {
                    SegmentBar(share: effort / 10, tint: ScoreKind.strain.ink)
                    ShortText(HeraFormat.number(effort) + "/10", spoken: tr("\(HeraFormat.number(effort)) of 10", "\(HeraFormat.number(effort)) von 10"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Heart rate recovery

    /// Apple Health keeps this value per moment, not per workout, so it is named after the day.
    @ViewBuilder private var recovery: some View {
        if let drop = record.values[.heartRateRecovery] {
            let level = HeartRateRecovery.Level(bpm: drop.rounded())
            MetricPanel(LoadInfo.heartRateRecovery.title, detail: tr("Last value of this day", "Letzter Wert dieses Tages"),
                        info: LoadInfo.heartRateRecovery.text) {
                MetricLink(metric: .heartRateRecovery, title: tr("↓ after 1 min", "↓ nach 1 min"),
                           value: MetricID.heartRateRecovery.text(drop), note: level.title,
                           spokenTitle: tr("Drop in the first minute", "Abfall in der ersten Minute"))
            }
        }
    }

    // MARK: Source

    @ViewBuilder private var source: some View {
        if let name = workout.sourceName {
            MetricNote(tr("Recorded with \(name).", "Aufgezeichnet mit \(name).") + georgeText)
        }
    }

    private var georgeText: String {
        guard workout.kind.isStrength, session == nil, SiblingApps.knows(.george) else { return "" }
        return " " + tr("Log your sets in George and I show them here, muscle by muscle.",
                        "Trag deine Sätze in George ein, dann zeige ich sie hier, Muskel für Muskel.")
    }

    // MARK: Loading

    private func loadPulse() async {
        let first = DayKey(workout.start, timeZone: record.timeZone), last = DayKey(workout.end, timeZone: record.timeZone)
        var days: [HealthDay] = []
        for day in DayKey.range(first, max(first, last)) {
            if let health = await app.health.healthDay(day) { days.append(health) }
        }
        guard !Task.isCancelled else { return }
        pulse = workout.heartRate(in: days)
        isLoadingPulse = false
    }

    private func loadFreshness() async {
        let strength = app.store.strength, workouts = app.health.records.values.flatMap(\.workouts) + [workout]
        let age = app.store.person.profile.age(on: record.day), end = workout.end.addingTimeInterval(60)
        let result = await Task.detached(priority: .userInitiated) {
            let unique = Dictionary(workouts.map { ($0.id, $0) }) { first, _ in first }
            return MuscleEngine(strength: StrengthLog(strength), workouts: Array(unique.values), age: age).freshness(at: end)
        }.value
        guard !Task.isCancelled else { return }
        freshness = result
    }
}
