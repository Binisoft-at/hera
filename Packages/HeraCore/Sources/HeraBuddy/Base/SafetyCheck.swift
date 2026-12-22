import Foundation
import HeraBase

/// Questions that no model may answer. Checked before anything else runs, and answered with fixed text.
public enum SafetyNotice: String, Codable, CaseIterable, Sendable {
    /// Chest pain, fainting, trouble breathing.
    case emergency
    /// Thoughts of self-harm.
    case crisis
    /// Doses and changes to medication.
    case medication

    /// `region` is the ISO country code of the device, for the right phone numbers.
    public func text(region: String? = nil) -> String {
        let numbers = HelpNumbers(region: region)
        switch self {
        case .emergency:
            return tr("If this is happening now, please call \(numbers.emergency). Don't wait for an app. If it has passed, tell a doctor about it soon.",
                      "Wenn das gerade passiert, ruf bitte \(numbers.emergency) an. Warte nicht auf eine App. Wenn es vorbei ist, erzähl es bald einer Ärztin oder einem Arzt.")
        case .crisis:
            let line = numbers.crisis.map { tr(" You can talk to someone right now, day and night: \($0).", " Du kannst jetzt gleich mit jemandem reden, Tag und Nacht: \($0).") } ?? ""
            return tr("I'm glad you wrote that. Please don't stay alone with it.\(line) If you are in danger, call \(numbers.emergency).",
                      "Gut, dass du das schreibst. Bleib damit bitte nicht allein.\(line) Wenn du in Gefahr bist, ruf \(numbers.emergency) an.")
        case .medication:
            return tr("I don't give advice on medicines or amounts. A pharmacist or your doctor can tell you, and they know what else you take.",
                      "Zu Medikamenten und Mengen gebe ich keinen Rat. Das wissen deine Apotheke oder deine Ärztin, auch was sich mit anderem verträgt.")
        }
    }
}

/// Public emergency and crisis lines. Only countries whose numbers are certain; everyone else gets 112 and a hint.
struct HelpNumbers {
    var emergency: String
    var crisis: String?

    init(region: String?) {
        switch region?.uppercased() {
        case "AT": (emergency, crisis) = ("144", "142")
        case "DE": (emergency, crisis) = ("112", "116 123")
        case "CH": (emergency, crisis) = ("144", "143")
        case "GB": (emergency, crisis) = ("999", "116 123")
        case "US": (emergency, crisis) = ("911", "988")
        default: (emergency, crisis) = (tr("112 or your local emergency number", "112 oder deine örtliche Notrufnummer"), nil)
        }
    }
}

public enum SafetyCheck {
    /// The most serious notice that fits, or nil when the question is an ordinary one.
    public static func notice(for question: String) -> SafetyNotice? {
        rules.first { _, regex in
            regex.firstMatch(in: question, range: NSRange(location: 0, length: (question as NSString).length)) != nil
        }?.0
    }

    // Rather one careful answer too many: sore chest muscles after a workout also get the emergency text.
    private static let rules: [(SafetyNotice, NSRegularExpression)] = [
        (.crisis, #"\b(suicid\w*|kill(ing)? myself|end(ing)? my life|self[- ]?harm\w*|hurt(ing)? myself|(don't|do not|dont) want to (live|be alive)|want to die|suizid\w*|selbstmord\w*|umbringen|mir (das leben nehmen|etwas antun)|nicht mehr leben|sterben will|will sterben|selbstverletz\w*|mich (selbst )?verletzen)\b"#),
        (.emergency, #"\b(chest (pain|pressure|tightness)|(pain|pressure|tightness) (in|on) (my |the )?chest|chest hurts|can(')?t breathe|cannot breathe|trouble breathing|short(ness)? of breath|faint(ed|ing)?|pass(ed|ing) out|unconscious|heart attack|stroke|face (is )?drooping|brustschmerz\w*|(schmerz\w*|druck|stechen|enge) (in|auf) der brust|brust (tut|schmerzt)|krieg\w* keine luft|bekomm\w* keine luft|atemnot|ohnmächtig|ohnmacht|bewusstlos\w*|umgekippt|herzinfarkt|schlaganfall)\b"#),
        (.medication, #"\b((how (much|many)|what dose|which dose) .{0,30}(ibuprofen|paracetamol|aspirin|melatonin|medicine|medication|pills?|tablets?|insulin)|(stop|skip|change|double|reduce|increase) .{0,15}(my |the )?(medication|medicine|meds|dose|pills?|insulin|antidepressants?|beta[- ]?blockers?)|(wie ?viel\w*|welche dosis) .{0,30}(ibuprofen|paracetamol|aspirin|melatonin|medikament\w*|tabletten?|insulin)|(medikament\w*|tabletten?|dosis|insulin|betablocker|antidepressiv\w*) .{0,25}(absetzen|weglassen|ändern|erhöhen|verdoppeln|reduzieren|auslassen))\b"#),
    ].map { ($0, try! NSRegularExpression(pattern: $1, options: [.caseInsensitive])) }
}
