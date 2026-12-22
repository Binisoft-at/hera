import SwiftUI
import SwiftData
import BinisoftKit
import HeraCore

/// The interactive tour: the real app on a throwaway store with a made-up person, and the coach card on top. Each step
/// watches the page and ticks itself off once you've done what it describes.
struct TourView: View {
    let startAt: String?
    /// The real app's model: its menu commands are pointed at the practice page meanwhile.
    let host: AppModel
    let onFinish: () -> Void

    @State private var practice: AppModel?

    var body: some View {
        Group {
            if let practice {
                PracticePage(steps: steps, startAt: startAt ?? host.launch.tourStep, onFinish: onFinish)
                    .environment(practice)
                    // The tour explains her, so she is there even when the person has it quiet otherwise.
                    .environment(\.buddyPresence, practice.buddy.presence)
                    .modelContainer(practice.container)
                    .modifier(AppChrome(app: practice))
                    .tint(Palette.accent)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.background)
            }
        }
        .task {
            guard practice == nil else { return }
            let model = AppModel(container: Persistence.practiceStore(), mode: .demo, isSandbox: true)
            practice = model
            host.tourModel = model
            await model.start()
        }
        .onDisappear { host.tourModel = nil }
    }

    /// Everything the first time and on replay, otherwise only what is new.
    private var steps: [TourStep<HeraTourSnapshot>] {
        let catalog = HeraTour.catalog(), offered = TourSchedule().stepsToOffer(catalog)
        return offered.isEmpty ? catalog.allSteps : offered
    }
}

private struct PracticePage: View {
    let steps: [TourStep<HeraTourSnapshot>]
    let startAt: String?
    let onFinish: () -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        MainPages()
            // She is in the bubble above the page, and nobody sees two of her. What she says on the pages stays.
            .environment(\.buddyPresence, .quiet)
            .modifier(TourGuide(steps: steps, snapshot: snapshot, startAt: startAt, onClose: onFinish))
    }

    private var snapshot: HeraTourSnapshot {
        var snapshot = HeraTourSnapshot()
        let today = DayKey(Date()), store = app.store
        snapshot.day = app.day.number
        snapshot.tab = app.tab.rawValue
        snapshot.openMetrics = app.paths.values.joined().count(where: \.isMetric)
        snapshot.checkInAnswers = store.notes[today].map { note in [note.checkIn.energy, note.checkIn.body, note.checkIn.mood].compactMap { $0 }.count } ?? 0
        snapshot.journalAnswers = store.answers.count
        snapshot.runningPrograms = store.programs.count(where: \.isGoingOn)
        snapshot.favourites = store.layout.favourites.map(\.rawValue)
        switch app.sheet {
        case .create?: snapshot.isCreateOpen = true
        case .importData?: snapshot.isImportOpen = true
        case .buddy?: snapshot.isBuddyOpen = true
        case .settings?: snapshot.isSettingsOpen = true
        default: break
        }
        return snapshot
    }
}
