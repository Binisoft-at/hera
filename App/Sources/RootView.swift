import SwiftUI
import Accessibility
import SwiftData
import BinisoftKit
import HeraCore

/// iPhone and iPad: tab bar (a sidebar on iPad) with the buddy's bar above it. Mac: split view.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        MainPages()
            .modifier(AppChrome(app: app))
            .modifier(TourPresenter(app: app))
            #if os(iOS)
            .testNotesButton(app)
            #endif
            .onOpenURL { url in app.open(url) }
            .task {
                // Exported ones go after a while, also when nobody opens the list.
                app.testNotes.load()
                // The Welcome once after install, then the tour, and "What's new" after updates.
                try? await Task.sleep(for: .milliseconds(900))
                await app.offerIntroduction()
            }
    }
}

/// The whole app without its sheets. The tour shows the same pages on its practice store.
struct MainPages: View {
    var body: some View {
        Group {
            #if os(macOS)
            MacPages()
            #else
            PhonePages()
            #endif
        }
        .background { WorkWatcher() }
    }
}

/// A tab with everything that can be opened on top of it.
struct TabPage: View {
    let tab: HeraTab
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack(path: app.path(of: tab)) {
            Group {
                switch tab {
                case .home, .add: HomeView()
                case .journal: JournalView()
                case .fitness: FitnessView()
                case .biology: BiologyView()
                }
            }
            .navigationDestination(for: AppPlace.self) { place in
                PlacePage(place: place)
                    .titleColour(isInSheet: app.isSandbox)
                    #if os(macOS)
                    // There the bar belongs to the page that is open.
                    .toolbar {
                        WorkSignItem(isShown: app.workSignal.isShown)
                        if !app.isSandbox { NotesToolbarButton() }
                    }
                    #endif
            }
            // Only the tour shows these pages in a sheet.
            .titleColour(isInSheet: app.isSandbox)
        }
    }
}

/// Every place of the app and the view that shows it.
struct PlacePage: View {
    let place: AppPlace

    var body: some View {
        switch place {
        case .metric(let metric): MetricDetailView(metric: metric)
        case .allMetrics: AllMetricsView()
        case .programs: ProgramsView()
        case .startSession: StartSessionView()
        case .program(let key): ProgramDetailView(key: key)
        case .biomarkers: BiomarkersView()
        case .biomarker(let id): BiomarkerDetailView(id: id)
        case .contributor(let page, let pages): ContributorView(page: page, among: pages)
        case .labReport(let id): LabReportView(id: id)
        case .confidence: ConfidenceView()
        case .workout(let id): WorkoutDetailView(id: id)
        case .workouts: WorkoutsView()
        case .insights: InsightsView()
        case .apps: AppsView()
        case .guide: GuideView()
        case .guideTopic(let topic): GuideTopicPage(topic: topic)
        case .healthPart(let part): HealthPartPage(part: part)
        case .circle: CircleView()
        case .friend(let id): FriendView(id: id)
        case .profile: ProfileView()
        case .create: CreateView()
        case .buddy(let question, let isNew): BuddyChatView(question: question, isNew: isNew)
        case .importData(let start): ImportView(start: start)
        case .settings: SettingsView()
        case .checkIn: CheckInView()
        case .dayPicker: DayPickerView()
        case .newMeasurement(let metric): MeasurementEditor(metric: metric)
        case .journalFactor(let id): FactorEditor(id: id)
        case .journalSetup: JournalSetupView()
        case .goal(let key): GoalEditor(key: key)
        case .experiment(let key): ExperimentEditor(key: key)
        case .session(let start): SessionPlayer(start: start)
        case .labScan: LabScanView()
        case .questionnaire: QuestionnaireView()
        case .arrangeHome: ArrangeHomeView()
        case .metricGroup(let id): MetricGroupEditor(id: id)
        case .welcome: WelcomeView()
        case .invite: InviteView()
        case .letter(let data): LetterView(data: data).id(data)
        case .circleChoice(let id): CircleChoiceEditor(id: id)
        case .sleepNote(let day): SleepNoteSheet(day: day)
        #if DEBUG
        case .demoCharts: DemoCharts()
        #endif
        #if DEBUG && os(iOS)
        case .demoWidgets: DemoWidgets()
        #endif
        }
    }
}

#if os(iOS)
private struct PhonePages: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            ForEach(HeraTab.pages, id: \.self) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) { TabPage(tab: tab) }
            }
            // Its own round button next to the tabs, like Bevel's "+". Choosing it opens the create page.
            Tab(HeraTab.add.title, systemImage: HeraTab.add.symbol, value: HeraTab.add, role: .search) { Color.clear }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory { AskHeraBar() }
        .buddyOverlay()
    }
}
#endif

