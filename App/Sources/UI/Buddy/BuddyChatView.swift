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
    @State private var isLoaded = false
    @State private var isAtEnd = true
    @State private var page: ChatPage?
    @State private var renaming: ChatSummary?
    @State private var isTyping = false

    private static let end = "end"

    private var shelf: ChatShelf { app.buddy.shelf }
    private var messages: [ChatMessage] { app.buddy.chat.messages }
    private var title: String { shelf.open.title?.text ?? "Hera" }

    /// What was typed stays with its chat, also while another one is open.
    private var input: Binding<String> {
        let id = shelf.openID
        return Binding { shelf.typed[id] ?? "" } set: { shelf.typed[id] = $0 }
    }

    var body: some View {
        columns
            .background(Palette.background.ignoresSafeArea())
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar { toolbar }
            .navigationDestination(item: $page) { page in
                switch page {
                case .chats: ChatListView()
                case .buddySettings: BuddySettingsView()
                case .claude: ClaudeSettingsView()
                case .sentData: SentDataView()
                case .source(let id): if let message = messages.first(where: { $0.id == id }) { ChatSourceView(message: message) }
                }
            }
            .chatRenaming($renaming)
            .sensoryFeedback(.impact(weight: .light), trigger: app.buddy.finishedHere)
            .onChange(of: app.buddy.finishedHere) { _, _ in readOut() }
            .task { await prepare() }
    }

    /// A Mac has room for the list beside the chat.
    @ViewBuilder private var columns: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            ChatListView().frame(width: 250)
            Divider()
            chat
        }
        #else
        chat
        #endif
    }

    /// Where the end of the page is. In another chat it is reached without scrolling there.
    private struct Spot: Equatable {
        let chat: UUID
        let count: Int
        let isAnswering: Bool
        let proposal: String?
    }

    private var chat: some View {
        ScrollViewReader { proxy in
            conversation
                .overlay(alignment: .bottom) { if !isAtEnd, !messages.isEmpty { toEnd(proxy) } }
                .onChange(of: Spot(chat: shelf.openID, count: messages.count, isAnswering: app.buddy.isAnsweringHere, proposal: app.buddy.proposal?.id)) { old, new in
                    if old.chat == new.chat { scrollToEnd(proxy) }
                }
                .onChange(of: app.buddy.draft) { _, _ in if isAtEnd, app.buddy.isAnsweringHere { proxy.scrollTo(Self.end, anchor: .bottom) } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if shelf.open.isFull, !app.buddy.isAnsweringHere { full } else {
                ChatInputBar(text: input, isTyping: $isTyping) { ask($0) } onOpen: { page = $0 }
            }
        }
    }

    /// In place of the field.
    private var full: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Text(tr("This chat is full. Your next question starts a new one.", "Dieser Chat ist voll. Deine nächste Frage beginnt einen neuen."))
                .font(.subheadline)
                .foregroundStyle(Palette.body)
                .fixedSize(horizontal: false, vertical: true)
            Button(tr("New chat", "Neuer Chat"), systemImage: "square.and.pencil") { startNew() }.buttonStyle(.hera)
        }
        .padding(Space.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: Space.corner))
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.small)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    // MARK: Messages

    private var conversation: some View {
        ScrollView {
            LazyVStack(spacing: Space.medium) {
                if isLoaded {
                    if messages.isEmpty { ChatGreeting(isTyping: isTyping) { ask($0) } }
                    ForEach(rows) { row in
                        if let day = row.newDay { dayLine(day) }
                        ChatMessageRow(message: row.message, question: row.question, isRecent: row.isRecent, onRephrase: row.isLastQuestion ? { rephrase(row.message.text) } : nil) { page = $0 }
                    }
                    if !app.buddy.isWorking {
                        if app.buddy.chat.hasUnanswered { askAgain }
                        if isFromBefore { fromHereOn }
                    }
                    if app.buddy.isAnsweringHere, app.buddy.proposal == nil { ChatDraft() }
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
        // Another chat starts at its own end, not at the place where the last one was left.
        .id(shelf.openID)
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
        let all = messages, last = app.buddy.isAnsweringHere ? nil : all.last { $0.role == .person }?.id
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
        line(HeraFormat.relativeDay(day, today: DayKey(Date()))).accessibilityAddTraits(.isHeader)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(Palette.label)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, Space.small)
    }

    /// The last word is from another day, so everything above is about other numbers than the next answer.
    private var isFromBefore: Bool { messages.last.map { DayKey($0.date) != DayKey(Date()) } ?? false }
    private var fromHereOn: some View { line(tr("From here on, today's values count", "Ab hier gelten deine Werte von heute")) }

    /// Hera was closed, or stopped, before this question had its answer.
    private var askAgain: some View {
        Button(tr("Ask again", "Noch einmal fragen"), systemImage: "arrow.clockwise") { app.buddy.askAgain() }
            .buttonStyle(.hera)
            .frame(maxWidth: .infinity, alignment: .trailing)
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
        #if os(iOS)
        ToolbarSpacer(.fixed, placement: .topBarLeading)
        ToolbarItem(placement: .topBarLeading) {
            Button("Chats", systemImage: "clock.arrow.circlepath") { page = .chats }
                .badge(shelf.unread.count)
                .accessibilityLabel(unread.map { "Chats, " + $0 } ?? "Chats")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(tr("New chat", "Neuer Chat"), systemImage: "square.and.pencil") { startNew() }.disabled(messages.isEmpty)
        }
        ToolbarItem(placement: .topBarTrailing) { more }
        #else
        ToolbarItem(placement: .primaryAction) { more }
        #endif
    }

    private var more: some View {
        Menu {
            if !messages.isEmpty {
                Button(tr("Rename…", "Umbenennen …"), systemImage: "pencil") { renaming = shelf.open.summary }
                ChatPinButton(chat: shelf.open.summary)
                ChatShareButton(chat: shelf.open.summary)
                Divider()
            }
            Button(tr("Buddy settings", "Buddy-Einstellungen"), systemImage: "slider.horizontal.3") { page = .buddySettings }
            if app.buddy.settings.usesCloud {
                Button(tr("What Claude gets", "Was Claude bekommt"), systemImage: "eye") { page = .sentData }
            }
            if !messages.isEmpty {
                Divider()
                ChatDeleteButton(id: shelf.openID)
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

    private var unread: String? {
        switch shelf.unread.count {
        case 0: nil
        case 1: tr("1 new answer", "1 neue Antwort")
        case let count: tr("\(count) new answers", "\(count) neue Antworten")
        }
    }

    // MARK: Asking

    private func startNew() {
        app.buddy.newChat()
        isTyping = true
    }

    private func ask(_ text: String) {
        guard !app.buddy.isWorking else { return }
        app.buddy.ask(text)
    }

    /// Back into the field with it, to ask it in other words. The first question and its answer stay where they are.
    private func rephrase(_ question: String) {
        shelf.typed[shelf.openID] = question
        isTyping = true
    }

    private func prepare() async {
        // Coming back from a page on top must not open another chat.
        guard !isLoaded else { return }
        await app.buddy.openChat(asking: question, isNew: isNew)
        await openDemoChat()
        isLoaded = true
        guard let question else { return }
        let id = shelf.openID
        // Right after a launch from a widget the numbers aren't there yet. A few seconds are worth it.
        var tries = 0
        while app.moment == nil, app.health.phase == .starting || app.health.isCalculating, tries < 40, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
            tries += 1
        }
        // Never lose a question because another one is still being answered, or the person has gone on to something else.
        if app.buddy.isWorking || shelf.openID != id || Task.isCancelled { shelf.typed[id] = question } else { app.buddy.ask(question) }
    }

    /// "-DemoScreen buddy:chats" shows the list, "buddy:old" a chat from another day.
    private func openDemoChat() async {
        guard app.launch.isDemo, !app.isSandbox else { return }
        switch app.launch.screen {
        case "buddy:chats"?: page = .chats
        case "buddy:old"?: await app.buddy.showChat(DemoChats.pinned)
        default: break
        }
    }

    private func readOut() {
        guard isVoiceOverOn, let answer = messages.last, answer.role != .person else { return }
        let spoken = answer.text
        AccessibilityNotification.Announcement(spoken).post()
    }
}
