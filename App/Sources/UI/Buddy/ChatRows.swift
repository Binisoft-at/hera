import SwiftUI
import BinisoftKit
import HeraCore

/// Pages the chat can open on top of itself.
enum ChatPage: Hashable {
    case chats, buddySettings, claude, sentData
    /// Who wrote an answer and what it rests on, by the id of its message.
    case source(UUID)
}

/// Pages of Anthropic's console. Hera never opens one by itself.
enum ClaudeConsole: String {
    case keys = "keys/api-keys", billing = "spending/billing", limits = "spending/spend-limits", costs = "spending/cost"

    var url: URL? { URL(string: "https://platform.claude.com/\(rawValue)") }

    /// How long Anthropic keeps what it gets.
    static let retention = URL(string: "https://platform.claude.com/docs/en/manage-claude/api-and-data-retention")
}

/// One message of the chat.
struct ChatMessageRow: View {
    let message: ChatMessage
    /// The question before it, so a failed one can be asked again.
    let question: String?
    /// The last question or what came right after it.
    let isRecent: Bool
    /// Only for the last question: puts it back into the field.
    let onRephrase: (() -> Void)?
    let onOpen: (ChatPage) -> Void

    var body: some View {
        switch message.role {
        case .person: PersonBubble(message: message, onRephrase: onRephrase)
        case .buddy: BuddyAnswer(message: message) { onOpen(.source(message.id)) }
        case .notice:
            if let outcome = message.outcome { ChatRecord(text: message.text, outcome: outcome) } else {
                ChatNotice(message: message, question: isRecent ? question : nil, onOpen: onOpen)
            }
        }
    }
}

private struct PersonBubble: View {
    let message: ChatMessage
    let onRephrase: (() -> Void)?

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: message.text)
                .font(.body)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, Space.large)
                .padding(.vertical, Space.medium)
                .background(Palette.raised, in: ChatBubble.shape(tail: .trailing))
                .chatMenu(message.text)
                .accessibilityLabel(tr("You: \(message.text)", "Du: \(message.text)"))
            if let onRephrase {
                Button(action: onRephrase) {
                    Label(tr("Change question", "Frage ändern"), systemImage: "pencil")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.label)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr("Puts it back into the field", "Holt sie zurück ins Eingabefeld"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 44)
    }
}

enum ChatBubble {
    enum Tail { case leading, trailing }

    /// Round, with one tight corner on the side of the person who said it.
    static func shape(tail: Tail) -> UnevenRoundedRectangle {
        let round = Space.smallCorner, tight: CGFloat = 4
        return UnevenRoundedRectangle(topLeadingRadius: round, bottomLeadingRadius: tail == .leading ? tight : round,
                                      bottomTrailingRadius: tail == .trailing ? tight : round, topTrailingRadius: round, style: .continuous)
    }
}

extension ChatMessage {
    /// Written by a language model, and not one of Hera's own checked sentences.
    var isFromModel: Bool { brain == .onDevice || brain == .cloud }
    /// In a few words, for the line below an answer. The same words as in the line above the field.
    var author: String {
        guard let brain else { return "Hera" }
        return brain == .templates ? brain.title : model ?? brain.title
    }
}

/// Her answer, the values it rests on, and honestly who wrote it.
private struct BuddyAnswer: View {
    let message: ChatMessage
    let onSource: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            BuddyWords(text: message.text, isFromModel: message.isFromModel).chatMenu(message.text)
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
    }

    /// Always there and never shouting: who wrote it, and the way to everything behind it.
    private var footer: some View {
        HStack(spacing: 4) {
            Button(action: onSource) {
                HStack(spacing: 4) {
                    Image(systemName: message.brain?.symbol ?? "text.quote").imageScale(.small)
                    Text(message.author).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.axis)
                }
                .frame(minHeight: 36)
                .contentShape(Rectangle().inset(by: -4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Source: \(message.author)", "Quelle: \(message.author)"))
            .accessibilityHint(tr("Shows who wrote this and the values behind it", "Zeigt, wer das geschrieben hat und welche Werte dahinterstehen"))
            Text(verbatim: "· " + ClockTime(message.date).text).monospacedDigit()
            CopyButton(text: message.text)
        }
        .font(.caption)
        .foregroundStyle(Palette.label)
    }
}

/// The bubble with Hera's words. Also used while she is still writing.
struct BuddyWords: View {
    let text: String
    /// A model puts things into words and can be wrong. That stands above its words, so nobody takes them for a measured value.
    let isFromModel: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if isFromModel {
                Text(tr("Buddy assessment", "Buddy-Einordnung")).font(.caption.weight(.semibold)).foregroundStyle(Palette.label)
            }
            // One thought per line. A small gap shows where the next one starts when a line needs two rows.
            VStack(alignment: .leading, spacing: Space.small) {
                ForEach(Array(thoughts.enumerated()), id: \.offset) { _, thought in
                    Text(verbatim: thought.unbrokenDurations).lineSpacing(2)
                }
            }
            .font(.body)
            .foregroundStyle(Palette.text)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.medium)
        .background(Palette.card, in: ChatBubble.shape(tail: .leading))
        .accessibilityElement(children: .combine)
    }

    private var thoughts: [String] { text.split(whereSeparator: \.isNewline).map(String.init) }
}

