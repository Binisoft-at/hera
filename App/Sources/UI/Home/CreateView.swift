import SwiftUI
import BinisoftKit
import HeraCore

/// The "+" page: everything you can add to Hera, in one place. Daily things are big, rarer ones follow as a list.
struct CreateView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HeraPage(spacing: Space.section) {
            VStack(spacing: Space.medium) {
                LazyVGrid(columns: HomeGrid.columns(typeSize), spacing: Space.medium) {
                    tile(checkIn)
                    tile(Entry(.newMeasurement(nil), tr("Measurement", "Messwert"), tr("Weight, blood pressure", "Gewicht oder Blutdruck"), "ruler.fill", ScoreKind.recovery.ink))
                    tile(Entry(.labScan, tr("Lab report", "Laborbefund"), tr("Photo or PDF", "Foto oder PDF"), "testtube.2", ScoreKind.stress.ink))
                    NavigationLink { StartSessionView() } label: {
                        TileLabel(title: tr("Start a session", "Einheit starten"), text: tr("Breathing, movement", "Atmen oder Bewegung"), symbol: "play.fill", tint: ScoreKind.strain.ink)
                    }
                    .pressable()
                }
                ask
            }
            .padding(.top, Space.small)
            section(tr("Plan something", "Etwas vornehmen"), plans)
            section(tr("Make it yours", "Für dich anpassen"), own)
        }
        .navigationTitle(tr("What would you like to add?", "Was möchtest du hinzufügen?"))
        .inlineNavigationTitle()
    }

    private struct Entry: Identifiable {
        let place: AppPlace
        let title: String
        let text: String
        let symbol: String
        let tint: Color
        var id: AppPlace { place }

        init(_ place: AppPlace, _ title: String, _ text: String, _ symbol: String, _ tint: Color) {
            self.place = place
            self.title = title
            self.text = text
            self.symbol = symbol
            self.tint = tint
        }
    }

    // MARK: Tiles

    /// Opens the check-in while it is missing, afterwards the questions of the day.
    private var checkIn: Entry {
        let hasCheckIn = app.store.notes[DayKey(Date())]?.checkIn.mean != nil
        let open = app.openQuestions(on: app.journalToday)
        let text = !hasCheckIn ? tr("How do you feel today?", "Wie geht's dir heute?")
            : open == 0 ? tr("All answered today", "Heute alles beantwortet")
            : open == 1 ? tr("1 question open", "1 Frage offen") : tr("\(open) questions open", "\(open) Fragen offen")
        return Entry(.checkIn, hasCheckIn ? "Journal" : tr("Check-in", "Check-in"), text, hasCheckIn ? "book.fill" : "sun.horizon.fill", ScoreKind.energy.ink)
    }

    private func tile(_ entry: Entry) -> some View {
        Button { open(entry) } label: { TileLabel(title: entry.title, text: entry.text, symbol: entry.symbol, tint: entry.tint) }
            .pressable()
    }

    private func open(_ entry: Entry) {
        if entry.place == .checkIn, app.store.notes[DayKey(Date())]?.checkIn.mean != nil {
            app.day = app.journalToday
            app.sheet = nil
            app.show(.journal)
        } else {
            app.open(entry.place)
        }
    }

    private var ask: some View {
        Button { app.open(.buddy(question: nil)) } label: {
            HeraCard {
                HStack(spacing: Space.medium) {
                    SymbolBadge(symbol: "bubble.left.and.text.bubble.right", size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Ask Hera", "Frag Hera")).font(.headline).foregroundStyle(Palette.text)
                        Text(tr("About your numbers and your day", "Zu deinen Werten und deinem Tag")).font(.footnote).foregroundStyle(Palette.label)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Space.small)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
                }
            }
        }
        .pressable()
    }

    // MARK: Lists

    private var plans: [Entry] {
        [
            Entry(.programs, tr("Program", "Programm"), tr("Two to twelve weeks, day by day", "Zwei bis zwölf Wochen, Tag für Tag"), "flag.fill", ScoreKind.strain.ink),
            Entry(.goal(key: nil), tr("Goal", "Ziel"), tr("A number you want to reach", "Ein Wert, den du erreichen willst"), "target", ScoreKind.recovery.ink),
            Entry(.experiment(key: nil), tr("Experiment", "Experiment"), tr("See what goes together with your good days", "Sieh, was mit deinen guten Tagen zusammenhängt"), "flask.fill", ScoreKind.stress.ink),
        ]
    }

    private var own: [Entry] {
        [
            Entry(.invite, tr("Invite somebody", "Jemanden einladen"), tr("Show each other a few numbers", "Zeigt euch ein paar Werte"), "person.badge.plus", ScoreKind.sleep.ink),
            Entry(.journalFactor(id: nil), tr("Own question", "Eigene Frage"), tr("For your journal", "Für dein Journal"), "questionmark.bubble.fill", ScoreKind.energy.ink),
            Entry(.metricGroup(nil), tr("Metric group", "Messwert-Gruppe"), tr("Your own collection of numbers", "Deine eigene Sammlung von Werten"), "square.grid.2x2.fill", ScoreKind.nutrition.ink),
            Entry(.importData(.choose), tr("Bring it from another AI", "Aus einer anderen KI holen"), tr("Programs, goals and habits from ChatGPT, Claude and others", "Programme, Ziele und Gewohnheiten aus ChatGPT, Claude und anderen"),
                  "square.and.arrow.down.fill", ScoreKind.sleep.ink),
        ]
    }

    private func section(_ title: String, _ entries: [Entry]) -> some View {
        HomeSection(title: title) {
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(entries) { entry in
                        if entry.id != entries.first?.id { Hairline().padding(.leading, 60) }
                        row(entry)
                    }
                }
            }
        }
    }

    private func row(_ entry: Entry) -> some View {
        Button { open(entry) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: entry.symbol, tint: entry.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(.body).foregroundStyle(Palette.text)
                    Text(entry.text).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct TileLabel: View {
    let title: String
    let text: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SymbolBadge(symbol: symbol, tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Palette.text)
                Text(text).font(.footnote).foregroundStyle(Palette.label)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.large)
        // As high as its neighbour when that one needs two lines. Low enough that the half open page shows that a list follows.
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.card, in: .rect(cornerRadius: Space.corner, style: .continuous))
    }
}

