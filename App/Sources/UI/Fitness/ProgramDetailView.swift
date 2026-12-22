import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// One program: what it is, start or progress, the plan week by week, and its rules in plain words.
struct ProgramDetailView: View {
    let key: String

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var board: ProgramBoard?
    /// The day the person picked. nil = the one the program suggests.
    @State private var chosenStart: DayKey?
    @State private var week: Int?
    @State private var isSaving = false

    var body: some View {
        Group {
            if let stored = app.store.program(key) { page(stored) } else { missing }
        }
        .task(id: request) {
            let result = await app.programBoard(request)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { board = result }
        }
    }

    private var today: DayKey { DayKey(Date()) }

    private var request: ProgramBoard.Request {
        let stored = app.store.program(key)
        return .init(stored: stored, start: start(stored), today: today, version: app.health.version)
    }

    private func start(_ stored: StoredProgram?) -> DayKey { chosenStart ?? stored?.program.start.firstDay(from: today) ?? today }

    // MARK: Page

    private func page(_ stored: StoredProgram) -> some View {
        HeraPage(spacing: Space.section) {
            ProgramHeader(stored: stored)
            if stored.isGoingOn {
                ProgramRunCard(stored: stored)
                ProgramTodayCard(stored: stored, notes: board?.notes ?? [])
            } else {
                ProgramStartCard(stored: stored, start: Binding<DayKey> { start(stored) } set: { chosenStart = $0 })
            }
            if let board {
                if let progress = board.progress, !progress.weeks.isEmpty { ProgramProgressSection(progress: progress) }
                if !board.changes.isEmpty { ProgramChangesSection(changes: board.changes) }
                ProgramWeeksSection(program: stored.program, weeks: board.weeks, isPreview: board.progress == nil,
                                    selection: Binding<Int> { week ?? board.currentWeek } set: { week = $0 })
                ProgramMilestonesSection(program: stored.program, milestones: board.progress?.milestones ?? [])
            } else {
                FitnessPlaceholder(height: 260)
            }
            ProgramTargetsSection(program: stored.program)
            ProgramRulesSection(program: stored.program)
            ProgramReadingSection(program: stored.program)
            ProgramSourceSection(stored: stored)
        }
        #if os(iOS)
        // The full name is right below, and too long for the bar.
        .navigationTitle(tr("Program", "Programm"))
        .navigationBarTitleDisplayMode(.inline)
        #else
        .navigationTitle(stored.program.title)
        #endif
        .toolbar { pageButtons(stored) }
        // A new start begins in its own week, not in the one that was open in the preview.
        .onChange(of: stored.run?.start) { week = nil }
        .fileExporter(isPresented: $isSaving, item: ProgramFile(program: stored.program), contentTypes: [.commaSeparatedText], defaultFilename: ProgramFile(program: stored.program).name) { result in
            if case .failure(let error) = result { app.toasts.show(error.localizedDescription, symbol: "exclamationmark.triangle") }
        }
    }

    private var missing: some View {
        HeraPage {
            EmptyHint(symbol: "flag", title: tr("This program is no longer here", "Dieses Programm gibt es nicht mehr"),
                      message: tr("It was deleted. You can start another one any time.", "Es wurde gelöscht. Du kannst jederzeit ein anderes beginnen."),
                      actionTitle: tr("Back", "Zurück"), action: { dismiss() }, hera: .uncertain)
                .padding(.top, Space.section)
        }
        .navigationTitle(tr("Program", "Programm"))
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private func pageButtons(_ stored: StoredProgram) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(stored.isFavourite ? tr("Remove from favourites", "Aus Favoriten entfernen") : tr("Add to favourites", "Zu Favoriten"),
                   systemImage: stored.isFavourite ? "star.fill" : "star") { app.store.setFavourite(!stored.isFavourite, program: stored.program) }
                .sensoryFeedback(.selection, trigger: stored.isFavourite)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu(tr("More", "Mehr"), systemImage: "ellipsis") { menu(stored) }.toolbarMenu()
        }
    }

    @ViewBuilder private func menu(_ stored: StoredProgram) -> some View {
        ShareLink(item: ProgramFile(program: stored.program), preview: SharePreview(stored.program.title)) {
            Label(tr("Share as a file", "Als Datei teilen"), systemImage: "square.and.arrow.up")
        }
        Button(tr("Save as a file", "Als Datei sichern"), systemImage: "folder") { isSaving = true }
        Button(tr("Change it with another AI", "Mit einer anderen KI ändern"), systemImage: "sparkles") {
            app.open(.importData(.prompt(HeraPrompt.training.rawValue)))
        }
        if stored.isGoingOn {
            Divider()
            Button(tr("Start again from day 1", "Wieder bei Tag 1 beginnen"), systemImage: "arrow.counterclockwise") { app.store.start(stored.program, on: today) }
            Button(tr("Stop the program", "Programm beenden"), systemImage: "stop.fill") { app.stopProgram(stored) }
        }
        if !stored.isBuiltIn {
            Divider()
            Button(tr("Delete", "Löschen"), systemImage: "trash", role: .destructive) {
                app.store.deleteProgram(stored.id)
                dismiss()
            }
        }
    }
}

extension AppModel {
    // Every change of a run can be taken back from the message at the bottom.

    func stopProgram(_ stored: StoredProgram) {
        let today = DayKey(Date())
        store.changeRun(stored.id, message: tr("“\(stored.program.title)” stopped", "„\(stored.program.title)“ beendet"), symbol: "stop.fill") { $0.ended = today }
    }

    func pauseProgram(_ stored: StoredProgram, reason: DayMode) {
        let from = firstFreeDay(stored)
        store.changeRun(stored.id, message: from == DayKey(Date()) ? tr("Paused", "Pausiert") : tr("Paused from tomorrow", "Ab morgen pausiert"), symbol: "pause.fill") {
            $0.pause(from: from, reason: reason)
        }
    }

    func skipProgramWeek(_ stored: StoredProgram) {
        let from = firstFreeDay(stored), back = from + 7
        let day = "\(HeraFormat.weekday(back.weekday)), \(HeraFormat.day(back))"
        store.changeRun(stored.id, message: tr("A week off. Back on \(day).", "Eine Woche frei. Weiter am \(day)."), symbol: "calendar.badge.minus") { $0.skipWeek(from: from) }
    }

    func resumeProgram(_ stored: StoredProgram) {
        let today = DayKey(Date())
        store.changeRun(stored.id, message: tr("It goes on today", "Es geht heute weiter"), symbol: "play.fill") { $0.endPause(on: today) }
    }

    /// Today, or tomorrow when something was already ticked off today: that shouldn't get lost in a pause.
    private func firstFreeDay(_ stored: StoredProgram) -> DayKey {
        let today = DayKey(Date())
        return stored.run?.marks.contains { $0.day == today } == true ? today + 1 : today
    }
}
