import SwiftUI
import BinisoftKit
import HeraCore

/// The player for a session from a program or the library. The sheet around it brings navigation and the close button.
struct SessionPlayer: View {
    let start: SessionStart
    @Environment(AppModel.self) private var app
    @State private var model: SessionModel?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let model {
                SessionPages(model: model)
            } else if isMissing {
                EmptyHint(symbol: "calendar.badge.exclamationmark", title: tr("This session is gone", "Diese Einheit gibt es nicht mehr"),
                          message: tr("Your plan has changed since then. Open the session again from today's list.", "Dein Plan hat sich inzwischen geändert. Öffne die Einheit noch einmal in der Liste von heute."),
                          hera: .uncertain)
                    .padding(Space.page)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .onAppear(perform: load)
    }

    private func load() {
        guard model == nil, !isMissing else { return }
        switch start {
        case .planned(let id, let day):
            guard let planned = app.agenda(on: day).items.first(where: { $0.id == id }) else { isMissing = true; return }
            model = SessionModel(app: app, item: planned.item, program: app.store.program(planned.program)?.program, planned: planned, day: day)
        case .item(let item):
            // A session from the library speaks with the voice and in the language of its program.
            let program = app.store.programs.first { $0.program.items.contains(item) }?.program
            model = SessionModel(app: app, item: item, program: program, planned: nil, day: DayKey(Date()))
        }
    }
}

private struct SessionPages: View {
    let model: SessionModel

    var body: some View {
        ZStack {
            switch model.page {
            case .intro: SessionIntro(model: model).transition(.opacity)
            case .running: SessionStage(model: model).transition(.opacity)
            case .finished: SessionFinish(model: model).transition(.opacity)
            }
        }
        .animation(.smooth(duration: Motion.gesture), value: model.page)
        .navigationTitle(model.page == .running ? model.item.title : "")
        .inlineNavigationTitle()
        .interactiveDismissDisabled(model.isActive)
        .onDisappear { model.close() }
        .sensoryFeedback(.impact(weight: .medium), trigger: model.stepChanges)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: model.breathChanges)
        .sensoryFeedback(.success, trigger: model.page) { _, new in new == .finished && model.outcome != .tooLittle }
    }
}
