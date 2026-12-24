import SwiftUI
import HeraCore

/// The field for the next question. Above it stands who will answer, because one of them leaves the device.
struct ChatInputBar: View {
    @Binding var text: String
    /// While the keyboard is up, the page makes room for it.
    @Binding var isTyping: Bool
    let onAsk: (String) -> Void
    let onOpen: (ChatPage) -> Void

    @Environment(AppModel.self) private var app
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let other = answeringElsewhere { elsewhere(other) } else if showsSuggestions { suggestions }
            sourceLine
            field
        }
        .padding(.top, Space.large)
        .padding(.bottom, Space.small)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background { fade }
        .animation(.snappy, value: showsSuggestions)
        .animation(.snappy, value: app.buddy.shelf.answering)
        .onChange(of: isFocused) { _, new in withAnimation(.snappy) { isTyping = new } }
        // Somebody else wants the field: a question that is asked again in other words.
        .onChange(of: isTyping) { _, new in if new != isFocused { isFocused = new } }
        #if os(macOS)
        .onAppear { isFocused = true }
        #endif
    }

    /// Messages fade out behind the bar instead of running into its texts. The fade ends where the first of them starts, no matter how
    /// high large text or a long question makes the bar.
    private var fade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Palette.background.opacity(0), Palette.background], startPoint: .top, endPoint: .bottom)
                .frame(height: Space.large)
            Palette.background
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: Questions that fit the page

    private var showsSuggestions: Bool { !app.buddy.chat.messages.isEmpty && !app.buddy.isWorking && app.buddy.proposal == nil && text.isEmpty }

    private var suggestions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.small) {
                ForEach(freshQuestions, id: \.self) { question in
                    Button { onAsk(question) } label: {
                        Text(question)
                            .font(.subheadline)
                            .foregroundStyle(Palette.body)
                            .padding(.horizontal, Space.medium)
                            .padding(.vertical, 4)
                            .frame(minHeight: 36)
                            .background(Palette.raised, in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.page)
        }
        .scrollIndicators(.never)
        .transition(.opacity)
    }

    /// Without the one that was asked last.
    private var freshQuestions: [String] {
        let last = app.buddy.chat.messages.last { $0.role == .person }?.text
        return app.buddy.suggestions(app.buddy.screen).filter { $0 != last }
    }

    // MARK: An answer in another chat

    private var answeringElsewhere: UUID? { app.buddy.isAnsweringHere ? nil : app.buddy.shelf.answering }

    /// One answer at a time. The next question can be typed, but not sent yet.
    private func elsewhere(_ id: UUID) -> some View {
        let title = app.buddy.shelf.title(id)
        return HStack(spacing: Space.small) {
            Button { Task { await app.buddy.showChat(id) } } label: {
                HStack(spacing: Space.small) {
                    ProgressView().controlSize(.small)
                    Text(tr("Still answering in “\(title)”", "Antwortet noch in „\(title)“")).lineLimit(1)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityHint(tr("Opens that chat", "Öffnet diesen Chat"))
            Spacer(minLength: Space.small)
            Button { app.buddy.stop() } label: { Label(tr("Stop", "Stopp"), systemImage: "stop.fill").frame(minHeight: 44).contentShape(.rect) }
                .fixedSize()
        }
        .buttonStyle(.plain)
        .font(.caption.weight(.medium))
        .foregroundStyle(Palette.label)
        .padding(.horizontal, Space.page)
        .transition(.opacity)
    }

    // MARK: Who answers

    private var source: AnswerSource {
        AnswerSource(settings: app.buddy.settings, availability: app.buddy.availability, isKeyRejected: app.buddy.isKeyRejected)
    }

    private var sourceLine: some View {
        let who = source
        let name = who.note ?? who.brain.title, words = tr("Who answers: \(name)", "Wer antwortet: \(name)")
        return Button { onOpen(app.buddy.settings.usesCloud ? .claude : .buddySettings) } label: {
            HStack(spacing: 4) {
                Image(systemName: who.brain.symbol).imageScale(.small)
                // A note is a sentence of its own.
                Text(who.note ?? words).multilineTextAlignment(.leading)
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.axis)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(who.note == nil ? Palette.label : Palette.worse)
            .frame(minHeight: 30)
            .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.page)
        .accessibilityLabel(words)
        .accessibilityHint(tr("Opens the buddy settings", "Öffnet die Buddy-Einstellungen"))
    }

    // MARK: Field

    private var field: some View {
        HStack(alignment: .bottom, spacing: Space.small) {
            // The system's own grey for the words in an empty field is too light to read on this background.
            TextField(tr("Your question", "Deine Frage"), text: $text, prompt: Text(tr("Ask Hera something …", "Frag Hera etwas …")).foregroundStyle(Palette.axis), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...5)
                .focused($isFocused)
                .padding(.leading, Space.large)
                .padding(.vertical, Space.medium)
                .submitLabel(.send)
                .onSubmit { send() }
                .onChange(of: text) { old, new in
                    // In a field with several lines the iPhone's Return key only adds a line. Here it sends.
                    guard new == old + "\n" else { return }
                    text = old
                    send()
                }
            sendButton
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Space.corner))
        .padding(.horizontal, Space.page)
    }

    private var canSend: Bool { !app.buddy.isWorking && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    @ViewBuilder private var sendButton: some View {
        if app.buddy.isAnsweringHere {
            round("stop.fill", tr("Stop", "Stopp"), isOn: true) { app.buddy.stop() }
        } else {
            round("arrow.up", tr("Send", "Senden"), isOn: canSend) { send() }.disabled(!canSend)
        }
    }

    private func round(_ symbol: String, _ title: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(isOn ? Palette.onAccent : Palette.label)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 36, height: 36)
                .background(isOn ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.track), in: .circle)
                .frame(width: 48, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func send() {
        guard canSend else { return }
        onAsk(text)
    }
}
