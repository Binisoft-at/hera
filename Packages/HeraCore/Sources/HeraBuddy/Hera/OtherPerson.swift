import Foundation
import HeraBase

/// Somebody else a question is about: "How did Anna sleep?". All of Hera's facts are the owner's, and "Steps: 4,713" as the answer would
/// read as Anna's.
struct OtherPerson: Equatable {
    /// As it stands in `BuddyContext.people`. nil for "my wife" and for a name Hera doesn't know.
    var name: String?

    /// nil when the question is about the person who asks.
    static func asked(in question: String, people: [String]) -> OtherPerson? {
        let text = HeraAnswers.normal(question)
        func has(_ pattern: String, in text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        /// "I went running with Anna. How is my recovery?"
        func isAboutMe(_ text: String) -> Bool { has(" (?:ich|mein\\w*|i|i'm|i've|my) ", in: text) }

        for person in people {
            let whole = HeraAnswers.normal(person).trimmingCharacters(in: .whitespaces)
            for word in [whole] + whole.split(separator: " ").map(String.init) where word.count > 2 {
                let name = NSRegularExpression.escapedPattern(for: word)
                if has(" (?:hat|hatte|geht es|geht's|wie|did|does|has|how is|how's) \(name) | \(name)'?s ", in: text) { return OtherPerson(name: person) }
                if has("(?<! mit| with) \(name) ", in: text), !isAboutMe(text) { return OtherPerson(name: person) }
            }
        }
        let family = "(?<! mit| with) (?:mein\\w*|my) (?:\\w+ )?(?:\(relatives))(?:'?s)? "
        if has(family, in: text), !isAboutMe(text.replacingOccurrences(of: family, with: " ", options: .regularExpression)) { return OtherPerson() }
        guard !isAboutMe(text) else { return nil }
        return strangers.contains { has($0, in: question) } ? OtherPerson() : nil
    }

    private static let relatives = "frau|mann|partner|partnerin|freund|freundin|kind|kinder|sohn|tochter|mutter|mama|vater|papa|bruder|schwester|eltern|oma|opa"
        + "|wife|husband|girlfriend|boyfriend|friend|son|daughter|kid|kids|child|children|mother|mom|mum|father|dad|brother|sister|parents"

    /// Names nobody has told Hera, only where hardly anything else than a person fits.
    private static let strangers: [String] = {
        let known = SiblingApp.allCases.map(\.name) + ["Hera", "Apple", "What", "How", "Who", "Where", "When", "Why", "That", "It", "Here", "There", "Let", "Today", "Yesterday", "Tonight",
            "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
        let somebody = "(?!(?:\(known.joined(separator: "|")))\\b)[A-ZÄÖÜ][a-zäöüß]+"
        return [
            "\\b(?:hat|hatte|wie) \(somebody) (?:\\w+ ){0,4}(?:geschlafen|trainiert)\\b",
            "\\b(?:Schritte|Stunden|Minuten) (?:hat|hatte|macht) \(somebody)\\b",
            "\\b(?:Erholung|Schlaf|Schlafwert|Belastung|Energie|Ernährung|Ruhepuls|Puls|Gewicht|Schritte|Werte?) von \(somebody)\\b",
            "\\bdid \(somebody) (?:sleep|train|recover|work out)\\b",
            "\\b(?:steps|hours|minutes) (?:did|does|has) \(somebody)\\b",
            "\\b\(somebody)['’]s (?:\\w+ )?(?:recovery|sleep|strain|stress|energy|nutrition|steps|weight|heart|pulse|HRV|scores?|numbers)\\b",
        ]
    }()
}
