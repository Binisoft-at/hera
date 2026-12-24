import SwiftUI
import BinisoftKit
import HeraCore

/// The first minutes with Hera: who she is, what she reads, one question from Apple, who you are, and how far she is with the past.
/// Every page can be skipped, and nothing asks twice.
struct WelcomeView: View {
    /// True once the pages were seen to the end or closed. Later visits show only the connection and the reading.
    static let seenKey = "hera.welcome.seen"

    enum Step: String, Identifiable {
        case hello, health, mac, profile, notifications, person, progress
        var id: String { rawValue }

        static func all(isMac: Bool) -> [Step] {
            isMac ? [.hello, .mac, .notifications, .person, .progress] : [.hello, .health, .profile, .notifications, .person, .progress]
        }

        /// `-Demo -DemoScreen welcome:notifications`, for the pictures.
        static var demo: Step? {
            guard LaunchOptions.current.isDemo, let screen = LaunchOptions.current.screen, screen.hasPrefix("welcome:") else { return nil }
            return Step(rawValue: String(screen.dropFirst("welcome:".count)))
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var steps: [Step] = Step.all(isMac: PlatformInfo.isMac)
    @State private var step: Step = Step.demo ?? .hello
    @State private var isForward = true
    @State private var hasStarted = false
    /// A page's own button does the asking; the bar only moves on.
    @State private var isAsking = false

    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    var body: some View {
        ZStack {
            page.id(step).transition(transition)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .navigationTitle(step == .hello ? "Hera" : tr("Welcome", "Willkommen"))
        .inlineNavigationTitle()
        .simultaneousGesture(swipe)
        .sensoryFeedback(.selection, trigger: step)
        .onAppear(perform: begin)
        .onDisappear { if app.sheet != .welcome { UserDefaults.standard.set(true, forKey: Self.seenKey) } }
    }

    private func begin() {
        guard !hasStarted else { return }
        hasStarted = true
        // "Allow Apple Health" on another page leads here: no need to say hello twice, only the connection and the reading.
        guard UserDefaults.standard.bool(forKey: Self.seenKey), !app.health.isDemo else { return }
        let connection: Step = PlatformInfo.isMac ? .mac : .health
        steps = [connection, .progress]
        step = connection == .health && app.health.hasBeenAsked ? .progress : connection
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .hello: WelcomeHello()
        case .health: WelcomeHealth()
        case .mac: WelcomeMac()
        case .profile: WelcomeProfile()
        case .notifications: WelcomeNotifications()
        case .person: WelcomePerson()
        case .progress: WelcomeProgress { show(PlatformInfo.isMac ? .mac : .health) }
        }
    }

    // MARK: Moving

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                                              removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity))
    }

    /// Pages turn with a swipe too, but nobody swipes past Apple's question by accident.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 28).onEnded { drag in
            let width = drag.translation.width, height = drag.translation.height
            guard !isAsking, abs(width) > 60, abs(width) > abs(height) * 1.8 else { return }
            if width > 0 { move(-1) } else if step != .health || skip == nil { move(1) }
        }
    }

    private func move(_ by: Int) {
        let next = index + by
        guard steps.indices.contains(next) else { return }
        show(steps[next])
    }

    private func show(_ next: Step) {
        let goesForward = (steps.firstIndex(of: next) ?? 0) >= index
        guard goesForward != isForward else { turn(to: next); return }
        isForward = goesForward
        Task { @MainActor in
            // The page that leaves has to know the new direction before it goes.
            try? await Task.sleep(for: .milliseconds(20))
            turn(to: next)
        }
    }

    private func turn(to next: Step) {
        withAnimation(.smooth(duration: 0.4)) { step = next }
    }

    // MARK: The bar at the bottom

    private var bar: some View {
        VStack(spacing: Space.small) {
            HStack(spacing: 0) {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.backward").font(.body.weight(.semibold)).foregroundStyle(Palette.label).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Back", "Zurück"))
                .opacity(index > 0 ? 1 : 0)
                .disabled(index == 0 || isAsking)
                .accessibilityHidden(index == 0)
                Spacer(minLength: 0)
                WelcomeDots(count: steps.count, index: index)
                Spacer(minLength: 0)
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
            }
            WelcomeMainButton(step: step, isAsking: $isAsking) { move(1) } finish: { finish() }
            if let skip {
                Button(skip) {
                    switch step {
                    case .hello: dismiss()
                    case .progress: app.startTour()
                    default: move(1)
                    }
                }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.label)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                    .disabled(isAsking)
            }
        }
        .padding(.horizontal, Space.page)
        .padding(.bottom, Space.small)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            // Nothing shines through behind the buttons, and what scrolls there fades out just above them instead of being cut off.
            Palette.background.ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [Palette.background.opacity(0), Palette.background], startPoint: .top, endPoint: .bottom)
                        .frame(height: Space.large)
                        .offset(y: -Space.large)
                        .allowsHitTesting(false)
                }
        }
    }

    /// Not one of the later visits, which only show the connection and the reading.
    private var isFirstTime: Bool { steps.first == .hello }

    /// Straight to the day: whoever has just seen all this doesn't get the tour offered as well. It stays in the settings.
    private func finish() {
        if isFirstTime, !app.health.isDemo { TourSchedule().markSeen(HeraTour.catalog()) }
        dismiss()
    }

    /// The quiet way past a page, on the last one the way to the tour. Closing with ✕ works everywhere.
    private var skip: String? {
        switch step {
        case .hello: tr("Set up later", "Später einrichten")
        case .health: app.health.isDemo || app.health.hasBeenAsked ? nil : tr("Later", "Später")
        case .progress: isFirstTime ? tr("Show me around, 3 minutes", "Zeig mir alles, 3 Minuten") : nil
        case .mac, .profile, .notifications, .person: nil
        }
    }
}

