import SwiftUI
import BinisoftKit
import HeraCore

/// Pages the chat can open on top of itself.
enum ChatPage: Hashable {
    case buddySettings, claude, sentData
}

/// Pages of Anthropic's console. Hera never opens one by itself.
enum ClaudeConsole: String {
    case keys, billing, limits

    var url: URL? { URL(string: "https://console.anthropic.com/settings/\(rawValue)") }
}

/// One message of the chat.
struct ChatMessageRow: View {
    let message: ChatMessage
    /// The question before it, so a failed one can be asked again.
    let question: String?
    /// The last question or what came right after it.
    let isRecent: Bool
    let onOpen: (ChatPage) -> Void

    var body: some View {
        switch message.role {
        case .person: PersonBubble(message: message)
        case .buddy: BuddyAnswer(message: message)
        case .notice: ChatNotice(message: message, question: isRecent ? question : nil, onOpen: onOpen)
        }
    }
}

private struct PersonBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            Spacer(minLength: 44)
            Text(verbatim: message.text)
                .font(.body)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(Palette.raised, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20))
                .chatMenu(message.text)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("You: \(message.text)", "Du: \(message.text)"))
    }
}

/// Her answer, the values it rests on, and honestly who wrote it.
private struct BuddyAnswer: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BuddyWords(text: message.text).chatMenu(message.text)
            if !message.facts.isEmpty { facts }
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, Space.large)
    }

    private var facts: some View {
        ChipFlow(spacing: Space.small) {
            ForEach(message.facts) { fact in
                if let metric = fact.metric {
                    NavigationLink(value: AppPlace.metric(metric)) { FactChip(fact: fact, opens: true) }
                        .buttonStyle(.plain)
                        .accessibilityHint(tr("Opens the page of this value", "Öffnet die Seite dieses Werts"))
                } else {
                    FactChip(fact: fact, opens: false)
                }
            }
        }
        .padding(.top, 2)
    }

    private var footer: some View {
        HStack(spacing: 5) {
            if let brain = message.brain {
                Image(systemName: brain.symbol).imageScale(.small)
                Text(brain.title)
                Text(verbatim: "·")
            }
            Text(ClockTime(message.date).text).monospacedDigit()
            CopyButton(text: message.text)
        }
        .font(.caption)
        .foregroundStyle(Palette.label)
        .padding(.leading, 6)
    }
}

/// The bubble with Hera's words. Also used while she is still writing.
struct BuddyWords: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.body)
            .foregroundStyle(Palette.text)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            .background(Palette.card, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 6, bottomTrailingRadius: 20, topTrailingRadius: 20))
    }
}

/// A value behind an answer. Tapping it opens the page of the value.
private struct FactChip: View {
    let fact: BuddyFact
    let opens: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text(fact.label.text).foregroundStyle(Palette.label)
            Text(fact.valueText).fontWeight(.semibold).foregroundStyle(Palette.text)
            if opens { Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(tint).accessibilityHidden(true) }
        }
        .font(.footnote)
        .padding(.horizontal, Space.medium)
        .frame(minHeight: 36)
        .background(tint.opacity(0.12), in: .rect(cornerRadius: 18, style: .continuous))
        // With half of the gap on each side the chip can be hit as easily as one of 44 points, and the rows stay together.
        .contentShape(Rectangle().inset(by: -4))
        .accessibilityElement(children: .combine)
    }

    private var tint: Color { fact.metric?.tint ?? Palette.label }
}

/// Copies an answer and says so for a moment.
private struct CopyButton: View {
    let text: String
    @State private var isCopied = false

    var body: some View {
        Button {
            Clipboard.copy(text)
            isCopied = true
        } label: {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCopied ? tr("Copied", "Kopiert") : tr("Copy answer", "Antwort kopieren"))
        .sensoryFeedback(.success, trigger: isCopied) { _, new in new }
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            isCopied = false
        }
    }
}

/// Something didn't work, in plain words, with the button that helps.
private struct ChatNotice: View {
    let message: ChatMessage
    let question: String?
    let onOpen: (ChatPage) -> Void

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                Image(systemName: "info.circle").foregroundStyle(Palette.worse).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: message.text).foregroundStyle(Palette.body)
                    if let more { Text(more).font(.footnote).foregroundStyle(Palette.label) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            ChipFlow(spacing: Space.small) { buttons }
        }
        .font(.subheadline)
        .padding(Space.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.worse.opacity(0.09), in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
    }

    private var failure: ClaudeFailure? { ClaudeFailure.behind(message.text) }

    private var remedy: ClaudeFailure.Remedy { failure?.remedy ?? ClaudeFailure.Remedy.none }

    private var isLimit: Bool {
        if case .rateLimited? = failure { return true }
        return false
    }

    private var more: String? {
        guard isLimit else { return nil }
        return tr("Hera goes on answering on this device until Claude is available again.", "Hera antwortet auf diesem Gerät weiter, bis Claude wieder da ist.")
    }

    @ViewBuilder private var buttons: some View {
        switch remedy {
        case .changeKey: button(tr("Change key", "Schlüssel ändern"), "key.fill") { onOpen(.claude) }
        case .chooseModel: button(tr("Choose a model", "Modell wählen"), "slider.horizontal.3") { onOpen(.claude) }
        case .openConsole: consoleLink(tr("Open Claude Console", "Claude Console öffnen"), .billing)
        case .newChat: button(tr("New chat", "Neuer Chat"), "square.and.pencil") { app.buddy.clearChat() }
        case .tryLater:
            askAgain
            if isLimit { consoleLink(tr("See my limit", "Mein Limit ansehen"), .limits) }
        case .none:
            // Something Claude can't do stays that way. Only "still reading your data" is worth another try.
            if failure == nil { askAgain }
        }
    }

    @ViewBuilder private var askAgain: some View {
        if let question, !app.buddy.isWorking {
            button(tr("Ask again", "Noch einmal fragen"), "arrow.clockwise") { app.buddy.ask(question) }
        }
    }

    private func button(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
    }

    @ViewBuilder private func consoleLink(_ title: String, _ page: ClaudeConsole) -> some View {
        if let url = page.url {
            Link(destination: url) { Label(title, systemImage: "arrow.up.right.square") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
        }
    }
}

/// What Hera is doing right now: thinking, reading a value, or writing.
struct ChatDraft: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .top, spacing: Space.small) {
            BuddyFigure(mood: app.buddy.draft.isEmpty ? .thinking : .explaining, size: 32)
            if app.buddy.draft.isEmpty {
                Text(app.buddy.activity ?? tr("Thinking …", "Überlegt …"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .contentTransition(.opacity)
                    .frame(minHeight: 32)
            } else {
                BuddyWords(text: app.buddy.draft)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: app.buddy.activity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("Hera is answering", "Hera antwortet"))
    }
}

extension View {
    /// Copy and share, on a long press or a right click.
    fileprivate func chatMenu(_ text: String) -> some View {
        contextMenu {
            Button(tr("Copy", "Kopieren"), systemImage: "doc.on.doc") { Clipboard.copy(text) }
            ShareLink(item: text) { Label(tr("Share", "Teilen"), systemImage: "square.and.arrow.up") }
        }
    }
}

/// Puts small things next to each other and starts a new line when the row is full.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arranged(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arranged(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.items {
                let size = fitted(subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arranged(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = fitted(subviews[index], width: width)
            if !row.items.isEmpty, row.width + spacing + size.width > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }

    /// Something wider than the whole row wraps inside it.
    private func fitted(_ view: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }
}
