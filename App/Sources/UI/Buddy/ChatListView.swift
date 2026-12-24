import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import HeraCore

/// Every chat with Hera. On iPhone and iPad a page of its own, on the Mac the column beside the chat.
struct ChatListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    /// nil while nobody searches.
    @State private var hits: [ChatHit]?
    @State private var renaming: ChatSummary?

    private var shelf: ChatShelf { app.buddy.shelf }

    var body: some View {
        page
            .chatRenaming($renaming)
            .task(id: search) { await look() }
            .animation(.snappy, value: shelf.list)
    }

    /// Looks through every message, so not at every letter.
    private func look() async {
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { hits = nil; return }
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let found = await shelf.search(words)
        if !Task.isCancelled { hits = found }
    }

    // MARK: iPhone, iPad and Mac

    #if os(macOS)
    private var page: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.small) {
                TextField(tr("Search chats", "Chats durchsuchen"), text: $search, prompt: Text(tr("Search chats", "Chats durchsuchen")))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                Button(tr("New chat", "Neuer Chat"), systemImage: "square.and.pencil") { app.buddy.newChat() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
                    .help(tr("New chat", "Neuer Chat"))
            }
            .padding(Space.medium)
            List(selection: Binding<UUID?> { shelf.openID } set: { id in if let id, id != shelf.openID { show(id) } }) { rows }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .onDeleteCommand { if !shelf.open.isEmpty { app.buddy.deleteChat(shelf.openID) } }
        }
        .background(Palette.background)
    }

    private func show(_ id: UUID) { Task { await app.buddy.showChat(id) } }
    #else
    private var page: some View {
        List { rows }
            .listStyle(.insetGrouped)
            .settingsRoom()
            .scrollContentBackground(.hidden)
            .background(Palette.background.ignoresSafeArea())
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(tr("Search chats", "Chats durchsuchen")))
            .navigationTitle("Chats")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("New chat", "Neuer Chat"), systemImage: "square.and.pencil") { startNew() }
                }
            }
    }

    private func show(_ id: UUID) {
        Task {
            await app.buddy.showChat(id)
            dismiss()
        }
    }

    private func startNew() {
        app.buddy.newChat()
        dismiss()
    }
    #endif

    // MARK: Rows

    @ViewBuilder private var rows: some View {
        if let hits { results(hits) } else if shelf.list.isEmpty { empty } else { everything }
    }

    @ViewBuilder private var everything: some View {
        let sections = ChatSections.make(shelf.list, today: DayKey(Date()))
        ForEach(sections) { section in
            Section {
                ForEach(section.chats) { chat in row(chat) }
            } header: {
                SettingsHeader(section.title)
            } footer: {
                if section.id == sections.last?.id {
                    SettingsFooter(tr("Only on this device, not in iCloud and in no backup.", "Nur auf diesem Gerät, nicht in iCloud und in keinem Backup."))
                }
            }
            #if os(macOS)
            // Most groups hold a single chat. The headings and the room between them separate enough.
            .listSectionSeparator(.hidden)
            #endif
        }
    }

    /// What was renamed or deleted since the search shows as it is now.
    @ViewBuilder private func results(_ hits: [ChatHit]) -> some View {
        let found = hits.compactMap { hit in shelf.list.first { $0.id == hit.id }.map { ChatHit(chat: $0, snippet: hit.snippet) } }
        if found.isEmpty {
            hint(tr("Nothing found", "Nichts gefunden"), tr("Try a shorter word.", "Probier ein kürzeres Wort."), symbol: "magnifyingglass")
        } else {
            Section { ForEach(found) { hit in row(hit.chat, snippet: hit.snippet) } }
        }
    }

    @ViewBuilder private var empty: some View {
        if shelf.isLoaded {
            #if os(macOS)
            hint(tr("No chats yet", "Noch keine Chats"), tr("I keep every chat here.", "Ich hebe hier jeden Chat auf."), symbol: "bubble.left.and.bubble.right")
            #else
            EmptyHint(hera: .idle, symbol: "bubble.left.and.bubble.right", title: tr("No chats yet", "Noch keine Chats"),
                      message: tr("Ask me something. I keep every chat here.", "Frag mich etwas. Ich hebe hier jeden Chat auf."), actionTitle: tr("New chat", "Neuer Chat")) { startNew() }
                .listRowBackground(Color.clear)
            #endif
        }
    }

    private func hint(_ title: String, _ message: String, symbol: String) -> some View {
        EmptyHint(symbol: symbol, title: title, message: message).listRowBackground(Color.clear)
    }

    private func row(_ chat: ChatSummary, snippet: String? = nil) -> some View {
        Group {
            #if os(macOS)
            ChatListRow(chat: chat, snippet: snippet)
                .listRowSeparator(.hidden)
            #else
            Button { show(chat.id) } label: { ChatListRow(chat: chat, snippet: snippet) }
                .buttonStyle(.plain)
                .listRowBackground(Palette.card)
            #endif
        }
        .swipeActions(edge: .leading) { ChatPinButton(chat: chat).tint(Palette.accent) }
        .swipeActions(edge: .trailing) {
            ChatDeleteButton(id: chat.id)
            Button(tr("Rename", "Umbenennen"), systemImage: "pencil") { renaming = chat }.tint(Palette.label)
        }
        .contextMenu {
            Button(tr("Rename…", "Umbenennen …"), systemImage: "pencil") { renaming = chat }
            ChatPinButton(chat: chat)
            ChatShareButton(chat: chat)
            Divider()
            ChatDeleteButton(id: chat.id)
        }
    }
}