// MARK: Start a session

/// Sessions that can start right now: what the plan has for today, the own ones and short ones from Hera's programs.
struct StartSessionView: View {
    @Environment(AppModel.self) private var app
    @State private var library: [ProgramItem]?

    var body: some View {
        HeraPage(spacing: Space.section) {
            if !planned.isEmpty { section(tr("Planned for today", "Für heute geplant"), planned.map { Choice(planned: $0) }) }
            if !own.isEmpty { section(tr("Your sessions", "Deine Einheiten"), own.map { Choice(item: $0) }) }
            if let library {
                section(tr("Calm and breathing", "Ruhe und Atmen"), library.filter(\.isCalm).map { Choice(item: $0) })
                section(tr("Movement", "Bewegung"), library.filter { !$0.isCalm }.map { Choice(item: $0) })
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .navigationTitle(tr("Start a session", "Einheit starten"))
        .inlineNavigationTitle()
        .task { if library == nil { library = await Self.builtIn(german: HeraLanguage.isGerman) } }
    }

    private struct Choice: Identifiable {
        let id: String
        let item: ProgramItem
        let start: SessionStart

        init(planned: PlannedItem) {
            id = planned.id
            item = planned.item
            start = .planned(id: planned.id, day: planned.day)
        }

        init(item: ProgramItem) {
            id = item.key
            self.item = item
            start = .item(item)
        }
    }

    private var planned: [PlannedItem] {
        app.agenda(on: DayKey(Date())).items.filter { $0.item.kind == .session && ($0.state == .open || $0.state == .partly) }
    }

    private var own: [ProgramItem] {
        var seen: Set<String> = []
        return app.store.sessions.map(\.content).filter { seen.insert($0.key).inserted }
    }

    /// Every session of the built-in programs once. Reading the files takes a moment, so it happens in the background.
    private static func builtIn(german: Bool) async -> [ProgramItem] {
        await Task.detached(priority: .userInitiated) {
            let order: [BuiltInProgram] = [.stressDown, .betterSleep, .morningLight, .strength, .moveMore, .zone2, .norwegian]
            var seen: Set<String> = [], result: [ProgramItem] = []
            for item in order.compactMap({ $0.program(german: german) }).flatMap(\.items) where item.kind == .session {
                if seen.insert(item.key).inserted { result.append(item) }
            }
            return result
        }.value
    }

    @ViewBuilder private func section(_ title: String, _ choices: [Choice]) -> some View {
        if !choices.isEmpty {
            HomeSection(title: title) {
                HeraCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(choices) { choice in
                            if choice.id != choices.first?.id { Hairline().padding(.leading, 60) }
                            row(choice)
                        }
                    }
                }
            }
        }
    }

    private func row(_ choice: Choice) -> some View {
        Button { app.open(.session(choice.start)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: choice.item.symbol, tint: choice.item.isCalm ? ScoreKind.stress.ink : ScoreKind.strain.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.item.title).font(.body).foregroundStyle(Palette.text)
                    if let text = detail(choice.item) { Text(text).font(.footnote).foregroundStyle(Palette.label).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.small)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func detail(_ item: ProgramItem) -> String? {
        let time = item.plannedSeconds.map { HeraFormat.duration(minutes: max(1, $0 / 60)) }
        let parts = [time, item.text.isEmpty ? nil : item.text].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension ProgramItem {
    /// Sessions for the mind: breathing, listening, winding down.
    var isCalm: Bool {
        switch activity {
        case .breathing?, .meditation?, .audio?, .routine?, .reading?: true
        default: false
        }
    }
}