/// A value behind an answer. Tapping it opens the page of the value.
private struct FactChip: View {
    let fact: BuddyFact
    let opens: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(fact.label.text).foregroundStyle(Palette.label)
            Text(fact.valueText).fontWeight(.semibold).foregroundStyle(Palette.text)
            if opens { Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(tint).accessibilityHidden(true) }
        }
        .font(.footnote)
        .padding(.horizontal, Space.medium)
        .frame(minHeight: 36)
        .softTint(tint, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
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

/// What became of something Claude wanted to write down. Only a line to read: nothing in an old chat can be carried out again.
private struct ChatRecord: View {
    let text: String
    let outcome: ChatMessage.Outcome

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    Text(verbatim: index == 0 ? "\(outcome.title): \(line)" : line).foregroundStyle(index == 0 ? Palette.body : Palette.label)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.large)
        .accessibilityElement(children: .combine)
    }

    private var lines: [String] { text.split(whereSeparator: \.isNewline).map(String.init) }

    private var symbol: String {
        switch outcome {
        case .done: "checkmark.circle"
        case .declined: "minus.circle"
        case .failed: "exclamationmark.circle"
        }
    }

    private var tint: Color {
        switch outcome {
        case .done: Palette.better
        case .declined: Palette.label
        case .failed: Palette.worse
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
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: message.text).foregroundStyle(Palette.body)
                    if let more { Text(more).font(.footnote).foregroundStyle(Palette.label) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            ChipFlow(spacing: Space.small) { buttons }
        }
        .font(.subheadline)
        .padding(Space.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .softTint(Palette.worse, in: .rect(cornerRadius: Space.smallCorner, style: .continuous))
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
        case .newChat: button(tr("New chat", "Neuer Chat"), "square.and.pencil") {
            app.buddy.newChat()
            if let question { app.buddy.ask(question) }
        }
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
            .buttonStyle(.hera)
    }

    @ViewBuilder private func consoleLink(_ title: String, _ page: ClaudeConsole) -> some View {
        if let url = page.url {
            Link(destination: url) { Label(title, systemImage: "arrow.up.right.square") }
                .buttonStyle(.hera)
        }
    }
}

/// What Hera is doing right now: thinking, reading a value, or writing.
struct ChatDraft: View {
    @Environment(AppModel.self) private var app
    @Environment(\.buddyPresence) private var presence

    var body: some View {
        HStack(alignment: .top, spacing: Space.small) {
            // The only place in the chat where her face stands next to words: it says that she is at work.
            BuddyFigure(mood: app.buddy.draft.isEmpty ? .thinking : .explaining, size: 32)
            if !presence.showsFigure, app.buddy.draft.isEmpty { ProgressView().controlSize(.small).frame(minHeight: 32) }
            if app.buddy.draft.isEmpty {
                Text(app.buddy.activity ?? tr("Thinking …", "Überlegt …"))
                    .font(.subheadline)
                    .foregroundStyle(Palette.label)
                    .contentTransition(.opacity)
                    .frame(minHeight: 32)
            } else {
                // Only a model takes long enough to be seen writing.
                BuddyWords(text: app.buddy.draft, isFromModel: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: app.buddy.activity)
        .accessibilityElement(children: .ignore)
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
