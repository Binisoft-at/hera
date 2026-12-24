import Foundation
import HeraBase

/// Chats as plain text, to share and to keep.
public enum ChatTranscript {
    /// Newest first, with a line between them.
    public static func text(_ chats: [ChatThread], timeZone: TimeZone = .current) -> String {
        chats.sorted { $0.lastAt > $1.lastAt }.map { text($0, timeZone: timeZone) }.joined(separator: "\n\n" + String(repeating: "-", count: 20) + "\n\n")
    }

    public static func text(_ chat: ChatThread, timeZone: TimeZone = .current) -> String {
        let started = HeraFormat.day(DayKey(chat.startedAt, timeZone: timeZone), withYear: true)
        var parts = [[chat.title?.text ?? "", tr("Chat with Hera from \(started)", "Chat mit Hera vom \(started)")].filter { !$0.isEmpty }.joined(separator: "\n")]
        var last: DayKey?
        for message in chat.chat.messages {
            guard let entry = entry(message, timeZone: timeZone) else { continue }
            let day = DayKey(message.date, timeZone: timeZone)
            parts.append((day == last ? "" : HeraFormat.day(day, withYear: true) + "\n") + entry)
            last = day
        }
        return parts.joined(separator: "\n\n")
    }

    private static func entry(_ message: ChatMessage, timeZone: TimeZone) -> String? {
        let time = ClockTime(message.date, timeZone: timeZone).text
        switch message.role {
        case .person: return tr("You", "Du") + ", \(time)\n" + message.text
        case .buddy:
            let author = (message.model ?? message.brain?.title).map { " (\($0))" } ?? ""
            return "Hera, \(time)\(author)\n" + message.text
        // Errors and hints say nothing afterwards.
        case .notice: return message.outcome.map { "[\($0.title)] " + message.text.split(whereSeparator: \.isNewline).joined(separator: ", ") }
        }
    }
}

public extension ChatMessage.Outcome {
    var title: String {
        switch self {
        case .done: tr("Done", "Übernommen")
        case .declined: tr("Not changed", "Nicht geändert")
        case .failed: tr("Didn't work", "Hat nicht geklappt")
        }
    }
}
