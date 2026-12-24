import SwiftUI
import BinisoftKit
import HeraCore

/// The first page: the day at a glance. Strain, Recovery and Sleep always come first, the other cards follow in the
/// person's own order.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var isScrolled = false
    /// The day that stayed empty although Hera had time to read it.
    @State private var emptyDay: DayKey?

    private var record: DayRecord? { app.health.record(app.day) }

    var body: some View {
        HeraPage(spacing: Space.section) {
            VStack(alignment: .leading, spacing: Space.medium) {
                HomeHeader()
                #if os(iOS)
                MorningAskCard()
                #endif
                top
            }
            if record != nil {
                HomeCards()
            }
            HomeFooter()
        }
        .refreshable {
            // The sign in the bar goes on from here.
            Task { await app.health.refresh() }
            try? await Task.sleep(for: .milliseconds(400))
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 48
        } action: { _, isBelow in
            withAnimation(.snappy) { isScrolled = isBelow }
        }
        .sensoryFeedback(.selection, trigger: app.day)
        .task(id: app.day) { await watchForEmptyDay() }
        .navigationTitle(barTitle)
        .inlineNavigationTitle()
        .toolbar { tools }
    }

    /// The bar of a Mac always shows its title. "Today" would stand right above "Today, 22 Dec", so it waits until that has left the screen.
    private var barTitle: String {
        #if os(macOS)
        isScrolled ? HomeDate.short(app.day) : HeraTab.home.title
        #else
        HomeDate.short(app.day)
        #endif
    }

    /// Rings, or what to do when there is nothing to put into them.
    @ViewBuilder private var top: some View {
        if let record {
            ModeQuestionCard()
            HomeAlerts(record: record)
            RingsCard(record: record)
            // On an empty day she stands next to what helps, and only there.
            if !record.isEmpty { HomeThought(record: record) }
            CheckInCard()
            if record.isEmpty { HomeEmpty(isWholeApp: isWithoutAnything) }
        } else if emptyDay == app.day, !isBusy {
            HomeEmpty(isWholeApp: isWithoutAnything)
            CheckInCard()
        } else {
            RingsCard(record: nil)
        }
    }

    private var isBusy: Bool { app.health.phase == .starting || app.health.progress != nil }
    private var isWithoutAnything: Bool { app.health.series.values.allSatisfy(\.isEmpty) }

    private func watchForEmptyDay() async {
        emptyDay = nil
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { emptyDay = app.day }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        #if os(iOS)
        ToolbarItem(placement: .principal) {
            // The large title is part of the page, so the small one only shows once that has left the screen.
            Text(HomeDate.short(app.day))
                .font(.headline)
                .foregroundStyle(Palette.text)
                .opacity(isScrolled ? 1 : 0)
                .accessibilityHidden(!isScrolled)
        }
        if isScrolled {
            ToolbarItem(placement: .topBarLeading) {
                Button(tr("Choose a day", "Tag wählen"), systemImage: "calendar") { app.open(.dayPicker) }
            }
        }
        #endif
        WorkSignItem(isShown: app.workSignal.isShown)
        if let record, !record.isEmpty {
            ToolbarItem(placement: .primaryAction) { ShareDayButton(record: record) }
        }
        ToolbarItem(placement: .primaryAction) {
            SettingsButton()
        }
    }
}

/// The gear. On the Mac it opens the settings window, the same as Command-comma; during the tour the practice page has its own settings.
private struct SettingsButton: View {
    @Environment(AppModel.self) private var app
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        Button(tr("Settings", "Einstellungen"), systemImage: "gearshape") {
            #if os(macOS)
            if app.isSandbox { app.open(.settings) } else { openSettings() }
            #else
            app.open(.settings)
            #endif
        }
    }
}

/// The date in the words of the page title.
enum HomeDate {
    /// "Today, 22 Dec", "Heute, 22. Dez.", "Dienstag, 15. Dez."
    static func title(_ day: DayKey) -> String {
        let today = DayKey(Date())
        let name = today - day < 2 ? HeraFormat.relativeDay(day, today: today) : HeraFormat.weekday(day.weekday)
        return "\(name), \(date(day, today: today))"
    }

    /// "Today", "Yesterday", "Tuesday" or "15 Dec".
    static func short(_ day: DayKey) -> String {
        let today = DayKey(Date())
        return today - day < 7 ? HeraFormat.relativeDay(day, today: today) : date(day, today: today)
    }

    private static func date(_ day: DayKey, today: DayKey) -> String {
        let month = HeraFormat.month(day.month), isLong = month.count > 4
        let name = isLong ? String(month.prefix(3)) + (HeraLanguage.isGerman ? "." : "") : month
        let text = HeraLanguage.isGerman ? "\(day.dayOfMonth). \(name)" : "\(day.dayOfMonth) \(name)"
        return day.year == today.year ? text : "\(text) \(day.year)"
    }
}

