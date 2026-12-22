import SwiftUI
import HeraCore

/// Strain, Recovery and Sleep, always in this order, with Hera's insight below. Swiping sideways changes the day; the arrows
/// next to the date do the same.
struct RingsCard: View {
    /// nil while the day is being read.
    let record: DayRecord?

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 340
    @State private var lastDrag = Date.distantPast
    @GestureState private var offset: CGFloat = 0

    private static let kinds: [ScoreKind] = [.strain, .recovery, .sleep]

    var body: some View {
        HeraCard(padding: 0) {
            VStack(spacing: 0) {
                rings
                    .padding(.vertical, Space.large + 4)
                    .offset(x: reduceMotion ? 0 : offset * 0.3)
                    .contentShape(.rect)
                    .simultaneousGesture(swipe)
                if let note {
                    Hairline().padding(.horizontal, Space.large)
                    HomeInsight(note: note).id(note.id)
                }
            }
        }
        .clipShape(.rect(cornerRadius: Space.corner, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.width } action: { new in width = new }
        .animation(.snappy, value: app.day)
    }

    // MARK: Rings

    @ViewBuilder private var rings: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.large) {
                ForEach(Self.kinds, id: \.self) { kind in wideRow(kind) }
            }
            .padding(.horizontal, Space.large)
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Self.kinds, id: \.self) { kind in
                    if kind != .strain { divider }
                    column(kind)
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(width: 1, height: size + 28).accessibilityHidden(true)
    }

    private var size: CGFloat { min(124, max(72, width / 3 - 34)) }

    private func column(_ kind: ScoreKind) -> some View {
        Button { open(kind) } label: {
            VStack(spacing: Space.small) {
                ring(kind)
                VStack(spacing: 1) {
                    Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).accessibilityHidden(true)
                    Text(word(kind)).font(.footnote).foregroundStyle(kind.ink).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint(kind))
    }

    /// At the largest text sizes every ring gets its own line.
    private func wideRow(_ kind: ScoreKind) -> some View {
        Button { open(kind) } label: {
            HStack(spacing: Space.large) {
                ring(kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).font(.headline).foregroundStyle(Palette.text).accessibilityHidden(true)
                    Text(word(kind)).font(.subheadline).foregroundStyle(kind.ink)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint(kind))
    }

    @ViewBuilder private func ring(_ kind: ScoreKind) -> some View {
        let shown = typeSize.isAccessibilitySize ? 88 : size
        if let record {
            ScoreRing(score: record.result(kind), size: shown, lineWidth: shown * 0.105, target: kind == .strain ? target(record) : nil)
        } else {
            Circle().inset(by: shown * 0.0525).stroke(Palette.track, lineWidth: shown * 0.105).frame(width: shown, height: shown)
                .accessibilityLabel("\(kind.title), " + tr("loading", "wird geladen"))
        }
    }

    private func target(_ record: DayRecord) -> ClosedRange<Double>? {
        guard !record.target.isPaused else { return nil }
        let low = record.target.low, high = record.target.high
        return min(low, high)...max(low, high)
    }

    private func word(_ kind: ScoreKind) -> String {
        guard let record else { return "…" }
        let card = record.card(kind)
        if !card.word.isEmpty { return card.word }
        switch card.result.state {
        case .tooEarly, .calibrating: return tr("Still learning", "Lernt noch")
        default: return tr("No data", "Keine Daten")
        }
    }

    private func hint(_ kind: ScoreKind) -> String {
        guard kind == .strain, let record else { return tr("Opens the details", "Öffnet die Details") }
        guard !record.target.isPaused else { return tr("The target is paused while you're sick", "Das Ziel macht Pause, solange du krank bist") }
        return tr("Today's target: \(record.target.rangeText)", "Ziel für den Tag: \(record.target.rangeText)")
    }

    // MARK: Changing the day

    private func open(_ kind: ScoreKind) {
        // The end of a swipe over a ring isn't a tap on it.
        guard Date().timeIntervalSince(lastDrag) > 0.35 else { return }
        app.open(.metric(kind.metric))
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .updating($offset) { value, state, _ in
                if isSideways(value.translation) { state = value.translation.width }
            }
            .onChanged { value in
                if isSideways(value.translation) { lastDrag = Date() }
            }
            .onEnded { value in
                guard isSideways(value.translation), abs(value.translation.width) > 44 else { return }
                lastDrag = Date()
                let days = value.translation.width > 0 ? -1 : 1
                withAnimation(.snappy) { app.move(byDays: days) }
            }
    }

    private func isSideways(_ way: CGSize) -> Bool { abs(way.width) > abs(way.height) * 1.4 }

    // MARK: Insight

    private var note: HomeNote? {
        guard let record, !app.store.layout.hidden.contains(.insight) else { return nil }
        guard app.isToday else { return HomeNote(past: record) }
        return app.buddy.briefing.map(HomeNote.init(message:))
    }
}

/// What stands below the rings: Hera's thoughts for this part of the day, or how a past day went.
struct HomeNote: Identifiable {
    struct Line: Identifiable {
        let id: Int
        let symbol: String
        let text: String
    }

    let id: String
    let title: String
    let lines: [Line]
    var action: BuddyAction?
    var mood: BuddyMood

    init(message: BuddyMessage) {
        id = message.id
        title = message.title
        lines = message.lines.enumerated().map { Line(id: $0.offset, symbol: $0.element.symbol, text: $0.element.text) }
        action = message.action
        mood = buddyMood(message: message)
    }

    /// A past day in up to three sentences. nil when nothing was recorded.
    init?(past record: DayRecord) {
        let kinds: [ScoreKind] = [.sleep, .recovery, .strain]
        let cards = kinds.map { record.card($0) }.filter { $0.result.value != nil && !$0.summary.isEmpty }
        guard !cards.isEmpty else { return nil }
        id = "past-\(record.day.text)"
        title = tr("How the day went", "So war der Tag")
        lines = cards.enumerated().map { Line(id: $0.offset, symbol: $0.element.kind.symbol, text: $0.element.summary) }
        action = nil
        mood = .idle
    }
}

/// Face, title and the first lines. Tap to read everything, act on it or ask back.
private struct HomeInsight: View {
    let note: HomeNote

    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: { summary }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? tr("Closes the insight", "Schließt den Einblick") : tr("Shows everything", "Zeigt alles"))
            if isOpen { details.transition(.opacity) }
        }
        .padding(Space.large)
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    /// Whole sentences, never one that is cut off: the second only when both stay short.
    private var firstLines: String {
        let lines = note.lines.prefix(2).map(\.text)
        guard let first = lines.first else { return "" }
        let both = lines.joined(separator: " ")
        return both.count <= 130 ? both : first
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            BuddyFigure(mood: note.mood, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(note.title).font(.headline).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                if !isOpen {
                    Text(firstLines)
                        .font(.subheadline)
                        .foregroundStyle(Palette.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.label)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .frame(minHeight: 24)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            ForEach(note.lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                    Image(systemName: line.symbol).font(.subheadline).foregroundStyle(Palette.accent).frame(width: 24).accessibilityHidden(true)
                    Text(line.text).font(.subheadline).foregroundStyle(Palette.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) { buttons }
                VStack(alignment: .leading, spacing: Space.small) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var buttons: some View {
        if let action = note.action {
            Button { app.buddy.perform(action) } label: { Text(action.title).fontWeight(.semibold).foregroundStyle(Palette.onAccent) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
        }
        Button(tr("Ask Hera", "Frag Hera"), systemImage: "bubble.left.and.text.bubble.right") { app.open(.buddy(question: nil)) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
    }
}
