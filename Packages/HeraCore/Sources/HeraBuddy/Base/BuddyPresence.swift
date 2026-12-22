import Foundation
import HeraBase

/// How much of Hera is on the screen. The way to her chat stays open in every one of them.
public enum BuddyPresence: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Also as a larger figure where a page has room for her.
    case full
    /// Small and still, with short notes. The standard.
    case compact
    /// No figure and no remark that nobody asked for. Everything a person needs to use the app stays.
    case quiet

    public var id: String { rawValue }

    public var showsFigure: Bool { self != .quiet }
    /// Notes on the pages, her card on Home and the little messages.
    public var speaksUnasked: Bool { self != .quiet }

    public var title: String {
        switch self {
        case .full: tr("Visible", "Sichtbar")
        case .compact: tr("Small", "Klein")
        case .quiet: tr("Quiet", "Ruhig")
        }
    }

    public var explanation: String {
        switch self {
        case .full: tr("Hera stands next to her notes as a figure.", "Hera steht als Figur neben ihren Hinweisen.")
        case .compact: tr("Hera is small and gives short notes.", "Hera ist klein und gibt kurze Hinweise.")
        case .quiet: tr("No figure and no notes. You still reach her at any time with “Ask Hera”.",
                        "Keine Figur und keine Hinweise. Über „Frag\u{00A0}Hera“ erreichst du sie trotzdem jederzeit.")
        }
    }
}

/// "Not today" for her card on Home. Only the day is kept, never what she said.
public struct PutAway: Codable, Equatable, Sendable {
    public var day: DayKey

    public init(day: DayKey) { self.day = day }

    /// Away for the rest of that day. After it the card comes back as soon as she can say something about the person's own numbers or plan;
    /// a general tip alone is nothing new.
    public func hides(_ message: BuddyMessage, on today: DayKey) -> Bool { today <= day || message.why.isEmpty }
}
