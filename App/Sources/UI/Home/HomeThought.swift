import SwiftUI
import HeraCore

/// Hera's thought for this part of the day, right below the rings. For a past day it says how that day went. A card of its own, so the
/// numbers above stay white and quiet. Not there on an empty day, when Home already says what is missing.
struct HomeThought: View {
    let record: DayRecord

    @Environment(AppModel.self) private var app

    var body: some View {
        if let note { HomeThoughtCard(note: note, canGoAway: app.isToday).id(note.id) }
    }

    private var note: HomeNote? {
        guard app.buddy.presence.speaksUnasked, !app.store.layout.hidden.contains(.insight) else { return nil }
        guard app.isToday else { return HomeNote(past: record) }
        return app.buddy.briefing.map { HomeNote(message: $0, isResting: app.buddy.isResting) }
    }
}

struct HomeNote: Identifiable {
    let id: String
    let title: String
    let sentences: [BuddySentence]
    var action: BuddyAction?
    let mood: BuddyMood

    init(message: BuddyMessage, isResting: Bool) {
        id = message.id
        title = message.title
        sentences = message.sentences
        action = message.action
        mood = buddyMood(message: message, isResting: isResting)
    }

    /// A past day in up to three sentences. nil when nothing was recorded.
    init?(past record: DayRecord) {
        let kinds: [ScoreKind] = [.sleep, .recovery, .strain]
        let cards = kinds.map { record.card($0) }.filter { $0.result.value != nil && !$0.summary.isEmpty }
        guard !cards.isEmpty else { return nil }
        id = "past-\(record.day.text)"
        title = tr("How the day went", "So war der Tag")
        sentences = cards.enumerated().map { BuddySentence(id: $0.offset, symbol: $0.element.kind.symbol, text: $0.element.summary) }
        action = nil
        mood = .idle
    }
}

/// She stands next to her first sentence. Tap to read the others, act on it, ask back or put the card away for today.
private struct HomeThoughtCard: View {
    let note: HomeNote
    let canGoAway: Bool

    @Environment(AppModel.self) private var app
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                BuddyCard(mood: note.mood, title: note.title, text: first.joined(separator: " ").unbrokenDurations, isOpen: isOpen)
                    .padding(Space.large)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? tr("Shows less", "Zeigt weniger") : tr("Shows more", "Zeigt mehr"))
            .accessibilityActions { if canGoAway { awayButton } }
            if isOpen { details.transition(.opacity) }
        }
        .buddySurface()
        .contextMenu { if canGoAway { awayButton } }
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    /// Whole sentences, never one that is cut off: the second only when both stay short.
    private var first: [String] {
        let both = note.sentences.prefix(2).map(\.text)
        return both.joined(separator: " ").count <= 110 ? both : Array(both.prefix(1))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            BuddySentences(sentences: Array(note.sentences.dropFirst(first.count)))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.small) { buttons }
                VStack(alignment: .leading, spacing: Space.small) { buttons }
            }
            if canGoAway {
                awayButton
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.label)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    // Easy to hit, but close to the edge of the card.
                    .padding(.vertical, -Space.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding([.horizontal, .bottom], Space.large)
    }

    @ViewBuilder private var buttons: some View {
        if let action = note.action {
            Button(action.title) { app.buddy.perform(action) }.buttonStyle(.heraMain)
        }
        Button(tr("Ask Hera", "Frag Hera"), systemImage: "bubble.left.and.text.bubble.right") { app.open(.buddy(question: nil, isNew: true)) }.buttonStyle(.hera)
    }

    private var awayButton: some View {
        Button(tr("Hide for today", "Für heute ausblenden"), systemImage: "eye.slash") { app.buddy.putBriefingAway() }
    }
}