extension AppModel {
    /// Once, before the tour: on the iPhone until Apple has asked, on the Mac until an iPhone has sent something.
    var needsWelcome: Bool {
        guard !health.isDemo, !UserDefaults.standard.bool(forKey: WelcomeView.seenKey) else { return false }
        return health.isMirror ? macLink?.lastTransfer == nil : !health.hasBeenAsked
    }
}

/// Where in the pages, readable for VoiceOver.
private struct WelcomeDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: Space.small) {
            ForEach(0..<count, id: \.self) { dot in
                Capsule().fill(dot == index ? Palette.text : Palette.control).frame(width: dot == index ? 20 : 8, height: 8)
            }
        }
        .animation(.snappy, value: index)
        .accessibilityElement()
        .accessibilityLabel(tr("Page \(index + 1) of \(count)", "Seite \(index + 1) von \(count)"))
    }
}

/// The one button that matters on each page. On the health page it opens Apple's question.
private struct WelcomeMainButton: View {
    let step: WelcomeView.Step
    @Binding var isAsking: Bool
    let next: () -> Void
    let finish: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(action: tap) {
            HStack(spacing: Space.small) {
                if isAsking { ProgressView().controlSize(.small) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.heraMain).controlSize(.large)
        .disabled(isAsking)
        #if os(iOS)
        .onChange(of: app.health.sync?.hasAccessBeenAsked ?? false) { _, isAsked in
            // Apple's sheet is gone. Reading the past goes on by itself.
            guard isAsked, isAsking else { return }
            isAsking = false
            next()
        }
        #endif
    }

    private var asksHealth: Bool { step == .health && !app.health.isDemo && !app.health.hasBeenAsked }

    private var title: String {
        switch step {
        case .hello: tr("Let's begin", "Los geht's")
        case .health: asksHealth ? tr("Allow Apple Health", "Apple Health erlauben") : tr("Continue", "Weiter")
        case .mac, .profile, .notifications, .person: tr("Continue", "Weiter")
        case .progress: tr("To my day", "Zu meinem Tag")
        }
    }

    private func tap() {
        if step == .progress { finish(); return }
        #if os(iOS)
        if asksHealth, let sync = app.health.sync {
            isAsking = true
            Task {
                // Comes back only when the whole past is read, so the page doesn't wait for it.
                await sync.requestAccess()
                isAsking = false
            }
            return
        }
        #endif
        next()
    }
}

/// The frame of every page: calm, centred, scrolls when the text is large.
struct WelcomePage<Content: View>: View {
    var mood: BuddyMood = .idle
    /// How tall she is where there is room for it.
    var figureHeight: CGFloat = 96
    /// Everything can be seen without scrolling: she only gets the room that the words leave, and the parts stand closer together.
    var isOneScreen = false
    let title: String
    let text: String
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var typeSize
    /// What can be seen of the page without scrolling.
    @State private var room: CGFloat = 0
    /// How high the words and the cards are. They don't depend on her size.
    @State private var wordsHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    private var spacing: CGFloat { isOneScreen ? Space.large : Space.section }
    private var bottom: CGFloat { isOneScreen ? Space.large : Space.section }

    /// Smaller on a phone on its side and with very large text, so that the words can still be seen.
    private var figureSize: CGFloat {
        let most = typeSize.isAccessibilitySize ? figureHeight * 0.6 : figureHeight
        guard room > 0 else { return most }
        let left = room - Space.large - Space.medium - wordsHeight - spacing - contentHeight - bottom
        let size = min(most, isOneScreen ? left.rounded(.down) : (room * 0.29).rounded())
        return size < 80 ? 64 : size
    }

    var body: some View {
        ScrollView {
            VStack(spacing: spacing) {
                VStack(spacing: Space.medium) {
                    BuddyFigure(mood: mood, size: figureSize)
                    VStack(spacing: Space.medium) {
                        Text(title).font(.largeTitle.weight(.semibold)).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                        Text(text).font(.body).foregroundStyle(Palette.body).lineSpacing(3)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .padding(.horizontal, Space.page)
            .padding(.top, Space.large)
            .padding(.bottom, bottom)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
    }
}
