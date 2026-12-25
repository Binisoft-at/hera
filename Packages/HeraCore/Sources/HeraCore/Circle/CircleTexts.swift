import CircleCore
import Foundation
import HeraBase

/// The words of sharing. They live here, so the tests read them in both languages.
extension CircleTopic {
    public var title: String {
        switch self {
        case .night: tr("Last night", "Letzte Nacht")
        case .workouts: tr("Workouts", "Trainings")
        case .heart: tr("Heart", "Herz")
        case .goals: tr("Goals", "Ziele")
        case .health, .body, .mind, .soul, .recovery, .sleep, .strain, .stress, .energy, .nutrition, .steps, .bioAge: metrics[0].title
        }
    }

    public var symbol: String {
        switch self {
        case .night: "bed.double.fill"
        case .workouts: "figure.run"
        case .goals: "flag.fill"
        default: metrics[0].symbol
        }
    }

    /// What goes along with the switch, where the title alone doesn't say it.
    public var note: String? {
        switch self {
        case .mind, .soul: tr("Partly from what you say about yourself", "Zum Teil aus dem, was du über dich sagst")
        case .night: tr("Falling asleep, duration, need, stages", "Einschlafen, Dauer, Bedarf, Phasen")
        case .workouts: tr("Kind, time, length, distance. No names, no places", "Art, Uhrzeit, Dauer, Strecke. Keine Namen, keine Orte")
        case .heart: tr("Resting heart rate and HRV", "Ruhepuls und HRV")
        case .bioAge: tr("Only the number", "Nur die Zahl")
        case .goals: tr("Name, progress and target date, never the value", "Name, Fortschritt und Zieldatum, nie der Wert")
        default: nil
        }
    }
}

extension CircleTopic.Group {
    public var title: String {
        switch self {
        case .health: "Health Score"
        case .scores: "Scores"
        case .details: "Details"
        case .longTerm: tr("Long term", "Auf Dauer")
        }
    }
}

extension CircleSpan {
    public var title: String {
        switch self {
        case .today: tr("Today", "Heute")
        case .week, .month, .quarter: tr("\(rawValue) d", "\(rawValue) T")
        }
    }

    public var spokenTitle: String {
        switch self {
        case .today: tr("Only today", "Nur heute")
        case .week, .month, .quarter: tr("\(rawValue) days", "\(rawValue) Tage")
        }
    }
}

extension CircleChoice {
    /// "Recovery, Sleep · 7 days", "nothing". Goals only count once one is picked.
    public var summary: String {
        let shown = CircleTopic.allCases.filter { topics.contains($0) && ($0 != .goals || !goals.isEmpty) }.map(\.title)
        guard !shown.isEmpty else { return tr("nothing", "nichts") }
        return shown.joined(separator: ", ") + " · " + span.spokenTitle
    }
}

extension CircleLink {
    /// A name somebody made of nothing but signs is left empty.
    public var shownName: String { name.isEmpty ? tr("Somebody", "Jemand") : name }
}

extension CircleError {
    public var text: LocalText {
        switch self {
        case .unreadable, .tooLarge, .wrongKey:
            LocalText("I can't read this. Ask for it once more.", "Das kann ich nicht lesen. Lass es dir noch einmal schicken.")
        case .newerVersion:
            LocalText("This comes from a newer Hera. Update the app, then open it again.", "Das kommt von einer neueren Hera. Aktualisiere die App und öffne es dann noch einmal.")
        case .otherApp: LocalText("This invitation belongs to another app.", "Diese Einladung gehört zu einer anderen App.")
        case .expired: LocalText("This invitation has run out. Ask for a new one.", "Diese Einladung ist abgelaufen. Bitte um eine neue.")
        case .old: LocalText("You already have something newer.", "Du hast schon etwas Neueres.")
        }
    }
}

public enum CircleTexts {
    public static var title: String { tr("Together", "Miteinander") }

    // MARK: Letters that lead nowhere