/// The title and when somebody last wrote. No words of an answer: values shouldn't stand in a list that others may see.
private struct ChatListRow: View {
    let chat: ChatSummary
    let snippet: String?

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    private var shelf: ChatShelf { app.buddy.shelf }
    private var isAnswering: Bool { shelf.answering == chat.id }
    private var isUnread: Bool { shelf.unread.contains(chat.id) }
    private var isOpen: Bool { shelf.openID == chat.id }
    private var today: DayKey { DayKey(Date()) }
    private var title: String { chat.title.isEmpty ? "Chat" : chat.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize {
                name.lineLimit(2)
                end
            } else {
                HStack(spacing: Space.small) {
                    name.lineLimit(1)
                    Spacer(minLength: Space.small)
                    end
                }
            }
            if let snippet {
                Text(verbatim: snippet).font(.footnote).foregroundStyle(Palette.label).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    #if os(macOS)
    private static let height: CGFloat = 28
    #else
    private static let height: CGFloat = 44
    #endif

    private var name: some View {
        HStack(spacing: Space.small) {
            if isAnswering { ProgressView().controlSize(.small) } else if isUnread { Circle().fill(Palette.accent).frame(width: 8, height: 8) }
            Text(verbatim: title).foregroundStyle(Palette.text)
        }
    }

    private var end: some View {
        HStack(spacing: Space.small) {
            Text(ChatSections.stamp(chat, today: today)).font(.caption).foregroundStyle(Palette.label).monospacedDigit()
            #if !os(macOS)
            // The Mac marks the row itself.
            if isOpen { Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(Palette.accent) }
            #endif
        }
        .fixedSize()
    }

    private var spoken: String {
        let parts: [String?] = [title, HeraFormat.relativeDay(DayKey(chat.lastAt), today: today), ClockTime(chat.lastAt).text, snippet,
                                chat.isPinned ? tr("pinned", "angeheftet") : nil,
                                isAnswering ? tr("being answered", "wird beantwortet") : isUnread ? tr("new answer", "neue Antwort") : nil]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: - What can be done with a chat, in the list and in the chat's own menu

struct ChatPinButton: View {
    let chat: ChatSummary
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(chat.isPinned ? tr("Unpin", "Lösen") : tr("Pin", "Anheften"), systemImage: chat.isPinned ? "pin.slash" : "pin") {
            Task { await app.buddy.shelf.pin(chat.id, !chat.isPinned) }
        }
    }
}

/// No question before it, because Undo follows.
struct ChatDeleteButton: View {
    let id: UUID
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(tr("Delete chat", "Chat löschen"), systemImage: "trash", role: .destructive) { app.buddy.deleteChat(id) }
    }
}

struct ChatShareButton: View {
    let chat: ChatSummary
    @Environment(AppModel.self) private var app

    var body: some View {
        ShareLink(item: ChatFile(id: chat.id, store: app.buddy.store), preview: SharePreview(chat.title)) { Label(tr("Share", "Teilen"), systemImage: "square.and.arrow.up") }
    }
}

/// A chat as a text file. Only read when it is really shared.
private struct ChatFile: Transferable, Sendable {
    let id: UUID
    let store: any ChatStore

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .utf8PlainText) { file in
            Data((try await file.store.chat(file.id).map { ChatTranscript.text($0) } ?? "").utf8)
        }
        .suggestedFileName("Hera Chat.txt")
    }
}

extension View {
    /// Asks for another title as soon as there is a chat to rename.
    func chatRenaming(_ chat: Binding<ChatSummary?>) -> some View { modifier(ChatRenaming(chat: chat)) }
}

private struct ChatRenaming: ViewModifier {
    @Binding var chat: ChatSummary?

    @Environment(AppModel.self) private var app
    @State private var title = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: chat) { _, new in if let new { title = new.title } }
            .alert(tr("Rename chat", "Chat umbenennen"), isPresented: Binding { chat != nil } set: { if !$0 { chat = nil } }, presenting: chat) { chat in
                TextField(tr("Title", "Titel"), text: $title)
                Button(tr("Save", "Sichern")) {
                    let title = title
                    Task { await app.buddy.shelf.rename(chat.id, to: title) }
                }
                Button(tr("Cancel", "Abbrechen"), role: .cancel) {}
            }
    }
}