/// The cards below the rings, in the order the person chose, then the own groups.
private struct HomeCards: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let record = app.health.record(app.day) {
            ForEach(app.store.layout.visibleCards) { card in
                HomeCardView(card: card, record: record)
            }
            if app.store.layout.hidden.contains(.favourites) { HomeGroups() }
        }
    }
}

private struct HomeCardView: View {
    let card: HomeCard
    let record: DayRecord

    var body: some View {
        switch card {
        // Right below the rings.
        case .insight: EmptyView()
        case .health: HomeHealthCard()
        case .stressEnergy: StressEnergyCard(record: record)
        case .plan: HomePlanCard()
        case .nutrition: HomeNutritionCard(nutrition: record.nutrition)
        case .monitor: HomeMonitorCard(record: record)
        case .favourites:
            HomeFavourites()
            HomeGroups()
        case .timeline: HomeTimelineCard(record: record)
        case .tonight: TonightCard()
        case .people: HomePeopleCard()
        }
    }
}

/// A heading with its card, with the small distance between them that every block on Home has.
struct HomeSection<Content: View>: View {
    let title: String
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            SectionTitle(title, detail: detail, actionTitle: actionTitle, action: action)
            content
        }
    }
}

private struct HomeFooter: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                row(tr("All metrics", "Alle Messwerte"), "square.grid.2x2", .allMetrics)
                Hairline().padding(.leading, 60)
                row(tr("Arrange Home", "Start anordnen"), "arrow.up.arrow.down", .arrangeHome)
            }
        }
    }

    private func row(_ title: String, _ symbol: String, _ place: AppPlace) -> some View {
        Button { app.open(place) } label: {
            HStack(spacing: Space.medium) {
                SymbolBadge(symbol: symbol)
                Text(title).font(.body).foregroundStyle(Palette.text)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.label)
            }
            .padding(.horizontal, Space.large)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Nothing for this day, or nothing at all yet. Always says what helps.
struct HomeEmpty: View {
    let isWholeApp: Bool

    @Environment(AppModel.self) private var app

    var body: some View {
        HeraCard {
            VStack(spacing: Space.small) {
                EmptyHint(symbol: symbol, title: title, message: message, actionTitle: actionTitle, action: action, hera: .uncertain)
                if isWholeApp {
                    Button(tr("Import my data", "Meine Daten importieren")) { app.open(.importData(.choose)) }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.accent)
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private var isMac: Bool { app.health.isMirror }
    private var needsAccess: Bool { !isMac && !app.health.hasBeenAsked }
    private var needsLink: Bool { isMac && isWholeApp && app.macLink?.isOn == false }
    private var symbol: String { isMac && isWholeApp ? "iphone" : isWholeApp ? "heart.text.square" : "calendar.badge.clock" }

    private var title: String {
        guard isWholeApp else { return tr("Nothing for this day", "Nichts für diesen Tag") }
        if needsLink { return tr("Connect your iPhone", "Verbinde dein iPhone") }
        return isMac ? tr("Waiting for your iPhone", "Warte auf dein iPhone") : tr("Your numbers will be here", "Hier kommen deine Werte hin")
    }

    private var message: String {
        if !isWholeApp {
            return tr("Apple Health has no values for this day. You can still fill in the journal.",
                      "In Apple Health gibt es für diesen Tag keine Werte. Dein Journal kannst du trotzdem ausfüllen.")
        }
        if needsLink {
            return tr("Apple Health lives on your iPhone. Switch the link on here and in Hera on the iPhone, and your results appear here.",
                      "Apple Health gibt es auf dem iPhone. Schalte die Verbindung hier und in Hera am iPhone ein, dann erscheinen deine Ergebnisse hier.")
        }
        if isMac {
            return tr("Open Hera on your iPhone while both are in the same Wi-Fi. Your results then appear here.",
                      "Öffne Hera am iPhone, während beide im selben WLAN sind. Dann erscheinen deine Ergebnisse hier.")
        }
        return needsAccess ? tr("Hera reads your sleep, heart rate and movement from Apple Health and turns them into a few simple numbers.",
                                "Hera liest Schlaf, Puls und Bewegung aus Apple Health und macht daraus ein paar einfache Zahlen.")
            : tr("Wear your Apple Watch today and tonight. The first numbers come tomorrow morning.",
                 "Trag deine Apple Watch heute und in der Nacht. Die ersten Werte kommen morgen früh.")
    }

    private var actionTitle: String? {
        if !isWholeApp { return tr("Open the journal", "Journal öffnen") }
        if needsLink { return tr("Switch the link on", "Verbindung einschalten") }
        return needsAccess ? tr("Allow Apple Health", "Apple Health erlauben") : nil
    }

    private var action: (() -> Void)? {
        if !isWholeApp { return { app.show(.journal) } }
        if needsLink { return { app.macLink?.setOn(true) } }
        guard needsAccess else { return nil }
        return {
            #if os(iOS)
            Task { await app.health.sync?.requestAccess() }
            #endif
        }
    }
}
