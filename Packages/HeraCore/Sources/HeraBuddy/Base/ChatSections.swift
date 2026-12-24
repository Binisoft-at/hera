import Foundation
import HeraBase

/// A part of the list of chats, with its heading.
public struct ChatSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let chats: [ChatSummary]
}

public enum ChatSections {
    /// Pinned ones on top and only there, then by age. Newest first, and no empty section.
    public static func make(_ list: [ChatSummary], today: DayKey, timeZone: TimeZone = .current) -> [ChatSection] {
        let list = list.enumerated().sorted { ($1.element.lastAt, $0.offset) < ($0.element.lastAt, $1.offset) }.map(\.element)
        var order: [String] = [], titles: [String: String] = [:], chats: [String: [ChatSummary]] = [:]
        for chat in list.filter(\.isPinned) + list.filter({ !$0.isPinned }) {
            let (id, title) = chat.isPinned ? ("pinned", tr("Pinned", "Angeheftet")) : place(DayKey(chat.lastAt, timeZone: timeZone), today: today)
            if chats[id] == nil { order.append(id) }
            titles[id] = title
            chats[id, default: []].append(chat)
        }
        return order.map { ChatSection(id: $0, title: titles[$0] ?? "", chats: chats[$0] ?? []) }
    }

    private static func place(_ day: DayKey, today: DayKey) -> (String, String) {
        switch today - day {
        // A clock that was set back puts chats into the future.
        case ...0: return ("today", tr("Today", "Heute"))
        case 1: return ("yesterday", tr("Yesterday", "Gestern"))
        case 2...7: return ("week", tr("Last 7 days", "Letzte 7 Tage"))
        case 8...30: return ("month", tr("Last 30 days", "Letzte 30 Tage"))
        default:
            let month = HeraFormat.month(day.month)
            return (String(day.text.prefix(7)), day.year == today.year ? month : "\(month) \(day.year)")
        }
    }

    /// What stands beside a title: the time, the weekday or the date.
    public static func stamp(_ chat: ChatSummary, today: DayKey, timeZone: TimeZone = .current) -> String {
        let day = DayKey(chat.lastAt, timeZone: timeZone), time = ClockTime(chat.lastAt, timeZone: timeZone).text
        switch today - day {
        case ...0: return time
        // The heading of the pinned ones doesn't say which day it was.
        case 1: return chat.isPinned ? HeraFormat.relativeDay(day, today: today) : time
        default: return HeraFormat.relativeDay(day, today: today)
        }
    }
}
