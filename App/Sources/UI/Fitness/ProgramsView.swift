import SwiftUI
import HeraCore

/// The library: what is running, favourites, everything by category, own programs, and new ones made by another AI.
struct ProgramsView: View {
    @Environment(AppModel.self) private var app
    @State private var category: ProgramCategory?

    var body: some View {
        HeraPage(spacing: Space.section) {
            BuddyNote(screen: .programs)
            if !running.isEmpty { runningPart }
            if !favourites.isEmpty { favouritePart }
            library
            OwnSessionsSection()
            if !over.isEmpty { overPart }
            ProgramMakerSection()
        }
        .navigationTitle(tr("Programs", "Programme"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tr("Import", "Importieren"), systemImage: "square.and.arrow.down") { app.open(.importData(.choose)) }
            }
        }
        .animation(.snappy, value: app.store.programs)
        .animation(.snappy, value: category)
    }

    // MARK: Sorted

    private var running: [StoredProgram] { app.store.programs.filter(\.isGoingOn) }
    private var over: [StoredProgram] { app.store.programs.filter(\.isOver) }
    private var idle: [StoredProgram] { app.store.programs.filter { !$0.isGoingOn } }
    private var favourites: [StoredProgram] { idle.filter(\.isFavourite) }
    private var own: [StoredProgram] { idle.filter { !$0.isBuiltIn } }

    /// nil = everything. Only categories that have a program.
    private var categories: [ProgramCategory?] {
        let known = Set(idle.map(\.category))
        var result: [ProgramCategory?] = [nil]
        for item in ProgramCategory.allCases where known.contains(item) { result.append(item) }
        return result
    }

    private func fits(_ stored: StoredProgram) -> Bool { category == nil || stored.category == category }

    // MARK: Parts

    private var runningPart: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Running", "Läuft gerade"), detail: todayText)
            ForEach(running) { stored in ProgramRunningCard(stored: stored) }
        }
    }

    private var todayText: String? {
        let agenda = app.agenda(on: DayKey(Date()))
        guard !agenda.counted.isEmpty else { return nil }
        return tr("\(agenda.doneCount) of \(agenda.counted.count) done today", "\(agenda.doneCount) von \(agenda.counted.count) heute erledigt")
    }

    private var favouritePart: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Favourites", "Favoriten"))
            grid(favourites)
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Library", "Bibliothek"))
            ChipRow(items: categories, selection: $category, title: { (item: ProgramCategory?) -> String in item?.title ?? tr("All", "Alle") },
                    symbol: { (item: ProgramCategory?) -> String? in item?.symbol })
                .padding(.horizontal, -Space.large)
            let shown = idle.filter { $0.isBuiltIn && fits($0) }
            if !shown.isEmpty { grid(shown) }
            ownPart
        }
    }

    @ViewBuilder private var ownPart: some View {
        let shown = own.filter(fits)
        if !shown.isEmpty {
            SectionTitle(tr("Your own", "Deine eigenen"), detail: tr("Imported or changed by you", "Importiert oder von dir geändert")).padding(.top, Space.medium)
            grid(shown)
        } else if own.isEmpty, category == nil {
            HeraCard {
                EmptyHint(symbol: "square.and.pencil", title: tr("No own programs yet", "Noch keine eigenen Programme"),
                          message: tr("Let another AI write one for you. Hera gives you the text to copy.", "Lass dir eines von einer anderen KI schreiben. Hera gibt dir den Text zum Kopieren."),
                          actionTitle: tr("Make a program", "Programm erstellen")) { app.open(.importData(.prompt(HeraPrompt.training.rawValue))) }
            }
        }
    }

    private var overPart: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Done before", "Schon gemacht"))
            HeraCard(padding: Space.medium) {
                VStack(spacing: 0) {
                    ForEach(over) { stored in
                        if stored.id != over.first?.id { Hairline().padding(.leading, 44) }
                        overRow(stored)
                    }
                }
            }
        }
    }

    private func overRow(_ stored: StoredProgram) -> some View {
        Button { app.open(.program(key: stored.id)) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: "checkmark", tint: Palette.better)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stored.program.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    if let active = stored.active { Text(active.stateText(today: DayKey(Date()))).font(.footnote).foregroundStyle(Palette.label) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func grid(_ programs: [StoredProgram]) -> some View {
        FitnessGrid(minimum: 300) {
            ForEach(programs) { stored in ProgramLibraryCard(stored: stored) }
        }
    }
}

/// A program that can be started: what it is about, how long it takes, and a star.
struct ProgramLibraryCard: View {
    let stored: StoredProgram

    @Environment(AppModel.self) private var app

    var body: some View {
        Button { app.open(.program(key: stored.id)) } label: {
            HeraCard {
                VStack(alignment: .leading, spacing: Space.small) {
                    HStack(alignment: .top, spacing: Space.medium) {
                        SymbolBadge(symbol: stored.category.symbol, tint: stored.category.tint, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stored.program.title).font(.headline).foregroundStyle(Palette.text)
                            Text(stored.category.title + " · " + stored.program.lengthText).font(.footnote).foregroundStyle(Palette.label)
                        }
                        // Room for the star, which is a button of its own.
                        .padding(.trailing, 36)
                    }
                    if !stored.program.summary.isEmpty {
                        Text(stored.program.summary).font(.subheadline).foregroundStyle(Palette.body).lineLimit(3)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .pressable()
        .accessibilityElement(children: .combine)
        .overlay(alignment: .topTrailing) { star.padding(6) }
        .contextMenu {
            Button(starTitle, systemImage: stored.isFavourite ? "star.slash" : "star") { toggle() }
            if !stored.isBuiltIn { Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) { app.store.deleteProgram(stored.id) } }
        }
    }

    private var star: some View {
        Button(action: toggle) {
            Image(systemName: stored.isFavourite ? "star.fill" : "star")
                .foregroundStyle(stored.isFavourite ? ScoreKind.energy.ink : Palette.label)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: stored.isFavourite)
        .accessibilityLabel(starTitle)
    }

    private var starTitle: String { stored.isFavourite ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Add to favourites", "Zu Favoriten") }
    private func toggle() { app.store.setFavourite(!stored.isFavourite, program: stored.program) }
}

/// Three ways to a new program: a text for another AI, or a file somebody sent.
private struct ProgramMakerSection: View {
    @Environment(AppModel.self) private var app

    private static let prompts: [HeraPrompt] = [.training, .sleep, .habits]

    private func symbol(_ prompt: HeraPrompt) -> String {
        switch prompt {
        case .training: "figure.run"
        case .sleep: "moon.fill"
        case .habits: "checkmark.circle"
        default: "sparkles"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(tr("Made by another AI", "Von einer anderen KI erstellen lassen"),
                         detail: tr("Copy the text, ask ChatGPT, Claude or Gemini, and bring the answer back.", "Text kopieren, ChatGPT, Claude oder Gemini fragen, Antwort zurückbringen."))
            HeraCard(padding: Space.medium) {
                VStack(spacing: 0) {
                    ForEach(Self.prompts) { prompt in
                        row(prompt.title, prompt.summary, symbol(prompt)) { app.open(.importData(.prompt(prompt.rawValue))) }
                        Hairline().padding(.leading, 44)
                    }
                    row(tr("I have a file", "Ich habe eine Datei"), tr("Open a program somebody sent you.", "Öffne ein Programm, das dir jemand geschickt hat."), "square.and.arrow.down") {
                        app.open(.importData(.choose))
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
                    Text(detail).font(.footnote).foregroundStyle(Palette.label).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