    public static let ownInvitation = LocalText("This is your own invitation. Send it to somebody.", "Das ist deine eigene Einladung. Schick sie jemandem.")
    public static let ownFile = LocalText("You made this file yourself. The other person opens it with their Hera.", "Diese Datei kommt von dir. Die andere Person öffnet sie mit ihrer Hera.")
    public static let unknown = LocalText("This doesn't belong to anybody on this device. If you ended it, ask for a new invitation.",
                                          "Das gehört zu niemandem auf diesem Gerät. Falls du es beendet hast, bitte um eine neue Einladung.")
    /// The person who invited sees this when a second answer comes. It may be from the same person.
    public static let taken = LocalText("This invitation has already been answered. Make a new one for every person.",
                                        "Diese Einladung ist schon angenommen. Mach für jede Person eine eigene.")
    /// The second one sees this. Nobody else can notice that a stranger was faster, but it may have been the same person, some time ago.
    public static func answeredBefore(_ name: String) -> LocalText {
        LocalText("This invitation has already been answered. If that wasn't you, tell \(name).", "Diese Einladung ist schon angenommen. Warst das nicht du, sag es \(name).")
    }
    /// Whoever answers an invitation that was taken back or has run out.
    public static func alreadyTaken(_ name: String) -> LocalText {
        LocalText("The invitation from \(name) is no longer valid. Ask for a new one.", "Die Einladung von \(name) gilt nicht mehr. Bitte um eine neue.")
    }
    /// The person who invited sees this when something else than an answer lies in the box.
    public static let brokenInvitation = LocalText("Your invitation no longer works. Make a new one for that person.", "Deine Einladung geht nicht mehr. Mach für die Person eine neue.")
    public static let notSaved = LocalText("This couldn't be saved in the keychain. Unlock the device and try again.",
                                           "Das ließ sich nicht im Schlüsselbund speichern. Entsperre das Gerät und versuch es noch einmal.")

    public static func ended(_ name: String) -> LocalText { LocalText("You and \(name) no longer share.", "Du und \(name) teilt nicht mehr.") }

    // MARK: My answer is on its way, only with a relay

    public static let sendingAnswer = LocalText("Sending your answer", "Deine Antwort geht hinaus")
    public static let sendingAnswerHint = LocalText("Leave Hera open for a moment. Without internet your answer goes out the next time you open Hera.",
                                                    "Lass Hera kurz offen. Ohne Internet geht deine Antwort hinaus, sobald du Hera das nächste Mal öffnest.")

    /// By hand after a week: nobody knows whether the answer has arrived.
    public static func nothingYet(_ name: String) -> LocalText {
        LocalText("Nothing has come from \(name) so far. Ask whether your answer was opened. If not, it no longer counts: stop sharing here and ask for a new invitation.",
                  "Von \(name) ist noch nichts gekommen. Frag nach, ob deine Antwort geöffnet wurde. Wenn nicht, gilt sie nicht mehr: Beende es hier und bitte um eine neue Einladung.")
    }

    /// While the answer waits for a yes: what the other person may ask about.
    public static func codeHint(_ name: String) -> LocalText {
        LocalText("\(name) can ask you for this code. You both see the same one.", "\(name) kann dich nach diesem Code fragen. Ihr seht beide denselben.")
    }

    // MARK: Who sends, only with a relay

    /// The device that sends may no longer exist, and Hera can't know that.
    public static let notFromHere = LocalText("Your other device sends this. If you have none, share from here.", "Das schickt dein anderes Gerät. Hast du keines, teil ab jetzt von hier.")
    public static let shareFromHere = LocalText("Share from here from now on", "Ab jetzt von hier teilen")

    // MARK: How somebody is doing with me

    public static func waiting(for name: String) -> LocalText { LocalText("Waiting for \(name)", "Du wartest auf \(name)") }

    /// On the page of somebody from whom nothing has come any more. In the list there is only room for the first sentence.
    public static let silent = LocalText("Nothing for more than 30 days", "Seit über 30 Tagen nichts")
    public static let silentHint = LocalText("Nothing has come for more than 30 days. Ask about it, or stop sharing.", "Seit über 30 Tagen ist nichts gekommen. Frag nach, oder teil nicht mehr.")

    /// The line under a name. The time stands there only when there are numbers.
    public static func status(_ step: CircleLink.Step, _ card: CircleCard?, isSilent: Bool = false, name: String, now: Date, timeZone: TimeZone = .current) -> String {
        if step == .toConfirm { return tr("Has accepted. Was it \(name)?", "Hat angenommen. War es \(name)?") }
        if isSilent, card == nil { return silent.text }
        guard let card else { return step == .waiting ? waiting(for: name).text : tr("Nothing here yet", "Noch nichts da") }
        if card.state == .paused { return tr("Taking a break", "Macht gerade Pause") }
        return card.showsNothing ? tr("Isn't showing you anything right now", "Zeigt dir gerade nichts") : ago(card.made, now: now, timeZone: timeZone)
    }

