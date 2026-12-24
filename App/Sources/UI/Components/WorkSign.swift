import SwiftUI
import HeraCore

/// The one place that says that something is going on. In the bar of every tab, on the Mac in the bar of the window.
struct WorkSignItem: ToolbarContent {
    let isShown: Bool

    #if os(macOS)
    private static let placement = ToolbarItemPlacement.primaryAction
    #else
    private static let placement = ToolbarItemPlacement.topBarLeading
    #endif

    var body: some ToolbarContent {
        // No glass behind it: a sign that comes and goes must not look like another button.
        if isShown { ToolbarItem(placement: Self.placement) { WorkSignButton() }.sharedBackgroundVisibility(.hidden) }
    }
}

extension View {
    /// The sign on a page that was opened on top of another. On the Mac the window's bar has it for all of them.
    func workSign() -> some View { modifier(OpenedPageSign()) }
}

private struct OpenedPageSign: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        #if os(iOS)
        content.toolbar { WorkSignItem(isShown: app.workSignal.isShown) }
        #else
        content
        #endif
    }
}

/// Tells the sign what is going on. A view of its own in the background of the pages, so that only this one follows every percent.
struct WorkWatcher: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Color.clear.onChange(of: app.work, initial: true) { _, work in app.workSignal.take(work) }
    }
}

private struct WorkSignButton: View {
    @Environment(AppModel.self) private var app
    /// Here and not in the model, so that on the Mac it only opens in the window that was clicked.
    @State private var isOpen = false

    #if os(macOS)
    private static let target: CGFloat = 28
    #else
    private static let target: CGFloat = 44
    #endif

    var body: some View {
        let work = app.workSignal.shown, title = work?.title ?? WorkPopover.done
        Button { isOpen = true } label: {
            WorkMark(work: work)
                .frame(width: Self.target, height: Self.target)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen) { WorkPopover(isOpen: $isOpen) }
        .onChange(of: isOpen) { _, isOpen in tell(isOpen) }
        // A page that is taken away with its popover open changes nothing here, and the sign would wait for it forever.
        .onDisappear {
            guard isOpen else { return }
            isOpen = false
            tell(false)
        }
        .task {
            guard app.workSignal.opensDemo else { return }
            try? await Task.sleep(for: .seconds(1))
            isOpen = true
        }
        .accessibilityLabel(title)
        .accessibilityValue(work?.share.map { HeraFormat.number($0 * 100) + "%" } ?? "")
        .accessibilityHint(tr("Shows what is going on", "Zeigt, was gerade passiert"))
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: WorkMark.symbol(work)) }
        #if os(macOS)
        .help(title)
        #endif
    }

    private func tell(_ isOpen: Bool) {
        // Whoever has seen why the scores are different doesn't have to be told again.
        if !isOpen, case .news? = app.workSignal.shown { app.health.hasSeenChangedScores() }
        app.workSignal.isOpen = isOpen
    }
}

/// A ring when the end is known, the wheel of the system when it isn't, otherwise a symbol.
private struct WorkMark: View {
    let work: HeraWork?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if os(macOS)
    private static let size: CGFloat = 16, line: CGFloat = 2
    #else
    private static let size: CGFloat = 20, line: CGFloat = 2.5
    #endif

    static func symbol(_ work: HeraWork?) -> String {
        switch work {
        case .waitingForUnlock?: "lock.iphone"
        case .readingFailed?, .calculatingFailed?: "exclamationmark.triangle"
        case .news?: "sparkles"
        case nil: "checkmark"
        case .reading?, .history?, .calculating?, .receiving?, .comparing?: "arrow.triangle.2.circlepath"
        }
    }

    private var color: Color {
        switch work {
        case .readingFailed?, .calculatingFailed?: Palette.worse
        case .news?: Palette.info
        case nil: Palette.better
        default: Palette.label
        }
    }

    var body: some View {
        ZStack {
            switch work {
            case .reading?, .history?, .calculating?, .receiving?, .comparing?:
                if let share = work?.share { ring(share).transition(.opacity) } else {
                    ProgressView()
                        #if os(macOS)
                        .controlSize(.small)
                        #endif
                        .tint(Palette.body)
                        .transition(.opacity)
                }
            default:
                Image(systemName: Self.symbol(work))
                    .font(.system(size: Self.size * 0.9, weight: .semibold))
                    .foregroundStyle(color)
                    .contentTransition(.opacity)
                    .transition(.opacity)
            }
        }
        .frame(width: Self.size, height: Self.size)
    }

    private func ring(_ share: Double) -> some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: Self.line)
            Circle().trim(from: 0, to: max(0.03, share))
                .stroke(Palette.body, style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .smooth, value: share)
        }
        .padding(Self.line / 2)
    }
}

private struct WorkPopover: View {
    @Binding var isOpen: Bool

    @Environment(AppModel.self) private var app

    static var done: String { tr("Everything is up to date", "Alles aktuell") }

    private var lastRead: Date? {
        #if os(macOS)
        app.macLink?.lastTransfer
        #else
        app.health.sync?.lastRead
        #endif
    }

    var body: some View {
        let work = app.workSignal.shown
        ScrollView {
            VStack(alignment: .leading, spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(work?.title ?? Self.done).font(.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    if let text = work?.text ?? lastRead.map({ tr("Last read: \($0.startText)", "Zuletzt gelesen: \($0.startText)") }) {
                        Text(text).font(.subheadline).foregroundStyle(Palette.body)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let share = work?.share, let text = work?.progressText {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: share).tint(Palette.info).accessibilityHidden(true)
                        Text(text).font(.footnote.monospacedDigit()).foregroundStyle(Palette.label)
                    }
                }
                if work?.isProblem == true {
                    Button(tr("Try now", "Jetzt versuchen")) {
                        isOpen = false
                        Task { await app.health.refresh() }
                    }
                    .buttonStyle(.hera)
                } else if case .news? = work {
                    // Closing says the same.
                    Button(tr("Got it", "Verstanden")) { isOpen = false }.buttonStyle(.hera)
                }
            }
            .padding(Space.large)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)
        .presentationCompactAdaptation(.popover)
    }
}
