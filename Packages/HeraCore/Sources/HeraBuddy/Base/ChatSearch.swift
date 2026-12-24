import Foundation

/// A chat that holds what was looked for.
public struct ChatHit: Identifiable, Equatable, Sendable {
    public let chat: ChatSummary
    /// The place in the newest message. nil when only the title fits.
    public let snippet: String?
    public var id: UUID { chat.id }

    public init(chat: ChatSummary, snippet: String?) {
        self.chat = chat
        self.snippet = snippet
    }
}

public enum ChatSearch {
    /// Chats with every word somewhere, also as part of a longer word. Those with all of them in the title come first, then the newest.
    public static func hits(in chats: [ChatThread], query: String) -> [ChatHit] {
        let words = query.split(whereSeparator: \.isWhitespace).prefix(6).map { fold(String($0)) }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        let found = chats.compactMap { chat -> (hit: ChatHit, isTitle: Bool)? in
            let title = fold(chat.title?.text ?? ""), messages = chat.chat.messages, texts = messages.map { fold($0.text) }
            guard words.allSatisfy({ word in title.contains(word) || texts.contains { $0.contains(word) } }) else { return nil }
            let newest = texts.lastIndex { $0.contains(words[0]) }
            return (ChatHit(chat: chat.summary, snippet: newest.map { snippet(messages[$0].text, around: words[0]) }), words.allSatisfy(title.contains))
        }
        return found.sorted { $0.isTitle == $1.isTitle ? $0.hit.chat.lastAt > $1.hit.chat.lastAt : $0.isTitle }.map(\.hit)
    }

    /// "Größe", "GROSSE" and "grosse" are the same word.
    static func fold(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "ß", with: "ss").folding(options: .diacriticInsensitive, locale: Locale(identifier: "de_AT"))
    }

    /// About 40 characters on both sides, cut between words.
    static func snippet(_ text: String, around word: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let place = words.firstIndex(where: { fold($0).contains(word) }) else { return String(text.prefix(80)) }
        func fitting(_ words: some Sequence<String>) -> Int {
            var room = 40, count = 0
            for word in words {
                room -= word.count + 1
                guard room >= 0 else { break }
                count += 1
            }
            return count
        }
        let first = place - fitting(words[..<place].reversed()), last = place + fitting(words[(place + 1)...])
        return (first > 0 ? "… " : "") + words[first...last].joined(separator: " ") + (last < words.count - 1 ? " …" : "")
    }
}
