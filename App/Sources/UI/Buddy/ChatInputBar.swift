import SwiftUI
import HeraCore

/// The field for the next question. Above it stands who will answer, because one of them leaves the device.
struct ChatInputBar: View {
    @Binding var text: String
    let onAsk: (String) -> Void
    let onOpen: (ChatPage) -> Void

    @Environment(AppModel.self) private var app
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsSuggestions { suggestions }
            sourceLine
            field
        }
        .padding(.top, Space.large)
        .padding(.bottom, Space.small)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background { fade }
        .animation(.snappy, value: showsSuggestions)
        .animation(.snappy, value: app.buddy.isWorking)
        #if os(macOS)
        .onAppear { isFocused = true }
        #endif
    }

    /// Messages fade out behind the bar instead of running into its texts.
    private var fade: some View {
        LinearGradient(stops: [
            Gradient.Stop(color: Palette.background.opacity(0), location: 0),
            Gradient.Stop(color: Palette.background, location: 0.22),
            Gradient.Stop(color: Palette.background, location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: Questions that fit the page

    private var showsSuggestions: Bool { !app.buddy.chat.messages.isEmpty && !app.buddy.isWorking && app.buddy.proposal == nil && text.isEmpty }

    private var suggestions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                ForEach(freshQuestions, id: \.self) { question in
                    Button { onAsk(question) } label: {
                        Text(question)
                            .font(.subheadline)
                            .foregroundStyle(Palette.body)
                            .padding(.horizontal, 13)
                            .frame(minHeight: 34)
                            .background(Palette.raised, in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.large)
        }
        .scrollIndicators(.hidden)
        .transition(.opacity)
    }

    /// Without the one that was asked last.
    private var freshQuestions: [String] {
        let last = app.buddy.chat.messages.last { $0.role == .person }?.text
        return app.buddy.suggestions(app.buddy.screen).filter { $0 != last }
    }

    // MARK: Who answers

    private var source: AnswerSource {
        var isRejected = false
        if case .failed = app.buddy.keyState { isRejected = true }
        return AnswerSource(settings: app.buddy.settings, availability: app.buddy.availability, isKeyRejected: isRejected)
    }

    private var sourceLine: some View {
        let who = source
        let words = who.note ?? who.brain.title
        return Button { onOpen(app.buddy.settings.usesCloud ? .claude : .buddySettings) } label: {
            HStack(spacing: 5) {
                Image(systemName: who.brain.symbol).imageScale(.small)
                Text(words).multilineTextAlignment(.leading)
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Palette.axis)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(who.note == nil ? Palette.label : Palette.worse)
            .frame(minHeight: 30)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.large + 6)
        .accessibilityLabel(tr("Who answers: \(words)", "Wer antwortet: \(words)"))
        .accessibilityHint(tr("Opens the buddy settings", "Öffnet die Buddy-Einstellungen"))
    }

    // MARK: Field

    private var field: some View {
        HStack(alignment: .bottom, spacing: Space.small) {
            TextField(tr("Ask Hera something …", "Frag Hera etwas …"), text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...5)
                .focused($isFocused)
                .padding(.leading, Space.large)
                .padding(.vertical, 13)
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
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 25))
        .padding(.horizontal, Space.medium)
    }

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    @ViewBuilder private var sendButton: some View {
        if app.buddy.isWorking {
            round("stop.fill", tr("Stop", "Stopp"), isOn: true) { app.buddy.stop() }
        } else {
            round("arrow.up", tr("Send", "Senden"), isOn: canSend) { send() }.disabled(!canSend)
        }
    }

    private func round(_ symbol: String, _ title: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(isOn ? Palette.card : Palette.label)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 36, height: 36)
                .background(isOn ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.track), in: .circle)
                .frame(width: 50, height: 50)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func send() {
        guard canSend, !app.buddy.isWorking else { return }
        onAsk(text)
    }
}
