import SwiftUI
import HeraCore

/// The Fitness tab: what you did, how much that is for you, and what comes next.
struct FitnessView: View {
    @Environment(AppModel.self) private var app
    @State private var span = FitnessSpan.month
    /// The chosen day was looked up and there is nothing for it.
    @State private var emptyDay: DayKey?
    /// Sections the person switched off, separated by commas. Only a matter of taste, so it stays on this device.
    @AppStorage("fitness.hiddenSections") private var hidden = ""

    var body: some View {
        HeraPage(spacing: Space.section, topOnMac: Space.medium) {
            VStack(spacing: Space.medium) {
                FitnessDayStrip()
                BuddyNote(screen: .fitness)
            }
            if hasNothing { welcome } else { sections }
            if shows(.goals) { FitnessGoalsSection() }
            if shows(.programs) { FitnessProgramsSection() }
            editButton
        }
        .navigationTitle("Fitness")
        .toolbar { pageButtons }
        .refreshable { await app.pulledToRefresh() }
        .animation(.snappy, value: app.health.version)
        .task(id: Lookup(day: app.day, version: app.health.version, isPreparing: app.health.isPreparing)) { await lookUp() }
    }

    private struct Lookup: Equatable {
        var day: DayKey
        var version: Int
        var isPreparing: Bool
    }

    /// A day before the first recording never gets a record, so the grey shapes would stay forever.
    private func lookUp() async {
        let day = app.day
        let isEmpty = await app.health.loadedRecord(day) == nil
        guard !Task.isCancelled, !app.health.isPreparing else { return }
        emptyDay = isEmpty ? day : nil
    }

    @ViewBuilder private var sections: some View {
        if let record = app.health.record(app.day) {
            FitnessTodaySection(record: record)
            if shows(.load) { FitnessLoadSection(record: record) }
        } else if emptyDay == app.day {
            emptyDayCard
        } else {
            VStack(spacing: Space.medium) {
                FitnessPlaceholder(height: 96)
                FitnessPlaceholder(height: 220)
            }
        }
        if shows(.cardio) { FitnessCardioSection(span: $span) }
        if shows(.strength) { FitnessStrengthSection(span: span) }
        if shows(.steps) { FitnessStepsSection() }
    }

    // MARK: Choosing the sections

    private var hiddenParts: Set<String> { Set(hidden.split(separator: ",").map(String.init)) }
    private func shows(_ part: FitnessPart) -> Bool { !hiddenParts.contains(part.rawValue) }

    private func isShown(_ part: FitnessPart) -> Binding<Bool> {
        Binding<Bool> {
            shows(part)
        } set: { isOn in
            var parts = hiddenParts
            if isOn { parts.remove(part.rawValue) } else { parts.insert(part.rawValue) }
            withAnimation(.snappy) { hidden = parts.sorted().joined(separator: ",") }
        }
    }

    private var partToggles: some View {
        ForEach(FitnessPart.allCases) { part in Toggle(part.title, isOn: isShown(part)) }
    }

    private var editButton: some View {
        Menu {
            partToggles
        } label: {
            Label(tr("Edit Fitness", "Fitness anpassen"), systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: Space.smallCorner))
        .tint(Palette.body)
    }

    // MARK: Nothing yet

    private var emptyDayCard: some View {
        HeraCard {
            EmptyHint(symbol: "calendar", title: tr("Nothing recorded", "Nichts aufgezeichnet"),
                      message: tr("There is no data for \(HeraFormat.day(app.day)).", "Für den \(HeraFormat.day(app.day)) gibt es keine Daten."),
                      actionTitle: app.isToday ? nil : tr("Go to today", "Zu heute")) { app.day = DayKey(Date()) }
        }
    }

    /// Everything is read and there is not a single day with something in it.
    private var hasNothing: Bool {
        guard !app.health.isPreparing, !app.health.isCalculating, !app.health.isReadingPast else { return false }
        return app.health.records.values.allSatisfy(\.isEmpty)
    }

    private var welcome: some View {
        HeraCard {
            if app.health.hasBeenAsked {
                EmptyHint(symbol: "figure.run", title: welcomeTitle, message: waitingText, actionTitle: tr("Import my data", "Meine Daten importieren")) {
                    app.open(.importData(.choose))
                }
            } else {
                EmptyHint(symbol: "figure.run", title: welcomeTitle,
                          message: tr("Allow Apple Health, and Hera reads what your watch has already recorded.",
                                      "Erlaube Apple Health, dann liest Hera, was deine Uhr schon aufgezeichnet hat."),
                          actionTitle: tr("Allow Apple Health", "Apple Health erlauben")) { app.open(.welcome) }
            }
        }
    }

    private var welcomeTitle: String { tr("Your workouts will be here", "Hier stehen bald deine Trainings") }

    private var waitingText: String {
        app.health.isMirror ? tr("Open Hera on your iPhone. It sends your days to this Mac.", "Öffne Hera auf deinem iPhone. Es schickt deine Tage an diesen Mac.")
            : tr("As soon as your watch or a sports app records something, it appears here.", "Sobald deine Uhr oder eine Sport-App etwas aufzeichnet, erscheint es hier.")
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var pageButtons: some ToolbarContent {
        #if os(iOS)
        ToolbarItem(placement: .topBarLeading) { calendar }
        WorkSignItem(isShown: app.workSignal.isShown)
        ToolbarItem(placement: .topBarTrailing) { more }
        #else
        ToolbarItem(placement: .navigation) { calendar }
        ToolbarItem(placement: .primaryAction) { more.toolbarMenu() }
        #endif
    }

    private var calendar: some View {
        Button(tr("Choose a day", "Tag wählen"), systemImage: "calendar") { app.open(.dayPicker) }
    }

    private var more: some View {
        Menu(tr("More", "Mehr"), systemImage: "ellipsis") {
            if !app.isToday { Button(tr("Go to today", "Zu heute"), systemImage: "arrow.uturn.backward") { app.day = DayKey(Date()) } }
            Button(tr("All workouts", "Alle Trainings"), systemImage: "list.bullet") { app.open(.workouts) }
            Button(tr("Programs", "Programme"), systemImage: "flag") { app.open(.programs) }
            Button(tr("New goal", "Neues Ziel"), systemImage: "target") { app.open(.goal(key: nil)) }
            Divider()
            Button(tr("What the numbers mean", "Was die Zahlen bedeuten"), systemImage: "questionmark.circle") { app.open(.guide) }
        }
    }
}

/// The parts of the page that can be switched off. The day and what you did on it always stay.
private enum FitnessPart: String, CaseIterable, Identifiable {
    case load, cardio, strength, steps, goals, programs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .load: tr("Training load", "Trainingsbelastung")
        case .cardio: "Cardio"
        case .strength: tr("Strength", "Kraft")
        case .steps: tr("Steps and stairs", "Schritte und Stiegen")
        case .goals: tr("Goals", "Ziele")
        case .programs: tr("Programs", "Programme")
        }
    }
}