    /// "just now", "12 min ago", "today, 14:05", "yesterday, 22:10", "Tuesday, 09:30", "3 December".
    public static func ago(_ date: Date, now: Date, timeZone: TimeZone = .current) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60), day = DayKey(date, timeZone: timeZone), today = DayKey(now, timeZone: timeZone)
        if minutes < 1 { return tr("just now", "gerade eben") }
        if minutes < 60 { return tr("\(minutes) min ago", "vor \(minutes) Min.") }
        let clock = ClockTime(date, timeZone: timeZone).text
        switch today - day {
        case 0: return tr("today, \(clock)", "heute, \(clock)")
        case 1: return tr("yesterday, \(clock)", "gestern, \(clock)")
        case 2...6: return "\(HeraFormat.weekday(day.weekday)), \(clock)"
        default: return HeraFormat.day(day, withYear: day.year != today.year)
        }
    }

    /// "today, 14:05", "tomorrow, 14:05", "Thursday, 14:05"
    public static func until(_ date: Date, now: Date, timeZone: TimeZone = .current) -> String {
        let day = DayKey(date, timeZone: timeZone), clock = ClockTime(date, timeZone: timeZone).text
        switch day - DayKey(now, timeZone: timeZone) {
        case 0: return tr("today, \(clock)", "heute, \(clock)")
        case 1: return tr("tomorrow, \(clock)", "morgen, \(clock)")
        default: return "\(HeraFormat.weekday(day.weekday)), \(clock)"
        }
    }

    // MARK: Before the first time

    public struct Point: Identifiable, Sendable {
        public let symbol: String, text: LocalText
        public var id: String { symbol }
    }

    /// What somebody agrees to. A change of these sentences needs a new number, then everybody is asked again.
    public static func consentVersion(relay: Bool) -> Int { relay ? 2 : 1 }

    public static func consent(relay: Bool) -> [Point] {
        [Point(symbol: "hand.raised.fill", text: LocalText("Nothing is on. You switch on what a person sees, for each one.", "Nichts ist an. Du schaltest für jede Person ein, was sie sieht.")),
         Point(symbol: "brain.head.profile", text: LocalText("Mind and Soul have switches of their own, because part of them comes from what you say about yourself. Chats, diary, notes, answers and lab values can't be shared at all.",
                                                              "Geist und Seele haben eigene Schalter, weil ein Teil davon aus dem kommt, was du über dich sagst. Chats, Tagebuch, Notizen, Antworten und Laborwerte lassen sich gar nicht teilen.")),
         Point(symbol: "lock.fill", text: LocalText("Your numbers are locked on this device. Only the other person's Hera can open them, Binisoft can't.",
                                                    "Deine Werte werden auf diesem Gerät verschlossen. Öffnen kann sie nur die Hera der anderen Person, Binisoft nicht.")),
         Point(symbol: "paperplane.fill", text: relay
            ? LocalText("Hera sends them by herself, also while she is closed. The locked parcel goes through Binisoft's relay, a server at Cloudflare in the EU. It stays there until the next one replaces it, for 30 days at most.",
                        "Hera schickt sie von selbst, auch wenn sie nicht offen ist. Das verschlossene Paket geht über das Relay von Binisoft, einen Server bei Cloudflare in der EU. Dort bleibt es, bis das nächste es ersetzt, höchstens 30 Tage.")
            : LocalText("You send them yourself, for example with iMessage or AirDrop. Nothing goes out by itself.", "Du schickst sie selbst, zum Beispiel mit iMessage oder AirDrop. Von allein geht nichts hinaus.")),
         Point(symbol: "eye.fill", text: relay
            ? LocalText("You can stop at any time. Do it in Hera and not by deleting the app, or your last numbers stay visible for up to 30 days. What somebody has already seen or photographed stays with them.",
                        "Du kannst jederzeit aufhören. Tu das in Hera, nicht indem du die App löschst, sonst bleibt dein letzter Stand noch bis zu 30 Tage sichtbar. Was jemand schon gesehen oder fotografiert hat, bleibt bei dieser Person.")
            : LocalText("You can stop at any time. What somebody has already seen or photographed stays with them.",
                        "Du kannst jederzeit aufhören. Was jemand schon gesehen oder fotografiert hat, bleibt bei dieser Person."))]
    }

    /// By hand: what to do with the file, one step after the other.
    public static let steps = [LocalText("Send the file.", "Schick die Datei."),
                               LocalText("The other person opens it with Hera and sends you the answer.", "Die andere Person öffnet sie mit Hera und schickt dir die Antwort."),
                               LocalText("You open the answer. Then you both see what the other one shows.", "Du öffnest die Antwort. Dann seht ihr beide, was die andere Person zeigt.")]
}

extension CircleCard {
    /// Nothing is switched on, or there are no numbers behind it.
    public var showsNothing: Bool { series.isEmpty && night == nil && workouts.isEmpty && goals.isEmpty }
}
