import SwiftUI
import Accessibility
import BinisoftKit
import HeraCore

/// The chat with Hera. `question` is asked as soon as the chat is there, for example from a chip on a page. `isNew` begins an empty one.
struct BuddyChatView: View {
    let question: String?
    var isNew = false

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var input = ""
    @State private var isLoaded = false
    @State private var hasAsked = false
    @State private var isAtEnd = true
    @State private var page: ChatPage?
    @State private var asksToClear = false
    @State private var isTyping = false

    private static let end = "end"

    private var messages: [ChatMessage] { app.buddy.chat.messages }

    var body: some View {
        ScrollViewReader { proxy in
            conversation
                .overlay(alignment: .bottom) { if !isAtEnd, !messages.isEmpty { toEnd(proxy) } }
                .onChange(of: messages.count) { _, _ in scrollToEnd(proxy) }
                .onChange(of: app.buddy.isWorking) { _, _ in scrollToEnd(proxy) }
                .onChange(of: app.buddy.proposal?.id) { _, _ in scrollToEnd(proxy) }
                .onChange(of: app.buddy.draft) { _, _ in if isAtEnd { proxy.scrollTo(Self.end, anchor: .bottom) } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { ChatInputBar(text: $input, isTyping: $isTyping) { ask($0) } onOpen: { page = $0 } }
        .background(Palette.background.ignoresSafeArea())
        .navigationTitle("Hera")
        .inlineNavigationTitle()
        .toolbar { toolbar }
        .navigationDestination(item: $page) { page in
            switch page {
            case .buddySettings: BuddySettingsView()
            case .claude: ClaudeSettingsView()
            case .sentData: SentDataView()
            case .source(let id): if let message = messages.first(where: { $0.id == id }) { ChatSourceView(message: message) }
            }
        }
        .confirmationDialog(tr("Clear the chat?", "Chat leeren?"), isPresented: $asksToClear, titleVisibility: .visible) {
            Button(tr("Clear chat", "Chat leeren"), role: .destructive) { app.buddy.clearChat() }
            Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(tr("All questions and answers go. Your data stays.", "Alle Fragen und Antworten sind dann weg. Deine Daten bleiben."))
        }
        .sensoryFeedback(trigger: app.buddy.isWorking) { old, new in old && !new ? .impact(weight: .light) : nil }
        .onChange(of: app.buddy.isWorking) { old, new in if old, !new { readOut() } }
        .task { await prepare() }
    }

    // MARK: Messages

    private var conversation: some View {
        ScrollView {
            LazyVStack(spacing: Space.medium) {
                if isLoaded {
                    if messages.isEmpty, !app.buddy.isWorking { ChatGreeting(isTyping: isTyping) { ask($0) } }
                    ForEach(rows) { row in
                        if let day = row.newDay { dayLine(day) }
                        ChatMessageRow(message: row.message, question: row.question, isRecent: row.isRecent, onRephrase: row.isLastQuestion ? { rephrase(row.message.text) } : nil) { page = $0 }
                    }
                    if app.buddy.isWorking, app.buddy.proposal == nil { ChatDraft() }
                    if let proposal = app.buddy.proposal { ProposalCard(proposal: proposal).id(proposal.id) }
                }
                Color.clear.frame(height: 1).id(Self.end)
            }
            .padding(.horizontal, Space.page)
            .padding(.top, Space.medium)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .animation(reduceMotion ? nil : .snappy, value: messages.count)
        }
        // The newest message is in view, but a short chat starts at the top instead of below a large gap.
        .defaultScrollAnchor(messages.isEmpty ? .top : .bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height - 90
        } action: { _, new in
            isAtEnd = new
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    private struct Row: Identifiable {
        let message: ChatMessage
        let question: String?
        let isRecent: Bool
        /// This one can still be asked in other words.
        let isLastQuestion: Bool
        /// Set for the first message of a day.
        let newDay: DayKey?
        var id: UUID { message.id }
    }

    private var rows: [Row] {
        let all = messages, last = app.buddy.isWorking ? nil : all.last { $0.role == .person }?.id
        var result: [Row] = []
        var question: String?
        var lastDay: DayKey?
        for (index, message) in all.enumerated() {
            if message.role == .person { question = message.text }
            let day = DayKey(message.date)
            result.append(Row(message: message, question: question, isRecent: index >= all.count - 2, isLastQuestion: message.id == last, newDay: day == lastDay ? nil : day))
            lastDay = day
        }
        return result
    }

    private func dayLine(_ day: DayKey) -> some View {
        Text(HeraFormat.relativeDay(day, today: DayKey(Date())))
            .font(.caption.weight(.medium))
            .foregroundStyle(Palette.label)
            .frame(maxWidth: .infinity)
            .padding(.top, Space.small)
            .accessibilityAddTraits(.isHeader)
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard !messages.isEmpty else { return }
        withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(Self.end, anchor: .bottom) }
    }

    private func toEnd(_ proxy: ScrollViewProxy) -> some View {
        Button(tr("To the newest message", "Zur neuesten Nachricht"), systemImage: "arrow.down") { scrollToEnd(proxy) }
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .padding(.bottom, Space.small)
            .transition(.opacity)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(tr("Buddy settings", "Buddy-Einstellungen"), systemImage: "slider.horizontal.3") { page = .buddySettings }
                if app.buddy.settings.usesCloud {
                    Button(tr("What Claude gets", "Was Claude bekommt"), systemImage: "eye") { page = .sentData }
                }
                if !messages.isEmpty {
                    Divider()
                    Button(tr("Clear chat", "Chat leeren"), systemImage: "trash", role: .destructive) { asksToClear = true }
                }
            } label: {
                #if os(macOS)
                // At the bottom of a sheet, where buttons have a title and no symbol.
                Text(tr("More", "Mehr"))
                #else
                Label(tr("More", "Mehr"), systemImage: "ellipsis")
                #endif
            }
        }
    }

    // MARK: Asking

    private func ask(_ text: String) {
        guard !app.buddy.isWorking else { return }
        app.buddy.ask(text)
        input = ""
    }

    /// Back into the field with it, to ask it in other words. The first question and its answer stay where they are.
    private func rephrase(_ question: String) {
        input = question
        isTyping = true
    }

    private func prepare() async {
        await app.buddy.loadChat()
        isLoaded = true
        guard let question, !hasAsked else { return }
        // Right after a launch from a widget the numbers aren't there yet. A few seconds are worth it.
        var tries = 0
        while app.moment == nil, app.health.phase == .starting || app.health.isCalculating, tries < 40 {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            tries += 1
        }
        hasAsked = true
        // Never lose a question because another one is still being answered.
        if app.buddy.isWorking { input = question } else { app.buddy.ask(question) }
    }

    private func readOut() {
        guard isVoiceOverOn, let answer = messages.last, answer.role != .person else { return }
        let spoken = answer.text
        AccessibilityNotification.Announcement(spoken).post()
    }
}
