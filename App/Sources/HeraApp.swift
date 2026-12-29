import SwiftUI
import SwiftData
import BinisoftKit
import HeraCore

@main
struct HeraApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(MainWindowGuard.self) private var windowGuard
    @State private var notes: NotesDesk
    #endif
    @State private var app: AppModel
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.standard
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppLog.bootstrap(appName: AppInfo.name)
        // The pictures and the demo speak German, unless a language was chosen.
        if LaunchOptions.current.isDemo { UserDefaults.standard.register(defaults: [AppLanguage.storageKey: AppLanguage.german.rawValue]) }
        HeraRegion.follow()
        // Before anything writes a setting of Hera, and before the first text: whoever has had her for longer keeps the language.
        if !LaunchOptions.current.isDemo { InstallAge.settle() }
        SystemLanguage.follow()
        HeraLanguage.load()
        // The made-up person has our other apps, with "-DemoAlone YES" none of them. Only in a demo launch: the tour runs inside the real app.
        if LaunchOptions.current.isDemo { SiblingApps.pretend(UserDefaults.standard.bool(forKey: "DemoAlone") ? [] : DemoWorld.apps) }
        DemoAppearance.apply()
        BinisoftTips.configure()
        NotificationDelegate.install()
        let opened = Persistence.open()
        let app = AppModel(container: opened.container, mode: opened.mode)
        _app = State(initialValue: app)
        #if os(macOS)
        _notes = State(initialValue: NotesDesk(app: app))
        #else
        // Has to happen before the app has finished launching.
        app.health.listen()
        HealthSync.registerBackgroundTasks { isLong in
            app.health.planBackgroundWork()
            await app.health.workInBackground(isLong: isLong)
        }
        #endif
        // Also runs when iOS starts Hera in the background for new Apple Health data.
        Task { await app.start() }
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                // Texts are made when a page is drawn, so another language means drawing everything again.
                .id(language)
                .environment(app)
                .environment(\.buddyPresence, app.buddy.presence)
                .modelContainer(app.container)
                .tint(Palette.accent)
                .appearanceFromSettings()
                #if os(macOS)
                .environment(notes)
                #endif
        }
        .defaultSize(width: 1_120, height: 800)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await app.becameActive() } }
            if phase == .background { app.buddy.sessionEnded() }
            #if os(iOS)
            if phase == .background { app.health.planBackgroundWork() }
            if phase != .active { app.morning.left() }
            #endif
        }
        #if os(macOS)
        // macOS may otherwise finish launching without the main window (see MainWindowGuard).
        .defaultLaunchBehavior(.presented)
        #endif
        .commands {
            HeraCommands(app: app)
            #if os(macOS)
            NotesCommands(desk: notes)
            #endif
        }

        #if os(macOS)
        NotesScene(desk: notes, language: language)

        Settings {
            NavigationStack { SettingsView() }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .environment(app)
                .environment(\.buddyPresence, app.buddy.presence)
                .modelContainer(app.container)
                .tint(Palette.accent)
                .appearanceFromSettings()
                .frame(minWidth: 560, idealWidth: 640, minHeight: 560, idealHeight: 720)
        }
        #endif
    }
}

/// Menu bar commands and keyboard shortcuts (Mac, iPad with a keyboard). While the tour is open they act on its practice page.
struct HeraCommands: Commands {
    let app: AppModel

    private var target: AppModel { app.commandTarget }
    /// ⌘ with an arrow moves the cursor in a text. A menu command would take it away and turn the page behind the sheet instead.
    private var isTyping: Bool { target.buddy.isInputOpen || target.sheet != nil || app.testNotes.isOnScreen }
    /// It comes only once, and a command would close it.
    private var isWelcome: Bool { target.sheet == .welcome }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Group {
                Button(tr("Create…", "Neu …")) { target.open(.create) }
                    .keyboardShortcut("n")
                Button(tr("New measurement…", "Neuer Messwert …")) { target.open(.newMeasurement(nil)) }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Divider()
                Button(tr("Import my data…", "Meine Daten importieren …")) { target.open(.importData(.choose)) }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            }
            .disabled(isWelcome)
        }
        CommandMenu(tr("Go", "Gehe zu")) {
            Group {
                ForEach(Array(HeraTab.pages.enumerated()), id: \.element) { index, tab in
                    Button(tab.title) { target.show(tab) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                Button(tr("All metrics", "Alle Messwerte")) { target.open(.allMetrics) }
                    .keyboardShortcut("5")
            }
            .disabled(isWelcome)
            Divider()
            Button(tr("Previous day", "Vorheriger Tag")) { target.move(byDays: -1) }
                .keyboardShortcut(.leftArrow)
                .disabled(isTyping)
            Button(tr("Next day", "Nächster Tag")) { target.move(byDays: 1) }
                .keyboardShortcut(.rightArrow)
                .disabled(target.isToday || isTyping)
            Button(tr("Today", "Heute")) { target.day = DayKey(Date()) }
                .keyboardShortcut("t")
            Divider()
            Group {
                Button(tr("Ask Hera…", "Frag Hera …")) { target.open(.buddy(question: nil)) }
                    .keyboardShortcut("k")
                Button(tr("New chat", "Neuer Chat"), action: newChat)
                    .keyboardShortcut("k", modifiers: [.command, .shift])
            }
            .disabled(isWelcome)
        }
        CommandGroup(replacing: .help) {
            Group {
                Button(tr("Hera tour", "Hera-Tour")) { app.startTour() }
                Button(tr("What the numbers mean", "Was die Zahlen bedeuten")) { target.open(.guide) }
            }
            .disabled(isWelcome)
        }
    }

    /// In the chat that is open, otherwise in one that opens for it.
    private func newChat() {
        if case .buddy? = target.sheet { target.buddy.newChat() } else { target.open(.buddy(question: nil, isNew: true)) }
    }
}