#if os(macOS)
private struct MacPages: View {
    /// A row of the sidebar: one of the four tabs, or a page with a row of its own.
    private enum Row: Hashable {
        case tab(HeraTab)
        case page(AppPlace)
    }

    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Row?> { selected } set: { choose($0) }) {
                Section {
                    ForEach(HeraTab.pages, id: \.self) { tab in Label(tab.title, systemImage: tab.symbol).tag(Row.tab(tab)) }
                }
                Section {
                    row(tr("All metrics", "Alle Messwerte"), "square.grid.2x2", .allMetrics)
                    row(tr("Programs", "Programme"), "flag", .programs)
                    row(tr("Lab values", "Laborwerte"), "testtube.2", .biomarkers)
                    row(tr("Patterns", "Muster"), "point.3.connected.trianglepath.dotted", .insights)
                    if !SiblingApps.known.isEmpty { row(tr("Binisoft apps", "Binisoft-Apps"), "square.stack.3d.up", .apps) }
                    row(tr("What the numbers mean", "Was die Zahlen bedeuten"), "questionmark.circle", .guide)
                } header: {
                    Text(tr("More", "Mehr")).foregroundStyle(Palette.label)
                }
            }
            // Otherwise the list has a colour of its own and ends below the window's buttons.
            .scrollContentBackground(.hidden)
            // Wide enough for the question in the bar below. On two lines it would make the bar jump from page to page.
            .navigationSplitViewColumnWidth(min: 200, ideal: 248, max: 300)
            .safeAreaInset(edge: .bottom) { AskHeraBar().padding(Space.medium) }
        } detail: {
            TabPage(tab: app.tab)
                .toolbar {
                    WorkSignItem(isShown: app.workSignal.isShown)
                    ToolbarItem(placement: .primaryAction) {
                        Button(HeraTab.add.title, systemImage: "plus") { app.open(.create) }
                    }
                    if !app.isSandbox { NotesToolbarButton() }
                }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .buddyOverlay()
    }

    /// Without a colour of its own: the system writes in white on the chosen row, and in black or white on the grey one of a window
    /// that is not in front. The colour below the white words is `AccentColor`, which has a darker shade for the dark look of the Mac.
    private func row(_ title: String, _ symbol: String, _ place: AppPlace) -> some View {
        Label(title, systemImage: symbol).tag(Row.page(place))
    }

    /// The row of the page that is open, also when something was opened on top of it.
    private var selected: Row {
        let pages: [AppPlace] = [.allMetrics, .programs, .biomarkers, .insights, .apps, .guide]
        let open = app.paths[app.tab]?.last { pages.contains($0) }
        return open.map(Row.page) ?? .tab(app.tab)
    }

    private func choose(_ row: Row?) {
        switch row {
        case .tab(let tab)?: app.show(tab)
        // In place of what was open. Otherwise every click would put one more page on the pile behind "Back".
        case .page(let place)?: app.paths[app.tab] = [place]
        case nil: break
        }
    }
}
#endif

/// Sheets, messages and Undo. Shared by the window and the tour's practice page.
struct AppChrome: ViewModifier {
    @Bindable var app: AppModel

    /// On the iPhone and iPad high enough for the tab bar and the "Ask Hera" bar on top of it.
    #if os(macOS)
    private static let messageDistance = Space.large
    #else
    private static let messageDistance: CGFloat = 118
    #endif

    func body(content: Content) -> some View {
        content
            .sheet(item: $app.sheet) { place in
                SheetPage(place: place)
                    .environment(app)
                    .environment(\.buddyPresence, app.buddy.presence)
                    .tint(Palette.accent)
                    .appearanceFromSettings()
            }
            .shortMessages(app.toasts, bottomPadding: Self.messageDistance)
            // It is gone after a few seconds, so VoiceOver doesn't wait until somebody finds it.
            .onChange(of: app.toasts.current) { _, toast in
                guard let toast else { return }
                AccessibilityNotification.Announcement(toast.message).post()
            }
            .undoableChanges(in: app.container.mainContext)
    }
}

/// A sheet with its own navigation, so a page inside can open the next one, and a button that closes it.
private struct SheetPage: View {
    let place: AppPlace
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var typeSize
    #endif

    var body: some View {
        NavigationStack {
            PlacePage(place: place)
                .navigationDestination(for: AppPlace.self) { PlacePage(place: $0).sheetTitleColour() }
                .sheetTitleColour()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        #if os(macOS)
                        // Below the sheet, where the buttons of a Mac have a title and no symbol.
                        Button(tr("Close", "Schließen")) { dismiss() }.tint(nil)
                        #else
                        Button(tr("Close", "Schließen"), systemImage: "xmark") { dismiss() }
                        #endif
                    }
                }
        }
        #if os(macOS)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .frame(minWidth: size.min.width, idealWidth: size.ideal.width, minHeight: size.min.height, idealHeight: size.ideal.height)
        .sheetEdgeColour()
        #else
        .presentationDetents(detents)
        #endif
        // The sheet covers the page that shows these messages otherwise.
        .shortMessages(app.toasts, bottomPadding: Space.large)
    }

    #if os(iOS)
    private var detents: Set<PresentationDetent> {
        // Half a sheet shows two lines of very large text.
        if typeSize.isAccessibilitySize { return [.large] }
        return switch place {
        case .create, .checkIn, .dayPicker, .newMeasurement, .sleepNote: [.medium, .large]
        default: [.large]
        }
    }
    #else
    /// The chat has its list beside it.
    private var size: (min: CGSize, ideal: CGSize) {
        if case .buddy = place { return (CGSize(width: 780, height: 560), CGSize(width: 940, height: 700)) }
        return (CGSize(width: 560, height: 520), CGSize(width: 640, height: 680))
    }
    #endif
}

/// Full screen on iPhone and iPad, a large sheet on the Mac.
struct TourPresenter: ViewModifier {
    @Bindable var app: AppModel

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(item: $app.tour) { request in
            TourView(startAt: request.startAt, host: app) { app.finishTour() }.appearanceFromSettings()
        }
        #else
        content.sheet(item: $app.tour) { request in
            TourView(startAt: request.startAt, host: app) { app.finishTour() }
                .frame(minWidth: 820, idealWidth: 1_000, minHeight: 560, idealHeight: 760)
                .sheetEdgeColour()
                .appearanceFromSettings()
        }
        #endif
    }
}
